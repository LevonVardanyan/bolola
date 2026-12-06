import 'package:politicsstatements/redesign/resources/repository.dart';
import 'package:politicsstatements/redesign/utils/constants.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';

import 'models/media_category.dart';
import 'models/media_group.dart';
import 'models/media_item.dart';
import 'models/medias.dart';
import 'models/sources.dart';

List<MediaItem> selectedItems = [];

Medias? medias;

List<MediaItem> favorites = [];
List<MediaItem> chartList = [];

Set<MediaItem> allItems = {};

List<SourceLinkItem> sourceLinks = [
  SourceLinkItem(name: "Ազատություն Ռադիոկայան", url: "https://www.youtube.com/user/azatutyunradio"),
  SourceLinkItem(name: "CivilNetTV", url: "https://www.youtube.com/user/CivilNetTV"),
  SourceLinkItem(name: "Գոռ Վարդանյան", url: "https://www.facebook.com/gorvardanyandirector/"),
  SourceLinkItem(name: "Կարգին TV", url: "https://www.youtube.com/user/KarginTV"),
  SourceLinkItem(name: "Կիսաբաց Լուսամուտներ", url: "https://www.youtube.com/user/KlisabacLusamutner"),
  SourceLinkItem(name: "Շարմ հոլդինգ", url: "https://www.youtube.com/user/sharmholding"),
];

int searchByMistake = 0;

MediaItem? findItemByAlias(String itemAlias, String groupAlias, String categoryAlias) {
  for (MediaCategory category in medias?.categories ?? []) {
    if (category.alias == categoryAlias) {
      for (MediaGroup group in category.groups ?? []) {
        if (group.alias == groupAlias) {
          for (MediaItem item in group.items ?? []) {
            if (item.alias == itemAlias) return item;
          }
        }
      }
    }
  }
  return null;
}

MediaGroup? findGroupByAlias(String groupAlias, String categoryAlias) {
  for (MediaCategory category in medias?.categories ?? []) {
    if (category.alias == categoryAlias) {
      for (MediaGroup group in category.groups ?? []) {
        if (group.alias == groupAlias) {
          return group;
        }
      }
    }
  }
  return null;
}

MediaItem? findChartItem(String itemAlias) {
  for (MediaItem item in chartList ?? []) {
    if (item.alias == itemAlias) return item;
  }
  return null;
}

List<MediaItem> findModeratingItems(String mediaType) {
  List<MediaItem> items = [];
  for (MediaCategory category in medias?.categories ?? []) {
    for (MediaGroup group in category.groups ?? []) {
      for (MediaItem item in group.items ?? []) {
        if (item.suggestedKeywords?.isNotEmpty == true) items.add(item);
      }
    }
  }
  return items;
}

List<MediaItem> searchInMediaList(String query, String sort, List<MediaItem> items) {
  final replacedMistakesQuery = repository.replaceMistakesEnglishForSearch(repository.replaceArmenianForSearch(query).toLowerCase());
  final replacedAllQuery = repository.replaceAllEnglishForSearch(repository.replaceArmenianForSearch(query).toLowerCase());
  final List<String> mistakesQueryWords = replacedMistakesQuery.split(" ")..removeWhere((w) => w.isEmpty);
  final List<String> allQueryWords = replacedAllQuery.split(" ")..removeWhere((w) => w.isEmpty);

  bool containsPhrase(String text) => text.contains(replacedMistakesQuery) || text.contains(replacedAllQuery);

  bool containsAllWords(List<String> words) {
    for (int l = 0; l < allQueryWords.length; l++) {
      bool found = false;
      for (final word in words) {
        if (word.contains(allQueryWords[l]) || (l < mistakesQueryWords.length && word.contains(mistakesQueryWords[l]))) {
          found = true;
          break;
        }
      }
      if (!found) return false;
    }
    return true;
  }

  // Tiers, best first: whole query in the title, whole query in a keyword,
  // every query word in the title, every query word in title or keywords,
  // then related keywords (meaning/situation) last, so they only add results
  // below the exact matches.
  final tiers = [<MediaItem>[], <MediaItem>[], <MediaItem>[], <MediaItem>[], <MediaItem>[]];
  for (MediaItem mediaItem in items) {
    final titleText = " " + mediaItem.titleKeywords.join(" ");
    final allText = " " + (mediaItem.allKeywords ?? []).join(" ");
    final relatedText = " " + mediaItem.relatedSearchKeywords.join(" ");
    if (containsPhrase(titleText)) {
      tiers[0].add(mediaItem);
    } else if (containsPhrase(allText)) {
      tiers[1].add(mediaItem);
    } else if (allQueryWords.isNotEmpty && containsAllWords(titleText.split(" "))) {
      tiers[2].add(mediaItem);
    } else if (allQueryWords.isNotEmpty && containsAllWords(allText.split(" "))) {
      tiers[3].add(mediaItem);
    } else if (relatedText.length > 1 &&
        (containsPhrase(relatedText) || (allQueryWords.isNotEmpty && containsAllWords((allText + relatedText).split(" "))))) {
      tiers[4].add(mediaItem);
    }
  }

  final List<MediaItem> resultItems = [];
  for (final tier in tiers) {
    tier.sort((a, b) {
      return sort == SEARCH_SORT_TYPE_ORDER ? a.name!.length - b.name!.length : b.shareCount! - a.shareCount!;
    });
    resultItems.addAll(tier);
  }
  return resultItems;
}

/// Update favorites and chartList with latest data from allItems source
/// This ensures that after admin updates, the favorites and top chart pages show updated information
void updateFavoritesAndChartFromSource() {
  // Update favorites list with data from allItems
  for (int i = 0; i < favorites.length; i++) {
    MediaItem favoriteItem = favorites[i];
    MediaItem? sourceItem = allItems.firstWhere(
      (item) => item.alias == favoriteItem.alias,
      orElse: () => favoriteItem,
    );
    
    if (sourceItem != favoriteItem) {
      // Update the favorite item with fresh data from source while preserving favorite status
      sourceItem.isFavorite = true;
      favorites[i] = sourceItem;
    }
  }
  
  // Update chartList with data from allItems
  for (int i = 0; i < chartList.length; i++) {
    MediaItem chartItem = chartList[i];
    MediaItem? sourceItem = allItems.firstWhere(
      (item) => item.alias == chartItem.alias,
      orElse: () => chartItem,
    );
    
    if (sourceItem != chartItem) {
      // Preserve the share count from chart and update other fields from source
      int? originalShareCount = chartItem.shareCount;
      chartList[i] = sourceItem;
      chartList[i].shareCount = originalShareCount;
    }
  }
  
  // Re-sort chartList by share count
  chartList.sort((a, b) => b.shareCount! - a.shareCount!);
}
