import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/pages/sheets/help_us_sheet.dart';
import 'package:politicsstatements/redesign/pages/video/admin_video_list_item_widget.dart';
import 'package:politicsstatements/redesign/pages/video/video_list_item_widget.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/prefs.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/utils/constants.dart';
import 'package:politicsstatements/redesign/utils/popup_utils.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:politicsstatements/redesign/widgets/media_widgets.dart';
import 'package:rxdart/rxdart.dart';
import 'package:swipe_refresh/swipe_refresh.dart';
import 'package:video_player/video_player.dart';

/// Enhanced video list widget with improved memory management and cleaner architecture
class VideoListWidget extends StatefulWidget {
  final AppBloc appBloc;
  final List<MediaItem> initialItems;
  final double marginTop;
  final bool isAutoPlay;
  final double topOffset;
  final double scrollableTopOffset;
  final bool showDevTools;

  _VideoListWidgetState state = _VideoListWidgetState();

  VideoListWidget({
    required this.appBloc,
    required this.initialItems,
    this.marginTop = 0.0,
    this.isAutoPlay = false,
    this.topOffset = 0,
    this.scrollableTopOffset = 0,
    this.showDevTools = false,
  });

  /// Update the list of items and refresh UI
  void updateItems(List<MediaItem> newItems) {
    state.updateItems(newItems);
  }

  /// Set autoplay mode
  void setAutoPlay(bool autoPlay) {
    state.setAutoPlay(autoPlay);
  }

  /// Stop all video playback
  Future<void> stopAll() async {
    await state.stopAll();
  }

  @override
  State<VideoListWidget> createState() {
    return this.state = _VideoListWidgetState();
  }
}

class _VideoListWidgetState extends State<VideoListWidget> with WidgetsBindingObserver {
  // Video controller management
  final VideoControllerManager _controllerManager = VideoControllerManager();

  // UI state
  List<MediaItem> _items = [];
  bool _isAutoPlay = false;
  var isMobileBrowser = kIsWeb && screenWidth <= 768;

  // Refresh controller
  final _refreshController = StreamController<SwipeRefreshState>.broadcast();

  // Autoplay management: the topmost row whose video is fully visible
  // below the blurred header plays (YouTube-search style).
  Timer? _autoplayDebounce;
  final Map<int, GlobalKey> _videoKeys = {}; // by list index (aliases may repeat)
  
  // Dynamic aspect ratio based on first item
  double? _firstItemAspectRatio;

  @override
  void initState() {
    super.initState();
    _items = List.from(widget.initialItems);
    WidgetsBinding.instance.addObserver(this);
    // Disable autoplay on web
    _isAutoPlay = kIsWeb ? false : widget.isAutoPlay;

    // Fetch first item's aspect ratio for dynamic card sizing
    if (kIsWeb) {
      _fetchFirstItemAspectRatio();
    }

    // Add a small delay to ensure proper initialization on first load
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        // Trigger a rebuild to ensure proper initialization
        setState(() {});
        _scheduleAutoplay();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controllerManager.dispose();
    _refreshController.close();
    _autoplayDebounce?.cancel();
    super.dispose();
  }

