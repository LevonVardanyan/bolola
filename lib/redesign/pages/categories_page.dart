import 'dart:io';
import 'package:politicsstatements/redesign/pages/swipe/swipe_page.dart';
import 'dart:ui';

import 'package:blur/blur.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/pages/media_group_page.dart';
import 'package:politicsstatements/redesign/pages/media_list_widget.dart';
import 'package:politicsstatements/redesign/pages/media_top_chart_page.dart';
import 'package:politicsstatements/redesign/resources/prefs.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/resources/rest_client.dart';
import 'package:politicsstatements/redesign/utils/popup_utils.dart';
import 'package:politicsstatements/redesign/widgets/media_widgets.dart';
import 'package:politicsstatements/redesign/routing/app_router.dart';

import '../resources/models/media_category.dart';
import '../resources/models/media_group.dart';
import '../resources/models/medias.dart';
import '../popups/create_group_popup.dart';
import '../popups/create_category_popup.dart';
import '../popups/edit_category_popup.dart';
import '../popups/edit_group_popup.dart';
import '../services/admin_upload_service.dart';

class CategoriesPage extends StatefulWidget {
  AppBloc appBloc;
  _CategoriesPageState state = _CategoriesPageState();

  CategoriesPage(this.appBloc);

  @override
  State<StatefulWidget> createState() {
    return this.state = _CategoriesPageState();
  }
}

class _CategoriesPageState extends State<CategoriesPage> with TickerProviderStateMixin, WidgetsBindingObserver {
  late MediaListView mediaListView;
  ScrollController scrollController = ScrollController();

