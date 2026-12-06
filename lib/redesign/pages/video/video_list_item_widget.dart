import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/pages/video/base_video_widget.dart';
import 'package:politicsstatements/redesign/resources/models/media_group.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:video_player/video_player.dart';

import '../../resources/prefs.dart';

/// Enhanced video item widget with better error handling and lifecycle management
class VideoItemWidget extends BaseVideoWidget {
  const VideoItemWidget({
    Key? key,
    required AppBloc appBloc,
    required MediaItem item,
    required Future<void> Function(VideoPlayerController?) onPlay,
    required Function(VideoPlayerController?) onControllerReady,
    required VoidCallback onControllerDispose,
    bool isWebGrid = false,
  }) : super(
          key: key,
          appBloc: appBloc,
          item: item,
          onPlay: onPlay,
          onControllerReady: onControllerReady,
          onControllerDispose: onControllerDispose,
          isWebGrid: isWebGrid,
        );

  @override
  State<VideoItemWidget> createState() => _VideoItemWidgetState();
}

class _VideoItemWidgetState extends BaseVideoWidgetState<VideoItemWidget> {
  MediaGroup? get _group => findGroupByAlias(
        widget.item.groupAlias ?? '',
        widget.item.categoryAlias ?? '',
      );

  bool get _isNewGroup => (_group?.isNewGroup ?? 0) == 1;

  @override
  Future<void> onPlayTap() async {
    closeKeyboard(context);
    await super.onPlayTap();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isWebGrid) {
      return _buildWebGridLayout();
    } else {
      return _buildMobileLayout();
    }
  }

  Widget _buildWebGridLayout() {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(AppTheme.mediaCardRadius),
        border: Border.all(color: AppTheme.dividerDark),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(AppTheme.mediaCardRadius - 1),
                topRight: Radius.circular(AppTheme.mediaCardRadius - 1),
              ),
              child: Stack(
                children: [
                  Center(
                    child: buildVideoPlayer(),
                  ),
                  if (_isNewGroup)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: _buildNewBadge(),
                    ),
                ],
              ),
            ),
          ),
          buildSeekBar(),
          _buildWebVideoInfo(),
        ],
      ),
    );
  }

  Widget _buildMobileLayout() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.mediaCardPadding),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.mediaCardRadius),
              child: Stack(
                children: [
                  buildVideoPlayer(),
                  if (_isNewGroup)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: _buildNewBadge(),
                    ),
                ],
              ),
            ),
          ),
          _buildVideoInfo(),
        ],
      ),
    );
  }

  Widget _buildWebVideoInfo() {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.item.name ?? "",
            style: AppTheme.mediaItemTitleStyle.copyWith(fontSize: 14),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  "${widget.item.shareCount} shares",
                  style: AppTheme.mediaItemSubtitleStyle.copyWith(fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  buildFavoriteButton(),
                  const SizedBox(width: 8),
                  buildShareButton(),
                  const SizedBox(width: 8),
                  buildHelpUsButton(),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVideoInfo() {
    final group = _group;
    return StreamBuilder<bool>(
      stream: updateStream,
      builder: (context, snapshot) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(AppTheme.mediaCardPadding, 10, 2, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildGroupAvatar(group),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.item.name ?? "",
                      style: AppTheme.mediaItemTitleStyle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if ((group?.name ?? "").isNotEmpty) group!.name!,
                        "${widget.item.shareCount ?? 0} կիսում",
                      ].join("  ·  "),
                      style: AppTheme.mediaItemSubtitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              buildFavoriteButton(),
              buildShareButton(),
              _buildMoreButton(),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGroupAvatar(MediaGroup? group) {
    const double size = 36;
    final url = group?.iconUrl ?? "";
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: AppTheme.cardDark),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? const Icon(Icons.movie_outlined, color: AppTheme.textSecondary2, size: 18)
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) => const Icon(Icons.movie_outlined, color: AppTheme.textSecondary2, size: 18),
            ),
    );
  }

  Widget _buildMoreButton() {
    return InkWell(
      onTap: _showMoreSheet,
      customBorder: const CircleBorder(),
      child: const SizedBox(
        width: AppTheme.mediaActionButtonSize,
        height: AppTheme.mediaActionButtonSize,
        child: Icon(Icons.more_vert_rounded, size: AppTheme.mediaIconSize, color: AppTheme.textSecondary2),
      ),
    );
  }

  void _showMoreSheet() {
    closeKeyboard(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        Widget tile(IconData icon, String title, VoidCallback onTap) {
          return ListTile(
            leading: Icon(icon, color: AppTheme.textPrimary),
            title: Text(title, style: AppTheme.mediaItemTitleStyle.copyWith(fontWeight: FontWeight.w500)),
            onTap: () {
              Navigator.of(sheetContext).pop();
              onTap();
            },
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppTheme.dividerDark, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 8),
              if (isAndroid()) tile(Icons.download_rounded, "Ներբեռնել", downloadVideo),
              tile(Icons.edit_outlined, "Առաջարկել բառեր կամ ուղղում", showHelpUsModal),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNewBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        gradient: AppTheme.accentGradient,
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'ՆՈՐ',
        style: TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}
