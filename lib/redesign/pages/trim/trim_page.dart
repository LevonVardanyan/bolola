import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/services/subscription_service.dart';
import 'package:politicsstatements/redesign/services/trim_service.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:politicsstatements/redesign/widgets/source_link.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

const int _kMinSelectionMs = 300;

/// Opens the trim screen for Bolola Plus subscribers; others see the paywall first.
Future<void> openTrim(BuildContext context, AppBloc appBloc, MediaItem item, {required String source}) async {
  if (!SubscriptionService.instance.isSubscribed.value) {
    final bought = await showPlusPaywall(context, source: 'trim_$source', item: item, feature: 'trim');
    if (!bought) return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TrimPage(item: item, appBloc: appBloc)));
}

class TrimPage extends StatefulWidget {
  final MediaItem item;
  final AppBloc appBloc;

  const TrimPage({Key? key, required this.item, required this.appBloc}) : super(key: key);

  @override
  State<TrimPage> createState() => _TrimPageState();
}

class _TrimPageState extends State<TrimPage> {
  final GlobalKey _shareKey = GlobalKey();

  VideoPlayerController? _controller;
  String? _localPath;
  bool _loadFailed = false;
  bool _busy = false;
  bool _dragging = false;

  int _durationMs = 0;
  RangeValues _range = const RangeValues(0, 0);

  // Last trimmed output, reused while the selection is unchanged.
  String? _trimmedPath;
  int _trimmedStart = -1;
  int _trimmedEnd = -1;

  MediaItem get item => widget.item;

  int get _startMs => _range.start.round();

  int get _endMs => _range.end.round();

  @override
  void initState() {
    super.initState();
    sendEvent('trim_open', _params());
    _load();
  }

  Map<String, Object> _params({String? error}) {
    final p = <String, Object>{
      'alias': item.alias ?? '',
      'group': item.groupAlias ?? '',
      'start_ms': _startMs,
      'end_ms': _endMs,
      'duration_ms': _endMs - _startMs,
    };
    if (error != null) p['error'] = error.length > 100 ? error.substring(0, 100) : error;
    return p;
  }

