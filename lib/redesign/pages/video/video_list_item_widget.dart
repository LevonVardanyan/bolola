import 'package:cached_network_image/cached_network_image.dart';
import 'package:politicsstatements/redesign/pages/trim/trim_page.dart';
import 'package:politicsstatements/redesign/services/social_service.dart';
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

import '../../widgets/source_link.dart';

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
        final shares = widget.item.shareCount ?? 0;
        final moment = hasSourceLink(widget.item) ? sourceMomentLabel(widget.item) : '';
        return Padding(
          padding: const EdgeInsets.fromLTRB(AppTheme.mediaCardPadding, 10, 0, 14),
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
                    const SizedBox(height: 4),
                    ValueListenableBuilder<int>(
                      valueListenable: SocialService.instance.version,
                      builder: (context, _, __) {
                      final soc = SocialService.instance;
                      final plays = soc.plays(widget.item.alias);
                      final allShares = soc.shares(widget.item.alias) > shares ? soc.shares(widget.item.alias) : shares;
                      String? topReaction;
                      int topCount = 0;
                      for (final r in SocialService.reactions) {
                        final n = soc.reactionCount(widget.item.alias, r);
                        if (n > topCount) {
                          topCount = n;
                          topReaction = r;
                        }
                      }
                      return Row(
                      children: [
                        Flexible(
                          child: Text(
                            [
                              if ((group?.name ?? "").isNotEmpty) group!.name!,
                              if (plays > 0) "${_compact(plays)} դիտում",
                              if (allShares > 0) "${_compact(allShares)} կիսում",
                              if (topReaction != null) "${SocialService.reactionEmoji[topReaction]} ${_compact(topCount)}",
                            ].join("  ·  "),
                            style: AppTheme.mediaItemSubtitleStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (hasSourceLink(widget.item)) ...[
                          const SizedBox(width: 8),
                          _buildMomentChip(moment),
                        ],
                      ],
                    );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              buildFavoriteButton(),
              buildShareButton(),
              _buildMoreButton(),
            ],
          ),
        );
      },
    );
  }

  String _compact(int n) {
    if (n >= 1000000) return "${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M";
    if (n >= 1000) return "${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K";
    return "$n";
  }

  Widget _reactionPill(String r) {
    final soc = SocialService.instance;
    final mine = soc.myReaction(widget.item.alias) == r;
    final n = soc.reactionCount(widget.item.alias, r);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => soc.react(widget.item.alias ?? '', r),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: mine ? AppTheme.accent.withValues(alpha: 0.18) : AppTheme.cardDark,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: mine ? AppTheme.accent : AppTheme.dividerDark),
        ),
        child: Text('${SocialService.reactionEmoji[r]}${n > 0 ? '  ${_compact(n)}' : ''}',
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 15)),
      ),
    );
  }

  Widget _buildMomentChip(String moment) {
    return InkWell(
      onTap: () => openSourceLink(context, widget.item, 'row_chip'),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.dividerDark),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.smart_display_rounded, size: 13, color: AppTheme.textSecondary2),
            const SizedBox(width: 3),
            Text(moment.isNotEmpty ? moment : "YouTube", style: AppTheme.mediaItemSubtitleStyle.copyWith(fontSize: 11.5)),
          ],
        ),
      ),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Text(
                  widget.item.name ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.mediaItemTitleStyle.copyWith(fontSize: 15),
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: SocialService.instance.version,
                builder: (context, _, __) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: Row(
                    children: [
                      for (final r in SocialService.reactions) ...[
                        _reactionPill(r),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
              const Divider(color: AppTheme.dividerDark, height: 12),
              if (hasSourceLink(widget.item))
                tile(
                  Icons.smart_display_outlined,
                  "Դիտել YouTube-ում${sourceMomentLabel(widget.item).isNotEmpty ? ' (${sourceMomentLabel(widget.item)})' : ''}",
                  () => openSourceLink(context, widget.item, 'more_sheet'),
                ),
              tile(Icons.content_cut_rounded, "Կտրել և կիսվել", () => openTrim(context, widget.appBloc, widget.item, source: 'more_sheet')),
              tile(Icons.subtitles_outlined, "Կիսվել ենթագրերով", shareCaptioned),
              tile(Icons.download_rounded, "Պահել հեռախոսում", downloadVideo),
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
