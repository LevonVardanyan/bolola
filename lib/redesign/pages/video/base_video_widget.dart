import 'dart:async';

import 'package:politicsstatements/redesign/services/social_service.dart';
import 'package:politicsstatements/redesign/services/subscription_service.dart';
import 'package:politicsstatements/redesign/widgets/source_link.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/pages/sheets/help_us_sheet.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/utils/popup_utils.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:rxdart/rxdart.dart';
import 'package:video_player/video_player.dart';

import '../../resources/prefs.dart';

/// Base class for video widgets with common functionality
abstract class BaseVideoWidget extends StatefulWidget {
  final AppBloc appBloc;
  final MediaItem item;
  final Future<void> Function(VideoPlayerController?) onPlay;
  final Function(VideoPlayerController?) onControllerReady;
  final VoidCallback onControllerDispose;
  final bool isWebGrid;

  const BaseVideoWidget({
    Key? key,
    required this.appBloc,
    required this.item,
    required this.onPlay,
    required this.onControllerReady,
    required this.onControllerDispose,
    this.isWebGrid = false,
  }) : super(key: key);
}

abstract class BaseVideoWidgetState<T extends BaseVideoWidget> extends State<T> {
  VideoPlayerController? _controller;
  bool _isPlaying = false;
  bool _isInitializing = false;
  bool _hasError = false;
  bool _isPlayerInitialized = false;
  String? _errorMessage;
  int _retryCount = 0;
  static const int _maxRetries = 2;
  double? _imageAspectRatio;
  bool _isDisposing = false;

  // Stream for UI updates
  final _updateStream = BehaviorSubject<bool>();