  /// Update the list of items and refresh UI
  void updateItems(List<MediaItem> newItems) {
    if (!mounted) return;

    // Stop current playback
    _controllerManager.stopCurrentPlayback();

    _videoKeys.clear();

    // Update items
    setState(() {
      _items = List.from(newItems);
      _firstItemAspectRatio = null; // Reset aspect ratio
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleAutoplay());
    
    // Fetch new first item's aspect ratio for dynamic card sizing
    if (kIsWeb) {
      _fetchFirstItemAspectRatio();
    }
  }

  /// Set autoplay mode
  void setAutoPlay(bool autoPlay) {
    if (!mounted) return;
    setState(() {
      // Disable autoplay on web
      _isAutoPlay = kIsWeb ? false : autoPlay;
    });
    if (_isAutoPlay) {
      _scheduleAutoplay();
    } else {
      _controllerManager.pendingAlias = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _controllerManager.stopCurrentPlayback();
    }
  }

  /// Stop all video playback
  Future<void> stopAll() async {
    await _controllerManager.stopCurrentPlayback();
  }

  /// Schedule autoplay with debouncing
  void _scheduleAutoplay() {
    if (kIsWeb || !_isAutoPlay) return;

    _autoplayDebounce?.cancel();
    _autoplayDebounce = Timer(const Duration(milliseconds: 250), () async {
      if (!mounted || !_isAutoPlay) return;
      final alias = _pickAutoplayAlias();
      if (alias != null && _controllerManager.currentAlias != alias) {
        await _controllerManager.playVideo(alias);
      }
    });
  }

  /// Topmost item whose video frame is (almost) fully visible inside the
  /// list area below the header; falls back to the most visible one.
  String? _pickAutoplayAlias() {
    final listBox = context.findRenderObject() as RenderBox?;
    if (listBox == null || !listBox.hasSize) return null;
    final listTop = listBox.localToGlobal(Offset.zero).dy;
    final areaTop = listTop + widget.topOffset;
    final areaBottom = listTop + listBox.size.height;

    String? topmost;
    double topmostY = double.infinity;
    String? mostVisible;
    double mostVisibleFraction = 0;

    _videoKeys.forEach((index, key) {
      if (index >= _items.length) return;
      final alias = _items[index].alias ?? 'unknown_$index';
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      final visible = (bottom.clamp(areaTop, areaBottom) - top.clamp(areaTop, areaBottom));
      final fraction = box.size.height > 0 ? visible / box.size.height : 0.0;
      if (fraction >= 0.9 && top < topmostY) {
        topmostY = top;
        topmost = alias;
      }
      if (fraction > mostVisibleFraction) {
        mostVisibleFraction = fraction;
        mostVisible = alias;
      }
    });
    if (topmost != null) return topmost;
    return mostVisibleFraction >= 0.6 ? mostVisible : null;
  }

  /// Fetch the first item's aspect ratio for dynamic card sizing
  Future<void> _fetchFirstItemAspectRatio() async {
    if (_items.isEmpty || _items[0].imageUrl == null || _items[0].imageUrl!.isEmpty) {
      return;
    }

    try {
      final image = Image.network(_items[0].imageUrl!);
      final completer = Completer<void>();

      image.image.resolve(const ImageConfiguration()).addListener(
            ImageStreamListener((ImageInfo info, bool _) {
              if (mounted) {
                setState(() {
                  _firstItemAspectRatio = info.image.width / info.image.height;
                });
              }
              completer.complete();
            }, onError: (exception, stackTrace) {
              print('Error loading first item image for aspect ratio: $exception');
              completer.complete();
            }),
          );

      await completer.future;
    } catch (e) {
      print('Error fetching first item aspect ratio: $e');
    }
  }

  /// Get the number of columns based on screen width for web
  int _getWebColumnCount(double screenWidth) {
    if (screenWidth > 1200) {
      return 5;
    } else if (screenWidth > 800) {
      return 3;
    } else {
      return 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;

    // Check if it's a mobile browser (web platform with mobile screen size)

    return Container(
      color: AppTheme.primaryDark,
      height: screenHeight,
      child: (kIsWeb) ? _buildWebGridView(screenWidth) : _buildMobileListView(),
    );
  }

  /// Build web grid view
  Widget _buildWebGridView(double screenWidth) {
    final columnCount = _getWebColumnCount(screenWidth);

    // Calculate aspect ratio based on content needs
    double calculateAspectRatio() {
      if (isAdminUser) {
        return 0.65; // Static ratio for admin interface (was working well)
      } else {
        // If we have the first item's aspect ratio, calculate dynamic card size
        if (_firstItemAspectRatio != null) {
          // Calculate actual card width based on screen width and columns
          final horizontalPadding = 16.0 * 2; // left + right padding
          final crossAxisSpacing = 12.0 * (columnCount - 1); // spacing between columns
          final availableWidth = screenWidth - horizontalPadding - crossAxisSpacing;
          final cardWidth = availableWidth / columnCount;
          
          // Video aspect ratio (width/height) from thumbnail
          final videoAspectRatio = _firstItemAspectRatio!;
          
          // Calculate video height based on card width
          final videoHeight = cardWidth / videoAspectRatio;
          
          // Fixed pixel heights for seek bar + info section
          // Seek bar: ~40px, Info: ~100px = ~140px total
          final fixedHeightsPixels = 140.0;
          
          // Total card height in pixels (with 25% extra - was 15%)
          // This ensures title and actions are always visible
          final totalCardHeight = videoHeight + (fixedHeightsPixels * 1.25);
          
          // Card aspect ratio = width / height
          return cardWidth / totalCardHeight;
        }
        
        // Fallback to default ratio while aspect ratio is loading
        return 0.70; // Width:Height ratio - taller cards for better title visibility
      }
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 16.0,
        right: 16.0,
        bottom: isMobileBrowser ? 0 : 16.0,
        top:  16.0 + widget.topOffset, // Add topOffset to the top padding
      ),
      child: GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columnCount,
          crossAxisSpacing: 12, // Increased spacing between columns
          mainAxisSpacing: 16, // Increased spacing between rows
          childAspectRatio: calculateAspectRatio(),
        ),
        itemCount: _items.length,
        itemBuilder: (context, index) => _buildVideoItem(index, true),
      ),
    );
  }

  /// Build mobile list view
  Widget _buildMobileListView() {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification || notification is ScrollEndNotification) {
          _scheduleAutoplay();
        }
        return false;
      },
      child: ListView.builder(
        itemCount: _items.length,
        padding: EdgeInsets.zero,
        addAutomaticKeepAlives: false,
        itemBuilder: (context, index) => _buildVideoItem(index, false),
      ),
    );
  }

  Widget _buildVideoItem(int index, bool isWeb) {
    if (index >= _items.length) return const SizedBox.shrink();
    isMobileBrowser = kIsWeb && screenWidth <= 768;
    final item = _items[index];
    final alias = item.alias ?? 'unknown_$index';

    final videoKey = _videoKeys.putIfAbsent(index, () => GlobalKey());

    return KeyedSubtree(
      key: videoKey,
      child: Padding(
        padding: isWeb
                ? EdgeInsets.zero
                : EdgeInsets.only(
                    bottom: index == _items.length - 1 ? 200 + MediaQuery.of(context).viewInsets.bottom + 120 : 0,
                    top: index == 0 ? widget.topOffset + 8 : 0,
                  ),
        child: isAdminUser
            ? AdminVideoItemWidget(
                appBloc: widget.appBloc,
                item: item,
                onPlay: (controller) async => await _controllerManager.setCurrentController(controller),
                onControllerReady: (controller) => _controllerManager.registerController(alias, controller),
                onControllerDispose: () => _controllerManager.unregisterController(alias),
                isWebGrid: isWeb,
                showDevTools: widget.showDevTools,
                onDeleted: () {
                  setState(() {
                    _items.removeWhere((i) => i.alias == item.alias);
                  });
                },
              )
            : VideoItemWidget(
                appBloc: widget.appBloc,
                item: item,
                onPlay: (controller) async => await _controllerManager.setCurrentController(controller),
                onControllerReady: (controller) => _controllerManager.registerController(alias, controller),
                onControllerDispose: () => _controllerManager.unregisterController(alias),
                isWebGrid: isWeb,
              ),
      ),
    );
  }
}

