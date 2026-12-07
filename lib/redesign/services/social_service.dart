import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:politicsstatements/redesign/resources/rest_client.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';

/// Social layer client: clip counters, reactions, trending, search trends.
/// Counters are anonymous (per device id); events are batched.
class SocialService {
  SocialService._();
  static final SocialService instance = SocialService._();

  static const reactions = ['laugh', 'fire', 'skull'];
  static const reactionEmoji = {'laugh': '😂', 'fire': '🔥', 'skull': '💀'};

  final Dio _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 30)));

  /// alias -> [plays, shares, favs, laugh, fire, skull]
  Map<String, List<int>> _stats = {};
  Map<String, String> _mine = {};
  final ValueNotifier<int> version = ValueNotifier<int>(0);
  List<String> searchTrends = [];

  final List<Map<String, String>> _queue = [];
  Timer? _flushTimer;
  Timer? _searchTimer;
  String _deviceId = '';
  bool _started = false;

  Future<void> start() async {
    if (_started || kIsWeb) return;
    _started = true;
    _deviceId = await getDeviceId();
    _flushTimer = Timer.periodic(const Duration(seconds: 15), (_) => flush());
    await Future.wait([refreshStats(), _loadMine(), _loadSearchTrends()]);
    Timer.periodic(const Duration(minutes: 10), (_) => refreshStats());
  }

  String get _base => baseUrl;

  Future<void> refreshStats() async {
    try {
      final r = await _dio.get('$_base/stats');
      final s = (r.data['s'] as Map).map((k, v) => MapEntry(k as String, (v as List).map((e) => (e as num).toInt()).toList()));
      _stats = s;
      version.value++;
    } catch (_) {}
  }

  Future<void> _loadMine() async {
    try {
      final r = await _dio.get('$_base/my-reactions', queryParameters: {'deviceId': _deviceId});
      _mine = (r.data as Map).map((k, v) => MapEntry(k as String, v as String));
      version.value++;
    } catch (_) {}
  }

  Future<void> _loadSearchTrends() async {
    try {
      final r = await _dio.get('$_base/search-trends');
      searchTrends = List<String>.from(r.data['queries'] ?? []);
      version.value++;
    } catch (_) {}
  }

  List<int> statsOf(String? alias) => _stats[alias ?? ''] ?? const [0, 0, 0, 0, 0, 0];
  int plays(String? a) => statsOf(a)[0];
  int shares(String? a) => statsOf(a)[1];
  int reactionCount(String? a, String r) => statsOf(a)[3 + reactions.indexOf(r)];
  String? myReaction(String? a) => _mine[a ?? ''];

  // ---- events ----
  void log(String type, String? alias) {
    if (kIsWeb || alias == null || alias.isEmpty) return;
    _queue.add({'t': type, 'a': alias});
    final s = _stats.putIfAbsent(alias, () => [0, 0, 0, 0, 0, 0]);
    if (type == 'play') s[0]++;
    if (type == 'share') s[1]++;
    if (type == 'fav') s[2]++;
    if (type == 'unfav' && s[2] > 0) s[2]--;
    if (_queue.length >= 50) flush();
  }

  Future<void> flush() async {
    if (_queue.isEmpty) return;
    final batch = List<Map<String, String>>.from(_queue);
    _queue.clear();
    try {
      await _dio.post('$_base/events', data: {'events': batch});
    } catch (_) {
      if (_queue.length < 500) _queue.insertAll(0, batch);
    }
  }

  /// Toggle a reaction; tapping the current one removes it.
  Future<void> react(String alias, String r) async {
    final prev = _mine[alias];
    final next = prev == r ? null : r;
    final s = _stats.putIfAbsent(alias, () => [0, 0, 0, 0, 0, 0]);
    if (prev != null) s[3 + reactions.indexOf(prev)] = (s[3 + reactions.indexOf(prev)] - 1).clamp(0, 1 << 30);
    if (next != null) s[3 + reactions.indexOf(next)]++;
    if (next == null) {
      _mine.remove(alias);
    } else {
      _mine[alias] = next;
    }
    version.value++;
    sendEvent('reaction', {'alias': alias, 'reaction': next ?? 'none', 'previous': prev ?? 'none'});
    try {
      final resp = await _dio.post('$_base/react', data: {'alias': alias, 'deviceId': _deviceId, 'r': next});
      final c = resp.data['reactions'] as Map?;
      if (c != null) {
        for (var i = 0; i < reactions.length; i++) {
          s[3 + i] = (c[reactions[i]] as num?)?.toInt() ?? s[3 + i];
        }
        version.value++;
      }
    } catch (_) {}
  }

  /// Logged after the user stops typing for 2 s.
  void logSearch(String q, int results) {
    _searchTimer?.cancel();
    if (kIsWeb || q.trim().length < 2) return;
    _searchTimer = Timer(const Duration(seconds: 2), () {
      _dio.post('$_base/search-log', data: {'q': q.trim(), 'n': results}).catchError((_) => Response(requestOptions: RequestOptions()));
    });
  }

  Future<List<String>> trending(String window, {String group = ''}) async {
    try {
      final r = await _dio.get('$_base/trending', queryParameters: {'w': window, 'limit': 100, if (group.isNotEmpty) 'group': group});
      return List<Map>.from(r.data['items'] ?? []).map((e) => e['alias'] as String).toList();
    } catch (_) {
      return [];
    }
  }

  static String compact(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K';
    return '$n';
  }

  void dispose() {
    _flushTimer?.cancel();
  }
}
