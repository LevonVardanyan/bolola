import 'dart:async';
import 'package:politicsstatements/redesign/services/social_service.dart';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode;
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:politicsstatements/redesign/resources/repository.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/utils/popup_utils.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:rxdart/rxdart.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:share_plus/share_plus.dart';

import '../resources/models/media_item.dart';
import '../resources/models/medias.dart';
import '../resources/models/userMessage.dart';
import '../resources/prefs.dart';

class AppBloc extends Bloc<void, int> {
  bool isLoading = false;
  bool isDownloading = false;
  bool isSearching = false;

  int lastMessageSendTime = 0;

  final _updatePlayingItemController = BehaviorSubject<bool>();
  final _isShowSearchSearch = BehaviorSubject<bool>();
  final _isLoadingController = BehaviorSubject<bool>();
  final _dataLoadingController = BehaviorSubject<bool>();

  final _isAudioDownloadingController = BehaviorSubject<MediaItem?>();
  final _isVideoDownloadingController = BehaviorSubject<MediaItem?>();

  Stream<bool> get updatePlayingItemStream => _updatePlayingItemController.stream;

  Stream<bool> get dataLoadingStream => _dataLoadingController.stream;

  Stream<MediaItem?> get isAudioDownloadingStream => _isAudioDownloadingController.stream;

  Stream<MediaItem?> get isVideoDownloadingStream => _isVideoDownloadingController.stream;

  Stream<bool> get isLoadingStream => _isLoadingController.stream;

  Stream<bool> get isShowSearchStream => _isShowSearchSearch.stream;

  static const channelPlatform = const MethodChannel('com.armenia.famousstatements.flutter.dev/channel');
  FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

  AppBloc() : super(0) {
    //Checking broadcast stream, if deep link was clicked in opened appication
  }

  registerInternetStream() {
    checkInternet();
    Connectivity().onConnectivityChanged.listen((List<ConnectivityResult> result) {
      Future.delayed(Duration(seconds: 2), () async {
        if (await checkInternet()) {}
      });
    });
  }

  void openCategoriesSearch() {
    _isShowSearchSearch.sink.add(true);
  }

  void closeCategoriesSearch() {
    _isShowSearchSearch.sink.add(false);
  }

  void saveAudio(MediaItem item, Function(bool) callback) async {
    bool success = true;

    File file = File(await getAudioSaveFilePath(item.fileName ?? item.alias, item.groupAlias));

    if (!(await file.exists())) {
      try {
        _isAudioDownloadingController.sink.add(item);
        isDownloading = true;
        await downloadFromUrlToPath(file.path, item.audioUrl ?? "", () {});
      } catch (exception) {
        success = false;
      }
      _isAudioDownloadingController.sink.add(null);
      isDownloading = false;
    }

    callback(success);
  }