/// Manages video player controllers with proper lifecycle management
class VideoControllerManager {
  final Map<String, VideoPlayerController> _controllers = {};
  VideoPlayerController? _currentController;
  String? _currentAlias;

  /// Alias autoplay wants to start once its controller finishes loading.
  String? pendingAlias;

  /// Get the currently playing video alias
  String? get currentAlias => _currentAlias;

  /// Register a new controller
  void registerController(String alias, VideoPlayerController? controller) {
    if (controller != null && controller.value.isInitialized) {
      _controllers[alias] = controller;
      if (pendingAlias == alias) {
        pendingAlias = null;
        playVideo(alias);
      }
    }
  }

  /// Forget a controller. The item widget owns and disposes it.
  void unregisterController(String alias) {
    final controller = _controllers.remove(alias);
    if (pendingAlias == alias) pendingAlias = null;
    if (controller != null && _currentController == controller) {
      _currentController = null;
      _currentAlias = null;
    }
  }

  /// Set the current playing controller and pause all others
  Future<void> setCurrentController(VideoPlayerController? controller) async {
    // If controller is null, it means the current video is pausing
    if (controller == null) {
      _currentController = null;
      _currentAlias = null;
      return;
    }

    // Stop all other playing videos first
    await _pauseAllExcept(controller);

    // Find the alias for this controller
    String? alias;
    _controllers.forEach((key, value) {
      if (value == controller) {
        alias = key;
      }
    });

    _currentController = controller;
    _currentAlias = alias;
  }

  /// Pause all controllers except the specified one
  Future<void> _pauseAllExcept(VideoPlayerController? exceptController) async {
    final pauseFutures = <Future>[];

    _controllers.forEach((alias, controller) {
      if (controller != exceptController && controller.value.isPlaying) {
        pauseFutures.add(controller.pause().catchError((e) {
          print('Error pausing video $alias: $e');
        }));
      }
    });

    // Wait for all pause operations to complete
    if (pauseFutures.isNotEmpty) {
      await Future.wait(pauseFutures);
    }
  }

  /// Play a specific video by alias
  Future<void> playVideo(String alias) async {
    // Don't play if it's already the current video and playing
    if (_currentAlias == alias && _currentController != null && _currentController!.value.isPlaying) {
      return;
    }

    final controller = _controllers[alias];
    if (controller == null || !controller.value.isInitialized) {
      // Start it as soon as the item's player has loaded.
      pendingAlias = alias;
      await _pauseAllExcept(null);
      _currentController = null;
      _currentAlias = null;
      return;
    }
    pendingAlias = null;

    try {
      // This will pause all other videos and set this as current
      await setCurrentController(controller);

      // Start new playback
      await controller.seekTo(Duration.zero);
      await controller.play();
    } catch (e) {
      print('Error playing video $alias: $e');
    }
  }

  /// Stop current playback
  Future<void> stopCurrentPlayback() async {
    pendingAlias = null;
    if (_currentController != null && _currentController!.value.isPlaying) {
      try {
        await _currentController!.pause();
        _currentController = null;
        _currentAlias = null;
      } catch (e) {
        print('Error stopping playback: $e');
      }
    }
  }

  /// Forget all controllers (item widgets dispose their own).
  void dispose() {
    _controllers.clear();
    pendingAlias = null;
    _currentController = null;
    _currentAlias = null;
  }
}
