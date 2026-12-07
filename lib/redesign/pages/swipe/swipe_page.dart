import 'dart:math';

import 'package:politicsstatements/redesign/pages/trim/trim_page.dart';
import 'package:politicsstatements/redesign/services/social_service.dart';
import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/services/subscription_service.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:politicsstatements/redesign/widgets/source_link.dart';
import 'package:video_player/video_player.dart';

/// Opens swipe mode for Bolola Plus subscribers; others see the paywall first.
/// [groupItems] null = mix from all groups.
Future<void> openSwipeMode(BuildContext context, AppBloc appBloc, {List<MediaItem>? groupItems, String? groupTitle, MediaItem? startItem, required String source}) async {
  sendEvent('swipe_mode_tap', {
    'source': source,
    'mode': groupItems == null ? 'mix' : 'group',
    'group': groupTitle ?? '',
    'subscribed': SubscriptionService.instance.isSubscribed.value ? 1 : 0,
  });
  if (!SubscriptionService.instance.isSubscribed.value) {
    final ok = await showPlusPaywall(context, source: 'swipe_$source', item: startItem, swipe: true);
    if (!ok || !context.mounted) return;
  }
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => SwipePage(appBloc: appBloc, groupItems: groupItems, groupTitle: groupTitle, startItem: startItem),
  ));
}

class SwipePage extends StatefulWidget {
  final AppBloc appBloc;
  final List<MediaItem>? groupItems;
  final String? groupTitle;
  final MediaItem? startItem;
  const SwipePage({super.key, required this.appBloc, this.groupItems, this.groupTitle, this.startItem});

  @override
  State<SwipePage> createState() => _SwipePageState();
}

class _SwipePageState extends State<SwipePage> {
  late bool _mix;
  late List<MediaItem> _items;
  final PageController _pages = PageController();
  int _current = 0;
  int _watched = 0;

