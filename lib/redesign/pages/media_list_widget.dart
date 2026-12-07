import 'dart:async';
import 'package:politicsstatements/redesign/services/social_service.dart';
import 'package:politicsstatements/redesign/pages/swipe/swipe_page.dart';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/pages/audio/audios_list_widget.dart';
import 'package:politicsstatements/redesign/pages/sheets/sorting_type_sheet.dart';
import 'package:politicsstatements/redesign/pages/video/video_list_widget.dart';
import 'package:politicsstatements/redesign/resources/prefs.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/utils/constants.dart';
import 'package:politicsstatements/redesign/utils/popup_utils.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:politicsstatements/redesign/widgets/commong_widgets.dart';
import 'package:rxdart/rxdart.dart';
import 'package:swipe_refresh/swipe_refresh.dart';

import '../resources/models/media_item.dart';

// Constants for better maintainability
class _MediaListConstants {
  static const double webStatusBarTopMargin = 12.0;
  static const double actionBarHeight = 48.0;
  static const double searchBarHeight = 44.0;
  static const double controlsBarHeight = 52.0;
  static const double blurSigma = 7.5;
  static const int searchDebounceMs = 100;
  static const int pageAnimationDurationMs = 300;

  // Padding constants
  static const double horizontalPadding = 12.0;
  static const double autoPlayTopPadding = 8.0;
  static const double autoPlayRightPadding = 16.0;
  static const double autoPlayBarHeightActual = 32.0;

  // Icon sizes
  static const double backIconSize = 36.0;
}

class MediaListView extends StatefulWidget {
  List<MediaItem> items;
  List<String>? groupSortingTypes;
  AppBloc appBloc;
  bool showActionBar = false;
  bool showSearch = true;
  bool? isAutoPlayDefault;
  bool showSortAndShuffle = true;

  bool focusOnSearch = false;
  bool showAd = true;
  String actionBarTitle = "";
  String searchText = "Որոնում այս խմբում";
  String textWhenEmpty = "";
  Function(int)? tabChanged;
  Function()? backClicked;
  /// Optional extra row under the search bar (e.g. trending period chips), 44 px tall.
  Widget? headerExtra;
  _MediaListViewState state = _MediaListViewState();

  MediaListView(this.appBloc, this.items,
      {this.groupSortingTypes,
      this.showSearch = true,
      this.showAd = true,
      this.showActionBar = false,
      this.textWhenEmpty = "",
      this.searchText = "Որոնում այս խմբում",
      this.actionBarTitle = "",
      this.focusOnSearch = false,
      this.isAutoPlayDefault,
      this.showSortAndShuffle = true,
      this.tabChanged,
      this.headerExtra,
      Key? key,
      this.backClicked})
      : super(key: key);

  setItems(List<MediaItem> items) {
    this.items = items;
    state.itemsUpdated();
  }

  @override
  State<StatefulWidget> createState() {
    return this.state = _MediaListViewState();
  }

  bool isEmpty() {
    return items.isEmpty;
  }
}

class _MediaListViewState extends State<MediaListView> with TickerProviderStateMixin {
  late TabController tabController;
  late PageController pageController;

  List<String> searchSortingTypes = [SEARCH_SORT_TYPE_ORDER, SEARCH_SORT_TYPE_POPULAR];
  String groupSortingType = SORT_TYPE_MIXED.toString();
  String searchSortingType = SEARCH_SORT_TYPE_ORDER.toString();
  bool isAudio = false;
  bool? isAutoPlay;

  Timer? searchTimer;
  bool isSearching = false;
  String previousQuery = "";
  List<MediaItem> searchedItems = [];
  FocusNode searchFocusNode = FocusNode();

  TextEditingController searchController = TextEditingController();

  AudioListView? audioListView;
  VideoListWidget? videoListView;

  // Computed properties for better readability
  bool get shouldShowAutoPlayBar => isAutoPlay != null && !kIsWeb;
  
  bool get shouldShowControlPanel => shouldShowAutoPlayBar || (_shouldShowShuffleButton() || _shouldShowSortingWidget());