  @override
  Widget build(BuildContext context) {
    final double statusTop = kIsWeb ? 8 : MediaQuery.of(context).padding.top;
    final double headerHeight = statusTop + 56 + 56;
    return StreamBuilder<bool>(
        stream: widget.appBloc.dataLoadingStream,
        initialData: false,
        builder: (context, dataLoadingSnapshot) {
          if (dataLoadingSnapshot.data == true) return WelcomeLoadingWidget();
          return Stack(
            children: [
              if (medias != null)
                ListView.builder(
                  padding: EdgeInsets.only(top: headerHeight + 4, bottom: 24),
                  itemCount: (medias?.categories?.length ?? 0) + (showAdminUI ? 1 : 0),
                  itemBuilder: (context, index) {
                    final categoryCount = medias?.categories?.length ?? 0;
                    if (index == categoryCount && showAdminUI) {
                      return _buildCreateCategoryButton();
                    }
                    return MediaCategoryWidget(
                      widget.appBloc,
                      medias!.categories![index],
                      onDeleted: () => setState(() {}),
                    );
                  },
                ),
              ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 7.5, sigmaY: 7.5),
                  child: Container(
                    height: headerHeight,
                    color: AppTheme.primaryDark.withValues(alpha: 0.86),
                    padding: EdgeInsets.only(top: statusTop),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 56,
                          child: Row(
                            children: [
                              const SizedBox(width: 16),
                              _buildWordmark(),
                              if (!isProductionEnvironment) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accentOrange.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: AppTheme.accentOrange),
                                  ),
                                  child: Text(
                                    "STAGING v${appVersion}",
                                    style: const TextStyle(color: AppTheme.accentOrange, fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                              const Spacer(),
                              _buildHeaderIcon(Icons.swipe_vertical_rounded, () => openSwipeMode(context, widget.appBloc, source: 'home_header')),
                              _buildHeaderIcon(Icons.mail_outline_rounded, () async {
                                await showSendMessagePopup(context, widget.appBloc);
                              }),
                              _buildHeaderIcon(Icons.menu_rounded, () => Scaffold.of(context).openDrawer()),
                              const SizedBox(width: 6),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                          child: InkWell(
                            onTap: () => widget.appBloc.openCategoriesSearch(),
                            borderRadius: BorderRadius.circular(22),
                            child: Container(
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppTheme.cardDark,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(width: 14),
                                  const Icon(Icons.search_rounded, color: AppTheme.textSecondary2, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      "Գտնել ֆրազը, հայատառ կամ լատինատառ",
                                      style: AppTheme.textFieldHintStyle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        });
  }

  Widget _buildWordmark() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            gradient: AppTheme.accentGradient,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 8),
        const Text(
          'Bolola',
          style: TextStyle(
            color: AppTheme.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderIcon(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(icon, color: AppTheme.textPrimary, size: 24),
      ),
    );
  }

  Widget _buildCreateCategoryButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: InkWell(
        onTap: () async {
          final result = await showCreateCategoryPopup(context);
          if (result != null) {
            final catData = result['category'] as Map<String, dynamic>?;
            if (catData != null) {
              final newCategory = MediaCategory(
                alias: catData['alias'],
                name: catData['name'],
                ordering: catData['ordering'] ?? 0,
                groups: [],
                groupNames: [],
              );
              setState(() {
                medias?.categories?.add(newCategory);
              });
            }
          }
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            color: AppTheme.cardDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppTheme.accentGreen.withValues(alpha: 0.4),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_circle_outline,
                  color: AppTheme.accentGreen, size: 22),
              const SizedBox(width: 8),
              Text(
                'Create New Category',
                style: TextStyle(
                  color: AppTheme.accentGreen,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MediaCategoryWidget extends StatefulWidget {
  final MediaCategory category;
  final AppBloc appBloc;
  final VoidCallback? onDeleted;

  const MediaCategoryWidget(this.appBloc, this.category, {Key? key, this.onDeleted}) : super(key: key);

  @override
  State<MediaCategoryWidget> createState() => _MediaCategoryWidgetState();
}

class _MediaCategoryWidgetState extends State<MediaCategoryWidget> {
  Future<void> _handleCreateGroup() async {
    final result = await showCreateGroupPopup(context, widget.category.alias ?? '');
    if (result != null) {
      final groupData = result['group'] as Map<String, dynamic>?;
      if (groupData != null) {
        final newGroup = MediaGroup(
          alias: groupData['alias'],
          name: groupData['name'],
          categoryAlias: groupData['categoryAlias'],
          iconUrl: groupData['iconUrl'] ?? '',
          count: groupData['count'] ?? 0,
          ordering: groupData['ordering'] ?? 0,
          isNewGroup: groupData['isNewGroup'] ?? 0,
          items: [],
        );
        setState(() {
          widget.category.groups?.add(newGroup);
        });
      }
    }
  }

  Future<void> _confirmDeleteCategory() async {
    final groupCount = widget.category.groups?.length ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardDark,
        title: const Text('Delete Category', style: AppTheme.popupTitleStyle),
        content: Text(
          'Delete "${widget.category.name}" and all its $groupCount groups?\nThis cannot be undone.',
          style: AppTheme.mediaItemTitleStyle,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary2)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentMagenta,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final service = AdminUploadService();
      await service.deleteCategory(widget.category.alias ?? '');
      medias?.categories?.removeWhere((c) => c.alias == widget.category.alias);
      widget.onDeleted?.call();
    } catch (e) {
      if (kDebugMode) print('Error deleting category: $e');
    }
  }

  Future<void> _handleEditCategory() async {
    final result = await showEditCategoryPopup(context, widget.category);
    if (result != null) {
      final catData = result['category'] as Map<String, dynamic>?;
      if (catData != null) {
        setState(() {
          widget.category.name = catData['name'] as String? ?? widget.category.name;
          widget.category.ordering = catData['ordering'] as int? ?? widget.category.ordering;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final int groupCount = widget.category.groups?.length ?? 0;
    final int extraItems = showAdminUI ? 1 : 0;

    return Container(
      color: AppTheme.primaryDark,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16.0, bottom: 10, top: 14, right: 16.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    widget.category.name ?? "",
                    style: const TextStyle(color: AppTheme.textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                Text("$groupCount", style: AppTheme.mediaItemSubtitleStyle),
                if (showAdminUI) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _handleEditCategory,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppTheme.accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.edit_outlined, color: AppTheme.accent, size: 18),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: _confirmDeleteCategory,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppTheme.accentMagenta.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.delete_outline, color: AppTheme.accentMagenta, size: 18),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            height: 128,
            child: ListView.builder(
              padding: const EdgeInsets.only(right: 16),
              scrollDirection: Axis.horizontal,
              itemCount: groupCount + extraItems,
              itemBuilder: (context, i) {
                if (showAdminUI && i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 16.0),
                    child: _buildCreateGroupButton(),
                  );
                }
                final groupIndex = showAdminUI ? i - 1 : i;
                return groupIndex < groupCount
                    ? Padding(
                        padding: const EdgeInsets.only(left: 16.0),
                        child: MediaGroupWidget(
                          widget.appBloc,
                          widget.category.groups![groupIndex].alias ?? "",
                          widget.category.alias!,
                          () {
                            if (showAdminUI || widget.category.groups![groupIndex].items?.isNotEmpty == true)
                              AppRouter.navigateToMediaGroup(context, widget.appBloc, widget.category.groups![groupIndex]);
                          },
                          onDeleted: () => setState(() {}),
                          onEdited: () => setState(() {}),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.only(left: 16.0),
                        child: InkWell(
                          onTap: () async {
                            await showSendMessagePopup(context, widget.appBloc);
                          },
                          child: SizedBox(
                            width: 84,
                            child: Column(
                              children: [
                                Container(
                                  width: 76,
                                  height: 76,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: AppTheme.dividerDark, width: 2),
                                  ),
                                  child: const Icon(Icons.add_rounded, color: AppTheme.textSecondary2, size: 30),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  "Ուզու՞մ եք ավելին",
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  style: AppTheme.mediaItemSubtitleStyle,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
              },
            ),
          )
        ],
      ),
    );
  }

  Widget _buildCreateGroupButton() {
    const size = 76.0;
    return Container(
      height: 128,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _handleCreateGroup,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: AppTheme.cardDark,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppTheme.accent.withValues(alpha: 0.4),
                  width: 1.5,
                  strokeAlign: BorderSide.strokeAlignInside,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.accent.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add, color: AppTheme.accent, size: 28),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Create\nNew Group',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.accent,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WelcomeLoadingWidget extends StatelessWidget {
  bool dataLoaded = false;

  WelcomeLoadingWidget({Key? key, this.dataLoaded = false}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Container(
            child: Center(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Տվյալները բեռնվում են...\nԽնդրում ենք սպասել, թե չէ\nԲոլոլայա լինելու ու ահավոր բազար",
                textAlign: TextAlign.center,
                style: AppTheme.strongStyle,
              ),
              SizedBox(
                height: 12,
              ),
              CupertinoActivityIndicator(
                color: AppTheme.accent,
                radius: 18,
              )
            ],
          ),
        )),
      ),
    );
  }
}