  Future<void> _load() async {
    try {
      final path = await getVideoFilePath('${item.fileName ?? item.alias}', item.groupAlias);
      final file = File(path);
      if (!(await file.exists()) || await file.length() == 0) {
        try {
          await downloadFromUrlToPath(path, item.videoUrl ?? '', () {});
        } catch (e) {
          if (await file.exists()) await file.delete();
          rethrow;
        }
      }
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      if (!mounted) {
        controller.dispose();
        return;
      }
      final duration = controller.value.duration.inMilliseconds;
      controller.addListener(_onTick);
      setState(() {
        _localPath = path;
        _controller = controller;
        _durationMs = duration;
        _range = RangeValues(0, duration.toDouble());
      });
      await controller.play();
    } catch (e) {
      sendEvent('trim_error', _params(error: 'load: $e'));
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  // Loops playback inside the selected range.
  void _onTick() {
    final c = _controller;
    if (c == null || _dragging || !c.value.isInitialized) return;
    final pos = c.value.position.inMilliseconds;
    final atEnd = pos >= _endMs || (!c.value.isPlaying && pos >= _durationMs - 50);
    if (atEnd || pos < _startMs - 100) {
      c.seekTo(Duration(milliseconds: _startMs));
      if (!c.value.isPlaying) c.play();
    }
  }

  void _onRangeChanged(RangeValues v) {
    double start = v.start;
    double end = v.end;
    final minSel = _durationMs < _kMinSelectionMs ? _durationMs.toDouble() : _kMinSelectionMs.toDouble();
    if (end - start < minSel) {
      if (start != _range.start) {
        start = end - minSel;
      } else {
        end = start + minSel;
      }
      if (start < 0) {
        start = 0;
        end = minSel;
      }
      if (end > _durationMs) {
        end = _durationMs.toDouble();
        start = end - minSel;
      }
    }
    final movedStart = start != _range.start;
    setState(() => _range = RangeValues(start, end));
    // Preview the frame under the handle being dragged.
    _controller?.seekTo(Duration(milliseconds: (movedStart ? start : end).round()));
  }

  void _onRangeStart(RangeValues _) {
    _dragging = true;
    _controller?.pause();
  }

  void _onRangeEnd(RangeValues _) {
    _dragging = false;
    final c = _controller;
    if (c == null) return;
    c.seekTo(Duration(milliseconds: _startMs));
    c.play();
  }

  String _fmt(int ms) => '${(ms / 1000).toStringAsFixed(1)}s';

  Future<String?> _trim() async {
    if (_localPath == null) return null;
    final start = _startMs, end = _endMs;
    if (_trimmedPath != null && _trimmedStart == start && _trimmedEnd == end && File(_trimmedPath!).existsSync()) {
      return _trimmedPath;
    }
    final out = await trimVideo(_localPath!, start, end);
    _trimmedPath = out;
    _trimmedStart = start;
    _trimmedEnd = end;
    return out;
  }

  Rect? _shareOrigin() {
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _share() async {
    if (_busy) return;
    final origin = _shareOrigin();
    setState(() => _busy = true);
    try {
      final path = await _trim();
      if (path == null) throw Exception('no local file');
      sendEvent('trim_share', _params());
      if (mounted) setState(() => _busy = false);
      await SharePlus.instance.share(ShareParams(files: [XFile(path)], sharePositionOrigin: origin));
    } catch (e) {
      sendEvent('trim_error', _params(error: 'share: ${e is PlatformException ? e.message : e}'));
      showToast('Չհաջողվեց');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _trim();
      if (path == null) throw Exception('no local file');
      final r = await SaverGallery.saveFile(
        filePath: path,
        fileName: '${item.alias ?? 'bolola'}_trim_${DateTime.now().millisecondsSinceEpoch}.mp4',
        skipIfExists: false,
        androidRelativePath: 'Movies',
      );
      if (!r.isSuccess) throw Exception(r.errorMessage ?? 'save failed');
      sendEvent('trim_save', _params());
      showToast('Պահպանվեց պատկերասրահում');
    } catch (e) {
      sendEvent('trim_error', _params(error: 'save: ${e is PlatformException ? e.message : e}'));
      showToast('Չհաջողվեց');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primaryDark,
      appBar: AppBar(
        backgroundColor: AppTheme.primaryDark,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppTheme.textPrimary),
        title: Text(
          item.name ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(child: _buildVideo()),
            _buildControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildVideo() {
    final c = _controller;
    if (_loadFailed) {
      return const Center(
        child: Text('Չհաջողվեց', style: TextStyle(color: AppTheme.textSecondary2, fontSize: 15)),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.accent));
    }
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
    );
  }

  Widget _buildControls() {
    final ready = _controller != null && _durationMs > 0;
    return Container(
      color: AppTheme.primaryDark,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                ready ? '${_fmt(_startMs)}–${_fmt(_endMs)}' : '',
                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              Text(
                ready ? _fmt(_endMs - _startMs) : '',
                style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 13),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppTheme.accent,
              inactiveTrackColor: AppTheme.cardDark,
              thumbColor: AppTheme.textPrimary,
              overlayColor: AppTheme.accent.withValues(alpha: 0.15),
              trackHeight: 6,
            ),
            child: RangeSlider(
              values: _range,
              min: 0,
              max: ready ? _durationMs.toDouble() : 1,
              onChanged: ready && !_busy ? _onRangeChanged : null,
              onChangeStart: _onRangeStart,
              onChangeEnd: _onRangeEnd,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _button(
                  key: _shareKey,
                  icon: Icons.ios_share,
                  label: 'Կիսվել',
                  color: AppTheme.cardDark,
                  onTap: ready ? _share : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _button(
                  icon: Icons.download_rounded,
                  label: 'Պահել',
                  color: AppTheme.accent,
                  onTap: ready ? _save : null,
                ),
              ),
            ],
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(color: AppTheme.accent, backgroundColor: AppTheme.cardDark),
            ),
        ],
      ),
    );
  }

  Widget _button({Key? key, required IconData icon, required String label, required Color color, VoidCallback? onTap}) {
    final enabled = onTap != null && !_busy;
    return Opacity(
      key: key,
      opacity: enabled ? 1 : 0.5,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: AppTheme.textPrimary, size: 20),
                const SizedBox(width: 8),
                Text(label, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 15, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