  bool get _canChooseGroup => widget.groupItems != null && widget.groupItems!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _mix = !_canChooseGroup;
    _items = _buildList();
    sendEvent('swipe_mode_open', {'mode': _mix ? 'mix' : 'group', 'group': widget.groupTitle ?? '', 'count': _items.length});
  }

  List<MediaItem> _buildList() {
    final rnd = Random();
    List<MediaItem> list;
    if (_mix) {
      list = allItems.where((i) => (i.videoUrl ?? '').isNotEmpty).toList()..shuffle(rnd);
    } else {
      list = widget.groupItems!.where((i) => (i.videoUrl ?? '').isNotEmpty).toList()..shuffle(rnd);
    }
    final start = widget.startItem;
    if (start != null && (start.videoUrl ?? '').isNotEmpty) {
      list.removeWhere((i) => i.alias == start.alias);
      list.insert(0, start);
    }
    return list;
  }

  void _setMix(bool mix) {
    if (mix == _mix) return;
    sendEvent('swipe_mode_switch', {'mode': mix ? 'mix' : 'group', 'group': widget.groupTitle ?? '', 'watched': _watched});
    setState(() {
      _mix = mix;
      _items = _buildList();
      _current = 0;
    });
    if (_pages.hasClients) _pages.jumpToPage(0);
  }

  @override
  void dispose() {
    sendEvent('swipe_mode_close', {'mode': _mix ? 'mix' : 'group', 'watched': _watched});
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          _items.isEmpty
              ? const Center(child: Text('Կլիպեր չկան', style: TextStyle(color: AppTheme.textSecondary2)))
              : PageView.builder(
                  controller: _pages,
                  scrollDirection: Axis.vertical,
                  allowImplicitScrolling: true,
                  itemCount: _items.length,
                  onPageChanged: (i) => setState(() {
                    _current = i;
                    _watched++;
                  }),
                  itemBuilder: (context, i) => _SwipeClip(
                    key: ValueKey('${_mix}_${i}_${_items[i].alias}'),
                    item: _items[i],
                    appBloc: widget.appBloc,
                    active: i == _current,
                  ),
                ),
          Positioned(
            top: top + 4,
            left: 4,
            right: 8,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                const Spacer(),
                if (_canChooseGroup && SubscriptionService.instance.isSubscribed.value) ...[
                  _modeChip(widget.groupTitle ?? 'Խումբ', !_mix, () => _setMix(false)),
                  const SizedBox(width: 6),
                ],
                if (SubscriptionService.instance.isSubscribed.value) _modeChip('Խառը', _mix, () => _setMix(true)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 170),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: selected ? 1 : 0.4)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: selected ? Colors.black : Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _SwipeClip extends StatefulWidget {
  final MediaItem item;
  final AppBloc appBloc;
  final bool active;
  const _SwipeClip({super.key, required this.item, required this.appBloc, required this.active});

  @override
  State<_SwipeClip> createState() => _SwipeClipState();
}

class _SwipeClipState extends State<_SwipeClip> {
  VideoPlayerController? _c;
  bool _ready = false;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.item.videoUrl!));
    _c = c;
    c.initialize().then((_) {
      if (!mounted) return;
      c.setLooping(true);
      setState(() => _ready = true);
      _sync();
    }).catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant _SwipeClip old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      _paused = false;
      _sync();
    }
  }

  void _sync() {
    final c = _c;
    if (c == null || !_ready) return;
    if (widget.active && !_paused) {
      c.seekTo(Duration.zero);
      c.play();
    } else {
      c.pause();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  void _togglePause() {
    final c = _c;
    if (c == null || !_ready) return;
    setState(() => _paused = !_paused);
    _paused ? c.pause() : c.play();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final bottom = MediaQuery.of(context).padding.bottom;
    final group = findGroupByAlias(item.groupAlias ?? '', item.categoryAlias ?? '');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _togglePause,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: _ready
                ? AspectRatio(aspectRatio: _c!.value.aspectRatio, child: VideoPlayer(_c!))
                : (item.imageUrl ?? '').isNotEmpty
                    ? Image.network(item.imageUrl!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox())
                    : const SizedBox(),
          ),
          if (!_ready) const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.4)),
          if (_paused) Center(child: Icon(Icons.play_arrow_rounded, color: Colors.white.withValues(alpha: 0.8), size: 84)),
          // bottom gradient + title
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(16, 60, 80, 24 + bottom),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((group?.name ?? '').isNotEmpty)
                    Text(group!.name!, style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(item.name ?? '', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600, height: 1.3)),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<int>(
                    valueListenable: SocialService.instance.version,
                    builder: (context, _, __) {
                      final soc = SocialService.instance;
                      return Row(children: [
                        for (final r in SocialService.reactions)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () => soc.react(item.alias ?? '', r),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                                decoration: BoxDecoration(
                                  color: soc.myReaction(item.alias) == r ? AppTheme.accent.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: soc.myReaction(item.alias) == r ? AppTheme.accent : Colors.white24),
                                ),
                                child: Text(
                                  '${SocialService.reactionEmoji[r]}${soc.reactionCount(item.alias, r) > 0 ? ' ${SocialService.compact(soc.reactionCount(item.alias, r))}' : ''}',
                                  style: const TextStyle(color: Colors.white, fontSize: 14),
                                ),
                              ),
                            ),
                          ),
                      ]);
                    },
                  ),
                ],
              ),
            ),
          ),
          // right action rail
          Positioned(
            right: 8,
            bottom: 28 + bottom,
            child: Column(
              children: [
                _action(
                  item.isFavorite == true ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  item.isFavorite == true ? AppTheme.accent : Colors.white,
                  () async {
                    await widget.appBloc.toggleFavoriteVideo(item);
                    sendEvent('swipe_favorite', {'alias': item.alias ?? '', 'on': item.isFavorite == true ? 1 : 0});
                    if (mounted) setState(() {});
                  },
                ),
                _action(Icons.share_rounded, Colors.white, () {
                  sendEvent('swipe_share', {'alias': item.alias ?? '', 'group': item.groupAlias ?? ''});
                  widget.appBloc.shareVideo(item, (_) {});
                }),
                _action(Icons.subtitles_rounded, Colors.white, () {
                  sendEvent('swipe_share_captioned', {'alias': item.alias ?? ''});
                  widget.appBloc.shareCaptionedVideo(item, (ok) {
                    if (!ok) showToast('Ենթագրերով տարբերակը դեռ պատրաստ չէ');
                  });
                }),
                _action(Icons.content_cut_rounded, Colors.white, () {
                  _c?.pause();
                  openTrim(context, widget.appBloc, item, source: 'swipe');
                }),
                _action(Icons.download_rounded, Colors.white, () {
                  widget.appBloc.saveVideo(item, (ok) => showToast(ok ? 'Պահպանվեց պատկերասրահում' : 'Չհաջողվեց պահել'));
                }),
                if (hasSourceLink(item))
                  _action(Icons.smart_display_rounded, Colors.white, () {
                    _c?.pause();
                    openSourceLink(context, item, 'swipe');
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, Color color, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Material(
          color: Colors.black.withValues(alpha: 0.35),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(11), child: Icon(icon, color: color, size: 28)),
          ),
        ),
      );
}