  bool get hasEmptySearchResults => isSearching && searchedItems.isEmpty;

  bool get hasEmptyItems => widget.items.isEmpty && !isSearching;

  /// Height of the system status bar / notch (read without a BuildContext).
  double get _statusBarHeight {
    if (kIsWeb) return _MediaListConstants.webStatusBarTopMargin;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    return view.padding.top / view.devicePixelRatio;
  }

  /// Calculate the top offset for the content based on various UI elements
  double _calculateTopOffset() {
    double offset = _statusBarHeight;
    if (widget.showActionBar) offset += _MediaListConstants.actionBarHeight;
    if (widget.showSearch) offset += _MediaListConstants.searchBarHeight;
    if (widget.headerExtra != null) offset += 44;
    offset += _MediaListConstants.controlsBarHeight;
    return offset;
  }

  itemsUpdated() {
    audioListView?.setItems(widget.items);
    videoListView?.updateItems(widget.items);
  }

  cancelSearch() {
    if (isSearching) {
      isSearching = false;
      widget.appBloc.isSearching = false;
      previousQuery = "";
      searchedItems.clear();
      searchController.text = "";
      audioListView?.setItems(widget.items);
      videoListView?.updateItems(widget.items);
      setState(() {});
    }
  }

  search(String query, bool searchInAll) async {
    if (searchTimer?.isActive == true) searchTimer?.cancel();
    searchTimer = Timer(Duration(milliseconds: _MediaListConstants.searchDebounceMs), () async {
      if (!isAudio) videoListView?.stopAll();
      if (isAudio) audioListView?.stopAll();

      isSearching = true;
      widget.appBloc.isSearching = true;
      String lowerCase = query.toLowerCase();
      sendEvent("search", {"query": lowerCase});
      if (lowerCase.isEmpty) {
        cancelSearch();
        return;
      }
      List<MediaItem> foundItems = [];
      if (widget.items.isEmpty) {
        // if (searchInAll) {
        foundItems.addAll(searchInMediaList(lowerCase, searchSortingType, allItems.toList()));
        // } else {
        //   foundItems.addAll(searchInMediaList(lowerCase, searchSortingType, searchedItems));
        // }
      } else {
        foundItems.addAll(searchInMediaList(lowerCase, searchSortingType, widget.items));
      }
      if (foundItems.isEmpty) {
        searchedItems.clear();
      }
      searchedItems = foundItems;
      if (widget.items.isEmpty) SocialService.instance.logSearch(lowerCase, foundItems.length);
      if (mounted) {
        audioListView?.setItems(searchedItems);
        videoListView?.updateItems(searchedItems);
      }
      previousQuery = query;
      setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    tabController = TabController(
      initialIndex: 0,
      length: 2,
      vsync: this,
    );
    pageController = PageController(initialPage: 0);
    pageController.addListener(() {
      isAudio = pageController.page == 1;
      widget.tabChanged?.call(pageController.page!.toInt());
      tabController.index = pageController.page!.toInt();
    });
    tabController.addListener(() {
      isAudio = tabController.index == 1;
      widget.tabChanged?.call(tabController.index);
    });
    isAutoPlay = widget.isAutoPlayDefault;

    double topOffest = _calculateTopOffset();
    audioListView = AudioListView(
      widget.appBloc,
      widget.items,
      isAutoPlay: widget.isAutoPlayDefault == true,
      topOffset: topOffest,
    );
    videoListView = VideoListWidget(
      appBloc: widget.appBloc,
      initialItems: widget.items,
      isAutoPlay: widget.isAutoPlayDefault == true,
      topOffset: topOffest,
    );
    //
    if (widget.focusOnSearch) {
      searchFocusNode.requestFocus();
    }
  }

  changeAutoPlay() {
    setState(() {
      isAutoPlay = !isAutoPlay!;
      videoListView?.setAutoPlay(isAutoPlay!);
      audioListView?.setIsAutoPlay(isAutoPlay!);
      saveIsAutoPlay(isAutoPlay!);
    });
  }

  @override
  Widget build(BuildContext context) {
    double topOffest = _calculateTopOffset();
    return Column(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            color: Colors.transparent,
            child: Stack(
              children: [
                Container(
                  child: hasEmptySearchResults
                      ? Center(
                          child: Text(
                            "Փորձեք այլ կերպ",
                            style: AppTheme.mediaItemSubtitleStyle,
                          ),
                        )
                      : hasEmptyItems
                          ? _buildEmptySearchState()
                          : PageView(
                              controller: pageController,
                              scrollBehavior: CupertinoScrollBehavior(),
                              children: [videoListView!, audioListView!],
                            ),
                ),
                ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: _MediaListConstants.blurSigma, sigmaY: _MediaListConstants.blurSigma),
                    child: Container(
                      height: topOffest,
                      width: double.infinity,
                      color: AppTheme.primaryDark.withValues(alpha: 0.86),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: _statusBarHeight),
                    if (widget.showActionBar) _buildActionBar(),
                    if (widget.showSearch)
                      SizedBox(
                        height: _MediaListConstants.searchBarHeight,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: SearchWidget(widget.searchText, searchController, searchFocusNode, (query) {
                            search(query, query.length < previousQuery.length || previousQuery.isEmpty);
                            setState(() {});
                          }, () {
                            cancelSearch();
                          }, backClick: widget.backClicked),
                        ),
                      ),
                    if (widget.headerExtra != null) SizedBox(height: 44, child: widget.headerExtra),
                    _buildControlsBar(),
                  ],
                ),
              ],
            ),
          ),
        )
      ],
    );
  }

  Widget _buildActionBar() {
    return SizedBox(
      height: _MediaListConstants.actionBarHeight,
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppTheme.textPrimary, size: 22),
          ),
          Expanded(
            child: Text(
              widget.actionBarTitle,
              style: AppTheme.headingSStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }

  void _selectTab(int page) {
    if (page == 1) {
      videoListView?.stopAll();
    } else {
      audioListView?.stopAll();
    }
    tabController.animateTo(page);
    pageController.animateToPage(page, duration: Duration(milliseconds: _MediaListConstants.pageAnimationDurationMs), curve: Curves.easeOut);
  }

  Widget _buildControlsBar() {
    return SizedBox(
      height: _MediaListConstants.controlsBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _MediaListConstants.horizontalPadding),
        child: AnimatedBuilder(
          animation: tabController,
          builder: (context, _) {
            return Row(
              children: [
                _buildModeChip(0, Icons.play_circle_fill_rounded, "Վիդեո"),
                const SizedBox(width: 8),
                _buildModeChip(1, Icons.headphones_rounded, "Աուդիո"),
                const Spacer(),
                if (shouldShowAutoPlayBar)
                  _buildIconToggle(
                    icon: isAutoPlay == true ? Icons.motion_photos_auto_rounded : Icons.motion_photos_off_outlined,
                    active: isAutoPlay == true,
                    tooltip: "Ինքնաշխատ միացում",
                    onTap: changeAutoPlay,
                  ),
                if (!isAudio && widget.items.isNotEmpty)
                  _buildIconToggle(
                    icon: Icons.swipe_vertical_rounded,
                    tooltip: "Սահեցնելու ռեժիմ",
                    onTap: () => openSwipeMode(context, widget.appBloc,
                        groupItems: widget.items, groupTitle: widget.actionBarTitle.replaceAll(RegExp(r'\s*\(\d+\)$'), ''), source: 'list_header'),
                  ),
                if (_shouldShowShuffleButton())
                  _buildIconToggle(icon: Icons.shuffle_rounded, tooltip: "Խառնել", onTap: _shuffleItems),
                if (_shouldShowSortingWidget()) _buildSortingWidget(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildModeChip(int index, IconData icon, String label) {
    final selected = tabController.index == index;
    return GestureDetector(
      onTap: () => _selectTab(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppTheme.textPrimary : AppTheme.cardDark,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: selected ? AppTheme.primaryDark : AppTheme.textSecondary2),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTheme.mediaControlLabelStyle.copyWith(
                color: selected ? AppTheme.primaryDark : AppTheme.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Empty search screen: hint + what other people are searching for.
  Widget _buildEmptySearchState() {
    final trends = widget.focusOnSearch ? SocialService.instance.searchTrends : const <String>[];
    return Padding(
      padding: EdgeInsets.fromLTRB(20, _calculateTopOffset() + 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trends.isNotEmpty) ...[
            const Text('Հիմա փնտրում են', style: TextStyle(color: AppTheme.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in trends)
                  GestureDetector(
                    onTap: () {
                      sendEvent('search_trend_tap', {'query': q});
                      searchController.text = q;
                      search(q, true);
                      setState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(color: AppTheme.cardDark, borderRadius: BorderRadius.circular(16)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.trending_up_rounded, size: 15, color: AppTheme.accent),
                        const SizedBox(width: 5),
                        Text(q, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5)),
                      ]),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 28),
          ],
          Text(widget.textWhenEmpty, style: AppTheme.mediaItemSubtitleStyle),
        ],
      ),
    );
  }

  Widget _buildIconToggle({required IconData icon, required String tooltip, required VoidCallback onTap, bool active = false}) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 22, color: active ? AppTheme.accent : AppTheme.textSecondary2),
        ),
      ),
    );
  }

  bool _shouldShowSortingWidget() {
    // Don't show if disabled by widget parameter
    if (!widget.showSortAndShuffle) return false;
    
    // Always show sorting when searching
    if (isSearching) return true;
    
    // Show sorting for non-searching state when we have sorting types
    // or provide default sorting options
    return widget.groupSortingTypes?.isNotEmpty == true || !isSearching;
  }

  Widget _buildSortingWidget() {
    if (!_shouldShowSortingWidget()) return Container();
    
    // Default sorting types for non-searching state
    List<String> defaultGroupSortingTypes = [SORT_TYPE_ORDER, SORT_TYPE_POPULAR, SORT_TYPE_MIXED];
    
    return InkWell(
      onTap: () {
        List<String> sortingTypes;
        String currentSortType;
        
        if (isSearching) {
          sortingTypes = searchSortingTypes;
          currentSortType = searchSortingType;
        } else {
          sortingTypes = widget.groupSortingTypes?.isNotEmpty == true 
              ? widget.groupSortingTypes! 
              : defaultGroupSortingTypes;
          currentSortType = groupSortingType;
        }
        
        showModal(
            context,
            ChooseSortTypeModal(sortingTypes, currentSortType, (selectedSortType) {
              if (isSearching) {
                this.searchSortingType = selectedSortType;
                reOrderItemsBySortType(searchedItems, searchSortingType);
                audioListView?.setItems(searchedItems);
                videoListView?.updateItems(searchedItems);
              } else {
                this.groupSortingType = selectedSortType;
                reOrderItemsBySortType(widget.items, groupSortingType);
                itemsUpdated();
              }
              setState(() {});
            }));
      },
      customBorder: const CircleBorder(),
      child: const Tooltip(
        message: "Դասավորել",
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(Icons.sort_rounded, size: 22, color: AppTheme.textSecondary2),
        ),
      ),
    );
  }

  bool _shouldShowShuffleButton() {
    return widget.showSortAndShuffle;
  }

  void _shuffleItems() {
    if (isSearching) {
      searchedItems.shuffle();
      audioListView?.setItems(searchedItems);
      videoListView?.updateItems(searchedItems);
    } else {
      widget.items.shuffle();
      itemsUpdated();
    }
    setState(() {});
  }

  void reOrderItemsBySortType(List<MediaItem> items, String sortingType) {
    switch (sortingType) {
      case SEARCH_SORT_TYPE_ORDER:
        items.sort((a, b) => a.name!.length - b.name!.length);
        break;
      case SEARCH_SORT_TYPE_POPULAR:
      case SORT_TYPE_POPULAR:
        items.sort((a, b) => b.shareCount! - a.shareCount!);
        break;
      case SORT_TYPE_ORDER:
        items.sort((a, b) => a.ordering! - b.ordering!);
        break;
      default:
        items.shuffle();
        break;
    }
  }
}