  void shareAudio(MediaItem item, Function(bool) callback) async {
    bool success = true;

    if (kIsWeb) {
      try {
        final audioUrl = item.audioUrl ?? "";
        final audioTitle = item.name ?? "Audio";

        if (audioUrl.isNotEmpty) {
          // Update share count immediately for web
          item.shareCount = item.shareCount! + 1;
          sendEvent("shareItem", {"alias": item.alias!, "shareCount": item.shareCount!, "type": "audio"});
        SocialService.instance.log('share', item.alias);

          await SharePlus.instance.share(
            ShareParams(
              uri: Uri.parse(audioUrl),
              sharePositionOrigin: shareOrigin(),
              downloadFallbackEnabled: true,
            ),
          );
        } else {
          success = false;
        }
      } catch (exception) {
        success = false;
      }
    } else {
      // For mobile, download and share the file as before
      File file = File(await getAudioFilePath(item.fileName ?? item.alias, item.groupAlias));
      if (!(await file.exists())) {
        _isAudioDownloadingController.sink.add(item);
        isDownloading = true;
        try {
          await downloadFromUrlToPath(file.path, item.audioUrl ?? "", () {});
        } catch (exception) {
          success = false;
        }
        _isAudioDownloadingController.sink.add(null);
        isDownloading = false;
      }
      if (success) {
        item.shareCount = item.shareCount! + 1;
        sendEvent("shareItem", {"alias": item.alias!, "shareCount": item.shareCount!, "type": "audio"});
        SocialService.instance.log('share', item.alias);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile('${file.path}')],
            text: 'https://bolola.org/c/${item.alias}',
            sharePositionOrigin: shareOrigin(),
            downloadFallbackEnabled: true,
          ),
        );
      }
    }

    callback(success);
  }

  void saveVideo(MediaItem item, Function(bool) callback) async {
    bool success = true;
    if (kIsWeb) return callback(false);
    // Android keeps its own Bolola folder; iOS goes through the cache straight into Photos.
    final path = Platform.isAndroid
        ? await getVideoSaveFilePath(item.fileName ?? item.alias, item.groupAlias)
        : await getVideoFilePath(item.fileName ?? item.alias, item.groupAlias);
    final file = File(path);
    try {
      _isVideoDownloadingController.sink.add(item);
      isDownloading = true;
      if (!(await file.exists())) {
        await downloadFromUrlToPath(file.path, item.videoUrl ?? "", () {});
      }
      final r = await SaverGallery.saveFile(
          filePath: file.path, skipIfExists: false, fileName: '${item.fileName ?? item.alias!}.mp4', androidRelativePath: "Movies");
      success = r.isSuccess;
    } catch (exception) {
      success = false;
    }
    _isVideoDownloadingController.sink.add(null);
    isDownloading = false;
    sendEvent('video_save', {'alias': item.alias ?? '', 'group': item.groupAlias ?? '', 'success': success ? 1 : 0, 'platform': Platform.operatingSystem});
    callback(success);
  }

  /// Shares the pre-rendered captioned copy (cdn/captioned/<cat>/<group>/<alias>.mp4).
  void shareCaptionedVideo(MediaItem item, Function(bool) callback) async {
    if (kIsWeb) return callback(false);
    final url = captionedUrl(item);
    if (url == null) return callback(false);
    final file = File((await getVideoFilePath('${item.fileName ?? item.alias}_cap', item.groupAlias)));
    bool success = true;
    if (!(await file.exists())) {
      _isVideoDownloadingController.sink.add(item);
      isDownloading = true;
      try {
        await downloadFromUrlToPath(file.path, url, () {});
        if (await file.length() < 1000) throw Exception('not ready');
      } catch (exception) {
        success = false;
        if (await file.exists()) await file.delete();
      }
      _isVideoDownloadingController.sink.add(null);
      isDownloading = false;
    }
    sendEvent('share_captioned', {'alias': item.alias ?? '', 'group': item.groupAlias ?? '', 'success': success ? 1 : 0});
    if (success) {
      item.shareCount = (item.shareCount ?? 0) + 1;
      sendEvent("shareItem", {"alias": item.alias!, "shareCount": item.shareCount!, "type": "video_captioned"});
      SocialService.instance.log('share', item.alias);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: shareOrigin()));
    }
    callback(success);
  }

  /// Sends a clip request from a Bolola Plus subscriber to Firestore (clipRequests).
  Future<bool> requestClip(String text, String groupName) async {
    try {
      await repository.firebaseDB.collection('clipRequests').add({
        'text': text,
        'group': groupName,
        'deviceId': await getDeviceId(),
        'platform': Platform.operatingSystem,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'status': 'new',
      });
      sendEvent('clip_request_sent', {'length': text.length, 'group': groupName});
      return true;
    } catch (e) {
      sendEvent('clip_request_error', {'error': e.toString().substring(0, e.toString().length.clamp(0, 99))});
      return false;
    }
  }

  void shareVideo(MediaItem item, Function(bool) callback) async {
    bool success = true;

    if (kIsWeb) {
      try {
        final videoUrl = item.videoUrl ?? "";
        final videoTitle = item.name ?? "Video";

        if (videoUrl.isNotEmpty) {
          // Update share count immediately for web
          item.shareCount = item.shareCount! + 1;
          sendEvent("shareItem", {"alias": item.alias!, "shareCount": item.shareCount!, "type": "video"});
        SocialService.instance.log('share', item.alias);

          await SharePlus.instance.share(
            ShareParams(
              uri: Uri.parse(videoUrl),
              sharePositionOrigin: shareOrigin(),
              downloadFallbackEnabled: true,
            ),
          );
        } else {
          success = false;
        }
      } catch (exception) {
        success = false;
      }
    } else {
      // For mobile, download and share the file as before
      File file = File(await getVideoFilePath(item.fileName ?? item.alias, item.groupAlias));
      if (!(await file.exists())) {
        _isVideoDownloadingController.sink.add(item);
        isDownloading = true;

        try {
          await downloadFromUrlToPath(file.path, item.videoUrl ?? "", () {});
        } catch (exception) {
          success = false;
        }
        _isVideoDownloadingController.sink.add(null);
        isDownloading = false;
      }
      if (success) {
        item.shareCount = item.shareCount! + 1;
        sendEvent("shareItem", {"alias": item.alias!, "shareCount": item.shareCount!, "type": "video"});
        SocialService.instance.log('share', item.alias);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile('${file.path}')],
            text: 'https://bolola.org/c/${item.alias}',
            sharePositionOrigin: shareOrigin(),
            downloadFallbackEnabled: true,

          ),
        );
      }
    }

    callback(success);
  }

  void scheduleNotification(String title, String subtitle) async {
    // print("scheduling one with $title and $subtitle");
    var rng = new Random();
    var androidPlatformChannelSpecifics =
        AndroidNotificationDetails("10", "bolola", importance: Importance.high, priority: Priority.high, ticker: 'ticker');
    var iOSPlatformChannelSpecifics = DarwinNotificationDetails();
    var platformChannelSpecifics = NotificationDetails(android: androidPlatformChannelSpecifics, iOS: iOSPlatformChannelSpecifics);
    await flutterLocalNotificationsPlugin.show(rng.nextInt(100000), title, subtitle, platformChannelSpecifics, payload: 'item x');
  }

  fetchSources() async {
    _dataLoadingController.sink.add(true);
    repository.fetchData(
      () {
        _dataLoadingController.sink.add(false);
        saveUpdateDateTime(DateTime.now());
      },
    );
  }

  @override
  void dispose() {
    _isLoadingController.close();
  }

  Future<void> toggleFavoriteAudio(MediaItem item) {
    return repository.toggleFavoriteAudio(item);
  }

  Future<void> toggleFavoriteVideo(MediaItem item) async {
    await repository.toggleFavoriteVideo(item);
    SocialService.instance.log(item.isFavorite == true ? 'fav' : 'unfav', item.alias);
  }

  bool checkSendingTime() {
    if (DateTime.now().millisecondsSinceEpoch - lastMessageSendTime < 30000 && !isAdminUser) {
      showToast("Պետք է անցնի 30 վարկյան վերջին ուղարկման պահից");
      return false;
    }
    return true;
  }

  bool sendMessage(String name, String links, String message) {
    if (checkSendingTime()) {
      repository.sendUserMessage(name, links, message);
      lastMessageSendTime = DateTime.now().millisecondsSinceEpoch;
      return true;
    }
    return false;
  }

  void sendFix(MediaItem item, String message) {
    if (checkSendingTime()) {
      repository.sendSuggestion("userFixes", item, message);
      lastMessageSendTime = DateTime.now().millisecondsSinceEpoch;
    }
  }

  void sendKeywordSuggestion(MediaItem item, String message) {
    if (checkSendingTime()) {
      repository.sendSuggestion("userSuggestions", item, message);
      lastMessageSendTime = DateTime.now().millisecondsSinceEpoch;
    }
  }

  void addKeywordFromSuggestion(MediaItem item, String keyword, Function() callback) {
    if (checkSendingTime()) {
      repository.addKeywordFromSuggestion(item, keyword, callback);
      lastMessageSendTime = DateTime.now().millisecondsSinceEpoch;
    }
  }

  void saveTitle(MediaItem item, String title, Function() callback) {
    repository.saveTitle(item, title, callback);
  }

  Future<void> updateItem(
    MediaItem item,
  ) async {
    await repository.updateMedia(item);
  }

  void removeSuggestion(MediaItem item, String suggestion, Function() callback) {
    repository.removeSuggestion(item, suggestion, callback);
  }

  void setLoading(bool loading) {
    this.isLoading = loading;
    _dataLoadingController.sink.add(loading);
  }

  void updateChartItem(MediaItem item) {
    repository.updateChartItem(item);
  }

  void fetchSuggestions() {
    repository.fetchSuggestions();
  }

  /// Get all user messages
  Future<List<UserMessage>> getUserMessages() async {
    return await repository.getUserMessages();
  }

  /// Remove a specific user message
  Future<void> removeUserMessage(String deviceId, int messageIndex) async {
    await repository.removeUserMessage(deviceId, messageIndex);
  }

  /// Migrate database between environments
  Future<bool> migrateDatabase(Function(bool) callback) async {
    bool success = await repository.migrateDatabase();
    callback.call(success);
    return success;
  }

  Future<bool> sendNotification(String topic, String title, String message) async {
    return await repository.sendNotification(topic, title, message);
  }

  /// Get admin users list from Firestore
  Future<List<String>> getAdminUsers() async {
    return await repository.getAdminUsers();
  }
}
