import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/pages/media_list_widget.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/prefs.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/services/social_service.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';

/// Top tab: trending today / this week (from plays, shares, favourites) or all-time shares.
class MediaTopChartPage extends StatefulWidget {
  final AppBloc appBloc;
  final Function()? backClick;

  const MediaTopChartPage(this.appBloc, {super.key, this.backClick});

  @override
  State<StatefulWidget> createState() => _MediaTopChartPageState();
}

class _MediaTopChartPageState extends State<MediaTopChartPage> {
  static const _windows = ['day', 'week', 'all'];
  static const _labels = {'day': 'Այսօր', 'week': 'Շաբաթվա', 'all': 'Բոլոր ժամանակների'};
  String _window = 'week';
  List<MediaItem>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _items = null);
    List<MediaItem> list;
    if (_window == 'all') {
      list = List<MediaItem>.from(chartList);
    } else {
      final aliases = await SocialService.instance.trending(_window);
      final byAlias = {for (final i in allItems) i.alias: i};
      list = [for (final a in aliases) if (byAlias[a] != null) byAlias[a]!];
      if (list.isEmpty) list = List<MediaItem>.from(chartList);
    }
    if (mounted) setState(() => _items = list);
  }

  void _select(String w) {
    if (w == _window) return;
    sendEvent('top_window', {'window': w});
    _window = w;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final chips = Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Row(
        children: [
          for (final w in _windows) ...[
            _chip(w),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
    return Container(
      color: AppTheme.primaryDark,
      child: Column(
        children: [
          Expanded(
            child: _items == null
                ? const Center(child: CupertinoActivityIndicator(color: AppTheme.accent))
                : MediaListView(
                    widget.appBloc,
                    _items!,
                    key: ValueKey(_window),
                    showSearch: true,
                    searchText: "Որոնում պոպուլյարներում",
                    headerExtra: chips,
                    showAd: false,
                    showActionBar: false,
                    backClicked: widget.backClick,
                    isAutoPlayDefault: isAutoPlay,
                    showSortAndShuffle: false,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String w) {
    final selected = w == _window;
    return GestureDetector(
      onTap: () => _select(w),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppTheme.textPrimary : AppTheme.cardDark,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          _labels[w]!,
          style: TextStyle(color: selected ? AppTheme.primaryDark : AppTheme.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