  @override
  void initState() {
    super.initState();
    // Initialize player immediately for mobile for better UX
    // For web, player will be initialized only when user clicks to play
    if (!kIsWeb) {
      _initializePlayer();
    }
    // Fetch image aspect ratio for web
    if (kIsWeb) {
      _fetchImageAspectRatio();
    }
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.videoUrl != widget.item.videoUrl || oldWidget.item.imageUrl != widget.item.imageUrl) {
      _disposeController();
      _isPlayerInitialized = false;
      _isInitializing = false;
      // Re-fetch image aspect ratio if image URL changed
      if (kIsWeb && oldWidget.item.imageUrl != widget.item.imageUrl) {
        _imageAspectRatio = null;
        _fetchImageAspectRatio();
      }
    }
  }

  @override
  void dispose() {
    _isDisposing = true;
    _updateStream.close();
    _disposeController();
    super.dispose();
  }

  /// Initialize video player (called only when needed)
  Future<void> _initializePlayer() async {
    if (_isPlayerInitialized || _isInitializing || _isDisposing || !mounted) return;

    setState(() {
      _isInitializing = true;
    });

    final videoUrl = widget.item.videoUrl;
    if (videoUrl == null || videoUrl.isEmpty) {
      setState(() {
        _hasError = true;
        _errorMessage = 'Video URL is empty';
        _isInitializing = false;
      });
      return;
    }

    try {
      // Create controller with platform-specific headers
      if (kIsWeb) {
        _controller = VideoPlayerController.networkUrl(
          Uri.parse(videoUrl),
          httpHeaders: {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
            'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept',
          },
        );
      } else {
        // For mobile, use specific headers to handle range requests properly
        _controller = VideoPlayerController.networkUrl(
          Uri.parse(videoUrl),
          httpHeaders: {
            'User-Agent': 'Flutter VideoPlayer',
            'Accept': '*/*',
            'Accept-Encoding': 'identity',
            'Connection': 'keep-alive',
          },
        );
      }

      await _controller!.initialize();

      if (!mounted || _isDisposing) {
        _controller?.dispose();
        _controller = null;
        return;
      }

      _controller!.setLooping(false);
      _controller!.addListener(_onPlayerStateChanged);
      _controller!.addListener(_trackSocial);

      widget.onControllerReady(_controller);

      if (!mounted || _isDisposing) return;

      setState(() {
        _isInitializing = false;
        _hasError = false;
        _isPlayerInitialized = true;
      });
    } catch (e) {
      print('Error initializing video player for ${widget.item.alias}: $e');

      // Special handling for iOS range request errors
      if (!kIsWeb && e.toString().contains('byte range') && _retryCount == 0) {
        _retryCount++;
        print('Retrying with simplified headers due to range request error...');

        try {
          // Retry with minimal headers for iOS range request issues
          _controller = VideoPlayerController.networkUrl(
            Uri.parse(videoUrl),
            httpHeaders: {
              'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 14_0 like Mac OS X) AppleWebKit/605.1.15',
            },
          );

          await _controller!.initialize();

          if (!mounted || _isDisposing) {
            _controller?.dispose();
            _controller = null;
            return;
          }

          _controller!.setLooping(false);
          _controller!.addListener(_onPlayerStateChanged);
          widget.onControllerReady(_controller);

          if (!mounted || _isDisposing) return;

          setState(() {
            _isInitializing = false;
            _hasError = false;
            _isPlayerInitialized = true;
          });
          return;
        } catch (retryError) {
          print('Retry also failed: $retryError');
        }
      }

      // Standard retry logic for other errors
      if (_retryCount < _maxRetries && mounted && !_isDisposing) {
        _retryCount++;
        print('Retrying video initialization (attempt $_retryCount)...');

        // Wait a bit before retrying
        await Future.delayed(const Duration(milliseconds: 500));

        if (mounted && !_isDisposing) {
          _initializePlayer();
          return;
        }
      }

      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = 'Failed to load video: ${e.toString().contains('byte range') ? 'Server configuration issue' : 'Network error'}';
          _isInitializing = false;
        });
      }
    }
  }

  /// Handle player state changes
  void _onPlayerStateChanged() {
    if (!mounted || _controller == null || _isDisposing) return;

    try {
      final isPlaying = _controller!.value.isPlaying;
      if (_isPlaying != isPlaying) {
        if (mounted && !_isDisposing) {
          setState(() {
            _isPlaying = isPlaying;
          });
          _updateStream.add(isPlaying);
        }
      }
    } catch (e) {
      // Ignore errors from disposed controller
      print('Error in player state change: $e');
    }
  }

  /// Dispose controller safely
  void _disposeController() {
    if (_controller != null) {
      try {
        final controller = _controller!;
        _controller = null;
        _isPlayerInitialized = false;
        controller.removeListener(_onPlayerStateChanged);
        widget.onControllerDispose();
        controller.dispose();
      } catch (e) {
        print('Error disposing controller: $e');
      }
    }
  }

  /// Fetch image aspect ratio from URL
  Future<void> _fetchImageAspectRatio() async {
    if (widget.item.imageUrl == null || widget.item.imageUrl!.isEmpty) return;

    try {
      final image = Image.network(widget.item.imageUrl!);
      final completer = Completer<void>();

      image.image.resolve(const ImageConfiguration()).addListener(
            ImageStreamListener((ImageInfo info, bool _) {
              if (mounted) {
                setState(() {
                  _imageAspectRatio = info.image.width / info.image.height;
                });
              }
              completer.complete();
            }, onError: (exception, stackTrace) {
              print('Error loading image for aspect ratio: $exception');
              completer.complete();
            }),
          );

      await completer.future;
    } catch (e) {
      print('Error fetching image aspect ratio: $e');
    }
  }

  bool _wasPlaying = false;
  bool _completeLogged = false;

  /// Counts plays (start from the beginning) and full views for the social counters.
  void _trackSocial() {
    final c = _controller;
    if (c == null) return;
    final v = c.value;
    if (v.isPlaying && !_wasPlaying && v.position.inMilliseconds < 400) {
      SocialService.instance.log('play', widget.item.alias);
      _completeLogged = false;
    }
    final d = v.duration.inMilliseconds;
    if (!_completeLogged && d > 0 && v.position.inMilliseconds >= d - 250) {
      _completeLogged = true;
      SocialService.instance.log('complete', widget.item.alias);
    }
    _wasPlaying = v.isPlaying;
  }

  /// Handle play/pause button tap
  Future<void> onPlayTap() async {
    if (_isDisposing || !mounted) return;

    // Initialize player if not already initialized
    if (!_isPlayerInitialized && !_isInitializing) {
      await _initializePlayer();
    }

    if (!mounted || _isDisposing || _controller == null || !_controller!.value.isInitialized) return;

    try {
      if (_isPlaying) {
        if (!_isDisposing && _controller != null) {
          await _controller!.pause();
        }
        if (!_isDisposing && mounted) {
          await widget.onPlay(null);
        }
      } else {
        if (!_isDisposing && mounted) {
          await widget.onPlay(_controller);
        }
        if (!_isDisposing && _controller != null) {
          await _controller!.seekTo(Duration.zero);
          await _controller!.play();
        }
      }
    } catch (e) {
      print('Error toggling playback: $e');
    }
  }

  /// Build the video player area
  Widget buildVideoPlayer() {
    return GestureDetector(
      onTap: onPlayTap,
      behavior: HitTestBehavior.opaque,
      child: _hasError
          ? buildErrorWidget()
          : _controller != null && _controller!.value.isInitialized
              ? buildVideoWidget()
              : buildPlaceholderWidget(),
    );
  }

  /// Build video widget with player
  Widget buildVideoWidget() {
    if (_controller == null || _isDisposing) {
      return buildPlaceholderWidget();
    }

    // For web, use image aspect ratio if available, otherwise use video's aspect ratio
    // For mobile, always use video's aspect ratio
    double aspectRatio;
    if (kIsWeb && _imageAspectRatio != null) {
      aspectRatio = _imageAspectRatio!;
    } else {
      aspectRatio = _controller!.value.aspectRatio == 0 ? 16 / 9 : _controller!.value.aspectRatio;
    }

    // For web, use nested structure to match thumbnail layout
    // For mobile, use simple structure that was already working
    if (kIsWeb && _imageAspectRatio != null) {
      final videoAspectRatio = _controller!.value.aspectRatio == 0 ? 16 / 9 : _controller!.value.aspectRatio;
      return AspectRatio(
        aspectRatio: aspectRatio,
        child: Container(
          color: AppTheme.primaryDark,
          child: Stack(
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: videoAspectRatio,
                  child: VideoPlayer(_controller!),
                ),
              ),
              buildPlayPauseOverlay(),
            ],
          ),
        ),
      );
    } else {
      // Mobile: the clip keeps its own shape (landscape or portrait). Tall
      // clips are capped in height and centred, never cropped or filled.
      final videoAspectRatio = _controller!.value.aspectRatio == 0 ? 16 / 9 : _controller!.value.aspectRatio;
      return _naturalFrame(
        aspectRatio: videoAspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VideoPlayer(_controller!),
            buildPlayPauseOverlay(),
            Positioned(left: 0, right: 0, bottom: 0, child: buildProgressLine()),
          ],
        ),
      );
    }
  }

  /// Sizes a clip at its own aspect ratio, full width, at most 70% of the
  /// screen tall.
  Widget _naturalFrame({required double aspectRatio, required Widget child}) {
    final maxHeight = MediaQuery.of(context).size.height * 0.7;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: ClipRRect(borderRadius: BorderRadius.circular(AppTheme.mediaCardRadius), child: child),
        ),
      ),
    );
  }

  /// Cached thumbnail of the clip (first frame made by the server).
  Widget buildThumbnail() {
    final url = widget.item.imageUrl;
    if (url == null || url.isEmpty) return Container(color: AppTheme.surfaceDark);
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (context, url) => Container(color: AppTheme.surfaceDark),
      errorWidget: (context, url, error) => Container(color: AppTheme.surfaceDark),
    );
  }

  /// Thin progress line along the bottom edge of the video (YouTube style).
  Widget buildProgressLine() {
    if (_controller == null || _isDisposing) return const SizedBox.shrink();
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _controller!,
      builder: (context, value, child) {
        final ms = value.duration.inMilliseconds;
        if (ms <= 0 || (!value.isPlaying && value.position == Duration.zero)) return const SizedBox(height: 3);
        return LinearProgressIndicator(
          value: (value.position.inMilliseconds / ms).clamp(0.0, 1.0),
          minHeight: 3,
          backgroundColor: Colors.white24,
          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
        );
      },
    );
  }

  /// Build play/pause overlay
  Widget buildPlayPauseOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.transparent,
        child: StreamBuilder<bool>(
          stream: _updateStream.stream,
          builder: (context, snapshot) {
            return Stack(
              children: [
                // Play/Pause icon
                Center(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 300),
                    opacity: _isPlaying ? 0.0 : 1.0,
                    child: _buildPlayBadge(),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPlayBadge({bool loading = false}) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.45),
      ),
      child: loading
          ? const CupertinoActivityIndicator(color: AppTheme.white, radius: 12)
          : const Icon(Icons.play_arrow_rounded, color: AppTheme.white, size: 34),
    );
  }

  /// Build error widget
  Widget buildErrorWidget() {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              color: AppTheme.primaryDark,
            ),
          ),
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: AppTheme.textSecondary2,
                  size: 48,
                ),
                const SizedBox(height: 8),
                Text(
                  _errorMessage ?? 'Video error',
                  style: AppTheme.mediaItemSubtitleStyle,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Build placeholder widget
  Widget buildPlaceholderWidget() {
    // For web, use thumbnails if available
    if (kIsWeb && widget.item.imageUrl != null && widget.item.imageUrl!.isNotEmpty) {
      // If aspect ratio is not computed yet, show loading placeholder
      if (_imageAspectRatio == null) {
        return AspectRatio(
          aspectRatio: 16 / 9, // Default aspect ratio while loading
          child: Stack(
            children: [
              Container(
                color: AppTheme.primaryDark,
              ),
              Center(
                child: const CupertinoActivityIndicator(
                  color: AppTheme.accent,
                  radius: 16,
                ),
              ),
            ],
          ),
        );
      }

      // Use the same structure as video player: outer AspectRatio with inner centered content
      return AspectRatio(
        aspectRatio: _imageAspectRatio!,
        child: Container(
          color: AppTheme.primaryDark,
          child: Stack(
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: _imageAspectRatio!,
                  child: Image.network(
                    widget.item.imageUrl!,
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return Container(
                        color: AppTheme.primaryDark,
                        child: const Center(
                          child: CupertinoActivityIndicator(
                            color: AppTheme.white,
                            radius: 16,
                          ),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) {
                      return Container(
                        color: AppTheme.primaryDark,
                        child: const Center(
                          child: Icon(
                            Icons.image_not_supported,
                            color: AppTheme.textSecondary2,
                            size: 40,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              // Play button or loading spinner overlay
              Center(
                child: _isInitializing
                    ? const CupertinoActivityIndicator(
                        color: AppTheme.accent,
                        radius: 16,
                      )
                    : Icon(
                        Icons.play_arrow_rounded,
                        color: AppTheme.accent,
                        size: 40,
                      ),
              ),
            ],
          ),
        ),
      );
    } else {
      // Mobile: the thumbnail at its own size with a play badge (spinner
      // while the player loads).
      final url = widget.item.imageUrl;
      if (url == null || url.isEmpty) {
        return _naturalFrame(
          aspectRatio: 16 / 9,
          child: Container(
            color: AppTheme.surfaceDark,
            child: Center(child: _buildPlayBadge(loading: _isInitializing)),
          ),
        );
      }
      return CachedNetworkImage(
        imageUrl: url,
        fadeInDuration: const Duration(milliseconds: 120),
        imageBuilder: (context, imageProvider) {
          return _ThumbnailFrame(
            image: imageProvider,
            frameBuilder: (aspectRatio) => _naturalFrame(
              aspectRatio: aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image(image: imageProvider, fit: BoxFit.cover),
                  Center(child: _buildPlayBadge(loading: _isInitializing)),
                ],
              ),
            ),
          );
        },
        placeholder: (context, url) => _naturalFrame(aspectRatio: 16 / 9, child: Container(color: AppTheme.surfaceDark)),
        errorWidget: (context, url, error) => _naturalFrame(
          aspectRatio: 16 / 9,
          child: Container(
            color: AppTheme.surfaceDark,
            child: Center(child: _buildPlayBadge(loading: _isInitializing)),
          ),
        ),
      );
    }
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    return '${duration.inMinutes}:${twoDigits(duration.inSeconds.remainder(60))}';
  }

  bool _isValidDuration(Duration duration) {
    return duration.inMilliseconds > 0 && duration.inHours < 24;
  }

  Widget _buildSeekBarContent({
    required Duration position,
    required Duration duration,
    ValueChanged<double>? onChanged,
  }) {
    final progress = duration.inMilliseconds > 0
        ? position.inMilliseconds / duration.inMilliseconds
        : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Text(_formatDuration(position), style: AppTheme.mediaItemDurationStyle),
          const SizedBox(width: 8),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: AppTheme.accent,
                inactiveTrackColor: AppTheme.dividerDark,
                thumbColor: AppTheme.accent,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                trackHeight: 3,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                overlayColor: AppTheme.accent.withValues(alpha: 0.1),
              ),
              child: Slider(
                value: progress.clamp(0.0, 1.0),
                onChanged: onChanged,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(_formatDuration(duration), style: AppTheme.mediaItemDurationStyle),
        ],
      ),
    );
  }

  Widget _buildSeekBarPlaceholder() {
    return Visibility(
      visible: false,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: _buildSeekBarContent(
        position: Duration.zero,
        duration: Duration.zero,
        onChanged: null,
      ),
    );
  }

  Widget buildSeekBar() {
    if (_controller == null || !_controller!.value.isInitialized || _isDisposing) {
      return _buildSeekBarPlaceholder();
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _controller!,
      builder: (context, value, child) {
        if (!value.isPlaying && value.position == Duration.zero) {
          return _buildSeekBarPlaceholder();
        }
        final duration = value.duration;
        return _buildSeekBarContent(
          position: value.position,
          duration: duration,
          onChanged: _isValidDuration(duration)
              ? (val) {
                  if (!_isDisposing && _controller != null) {
                    _controller!.seekTo(Duration(
                      milliseconds: (val * duration.inMilliseconds).round(),
                    ));
                  }
                }
              : null,
        );
      },
    );
  }

  // Getters for protected access
  bool get isPlaying => _isPlaying;

  bool get isInitializing => _isInitializing;

  bool get hasError => _hasError;

  bool get isPlayerInitialized => _isPlayerInitialized;

  VideoPlayerController? get controller => _controller;

  Stream<bool> get updateStream => _updateStream.stream;

  // Common button implementations - reused by both admin and regular video widgets
  Widget buildFavoriteButton() {
    return InkWell(
      onTap: () async {
        closeKeyboard(context);
        await widget.appBloc.toggleFavoriteVideo(widget.item);
        // Trigger UI update immediately after favorite status changes
        setState(() {});
      },
      child: SizedBox(
        width: AppTheme.mediaActionButtonSize,
        height: AppTheme.mediaActionButtonSize,
        child: Icon(
          widget.item.isFavorite == true ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
          size: AppTheme.mediaIconSize,
          color: widget.item.isFavorite == true ? AppTheme.accentMagenta : AppTheme.textSecondary2,
        ),
      ),
    );
  }

  Widget buildDownloadButton() {
    // Only show download button on Android
    if (!isAndroid()) {
      return SizedBox(width: AppTheme.mediaActionButtonSize, height: AppTheme.mediaActionButtonSize);
    }

    return StreamBuilder<MediaItem?>(
      stream: widget.appBloc.isVideoDownloadingStream,
      builder: (context, snapshot) {
        final isDownloading = snapshot.data?.alias == widget.item.alias;
        return isDownloading
            ? const SizedBox(
                width: AppTheme.mediaActionButtonSize,
                height: AppTheme.mediaActionButtonSize,
                child: CupertinoActivityIndicator(color: AppTheme.textSecondary2),
              )
            : InkWell(
                onTap: () => downloadVideo(),
                child: const SizedBox(
                  width: AppTheme.mediaActionButtonSize,
                  height: AppTheme.mediaActionButtonSize,
                  child: Icon(Icons.download_rounded, size: AppTheme.mediaIconSize, color: AppTheme.textSecondary2),
                ),
              );
      },
    );
  }

  Widget buildShareButton() {
    return StreamBuilder<MediaItem?>(
      stream: widget.appBloc.isVideoDownloadingStream,
      builder: (context, snapshot) {
        final isDownloading = kIsWeb ? false : (snapshot.data?.alias == widget.item.alias);
        return isDownloading
            ? SizedBox(
                width: AppTheme.mediaActionButtonSize,
                height: AppTheme.mediaActionButtonSize,
                child: const CupertinoActivityIndicator(color: AppTheme.textSecondary2),
              )
            : Builder(builder: (btnContext) => InkWell(
                onTap: () {
                  setShareOrigin(btnContext);
                  shareVideo();
                },
                child: SizedBox(
                  width: AppTheme.mediaActionButtonSize,
                  height: AppTheme.mediaActionButtonSize,
                  child: Icon(
                    isiOS() ? Icons.ios_share_rounded : Icons.share_rounded,
                    size: AppTheme.mediaIconSize,
                    color: AppTheme.textSecondary2,
                  ),
                ),
              ));
      },
    );
  }

  Widget buildHelpUsButton() {
    return InkWell(
      onTap: () => showHelpUsModal(),
      child: const SizedBox(
        width: AppTheme.mediaActionButtonSize,
        height: AppTheme.mediaActionButtonSize,
        child: Icon(
          Icons.edit_outlined,
          size: AppTheme.mediaIconSize,
          color: AppTheme.textSecondary2,
        ),
      ),
    );
  }

  Future<void> downloadVideo() async {
    closeKeyboard(context);
    if (!SubscriptionService.instance.isSubscribed.value) {
      final ok = await showPlusPaywall(context, source: 'download', item: widget.item, feature: 'download');
      if (!ok || !mounted) return;
    }
    if (widget.appBloc.isDownloading) return;
    widget.appBloc.saveVideo(widget.item, (success) {
      showToast(success ? "Պահպանվեց պատկերասրահում" : "Չհաջողվեց պահել");
    });
  }

  Future<void> shareCaptioned() async {
    closeKeyboard(context);
    if (!SubscriptionService.instance.isSubscribed.value) {
      final ok = await showPlusPaywall(context, source: 'share_captioned', item: widget.item, feature: 'captions');
      if (!ok || !mounted) return;
    }
    if (widget.appBloc.isDownloading) return;
    widget.appBloc.shareCaptionedVideo(widget.item, (success) {
      if (!success) showToast("Ենթագրերով տարբերակը դեռ պատրաստ չէ, փորձիր ավելի ուշ");
    });
  }

  void shareVideo() {
    if (!kIsWeb && widget.appBloc.isDownloading) return;

    closeKeyboard(context);
    widget.appBloc.shareVideo(widget.item, (success) {
      if (success) {
        if (kIsWeb) {
          // Show success feedback for web since sharing URL is instant
          showToast("Հղումը կիսվեց");
        }
      } else {
        if (kIsWeb) {
          showToast("Չհաջողվեց կիսել հղումը");
        }
      }
    });
  }

  void showHelpUsModal() {
    closeKeyboard(context);
    showModal(context, HelpUsModal(widget.appBloc, widget.item));
  }
}


/// Resolves an image's real width/height so the thumbnail frame can use the
/// clip's own aspect ratio (no letterbox, no crop).
class _ThumbnailFrame extends StatefulWidget {
  final ImageProvider image;
  final Widget Function(double aspectRatio) frameBuilder;

  const _ThumbnailFrame({required this.image, required this.frameBuilder});

  @override
  State<_ThumbnailFrame> createState() => _ThumbnailFrameState();
}

class _ThumbnailFrameState extends State<_ThumbnailFrame> {
  static final Map<Object, double> _ratioCache = {};
  double? _aspectRatio;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _aspectRatio = _ratioCache[widget.image];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_aspectRatio != null) return;
    _stream = widget.image.resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener((info, _) {
      final ratio = info.image.width / info.image.height;
      _ratioCache[widget.image] = ratio;
      if (mounted) setState(() => _aspectRatio = ratio);
    });
    _stream!.addListener(_listener!);
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.frameBuilder(_aspectRatio ?? 16 / 9);
  }
}
