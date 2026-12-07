import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/popups/edit_group_popup.dart';
import 'package:politicsstatements/redesign/resources/prefs.dart';
import 'package:politicsstatements/redesign/resources/sourceData.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/services/admin_upload_service.dart';
import '../resources/models/media_group.dart';
import '../resources/models/media_item.dart';

class MediaGroupWidget extends StatelessWidget {
  final String groupAlias;
  final String categoryAlias;
  final AppBloc appBloc;
  final Function() onClick;
  final VoidCallback? onDeleted;
  final VoidCallback? onEdited;

  const MediaGroupWidget(this.appBloc, this.groupAlias, this.categoryAlias, this.onClick, {Key? key, this.onDeleted, this.onEdited}) : super(key: key);

  Future<void> _confirmDeleteGroup(BuildContext context, MediaGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardDark,
        title: const Text('Delete Group', style: AppTheme.popupTitleStyle),
        content: Text(
          'Delete "${group.name}" and all its ${group.items?.length ?? 0} items?\nThis cannot be undone.',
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
      await service.deleteGroup(group.alias ?? '');
      for (var category in medias?.categories ?? []) {
        category.groups?.removeWhere((g) => g.alias == group.alias);
      }
      onDeleted?.call();
    } catch (e) {
      if (kDebugMode) print('Error deleting group: $e');
    }
  }

  Future<void> _handleEditGroup(BuildContext context, MediaGroup group) async {
    final result = await showEditGroupPopup(context, group);
    if (result != null) {
      final groupData = result['group'] as Map<String, dynamic>?;
      if (groupData != null) {
        group.name = groupData['name'] as String? ?? group.name;
        group.iconUrl = groupData['iconUrl'] as String? ?? group.iconUrl;
        group.ordering = groupData['ordering'] as int? ?? group.ordering;
        group.isNewGroup = groupData['isNewGroup'] as int? ?? group.isNewGroup;
        onEdited?.call();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const double size = 76.0;
    MediaGroup? group = findGroupByAlias(groupAlias, categoryAlias);
    final bool isNew = group != null && (group.isNewGroup ?? 0) == 1;
    final bool isLoading = medias?.isGroupEmpty(group) == true && group?.items == null;
    final String iconUrl = group?.iconUrl ?? "";

    Widget avatar = Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: AppTheme.cardDark),
      clipBehavior: Clip.antiAlias,
      child: iconUrl.isEmpty
          ? const Center(child: CupertinoActivityIndicator(color: AppTheme.textSecondary2))
          : CachedNetworkImage(
              imageUrl: iconUrl,
              fit: BoxFit.cover,
              placeholder: (context, url) => Container(color: AppTheme.cardDark),
              errorWidget: (context, url, error) => const Icon(Icons.movie_outlined, color: AppTheme.textSecondary2),
            ),
    );

    // New groups get a gradient ring, like a story that hasn't been seen.
    avatar = Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isNew ? AppTheme.accentGradient : null,
        color: isNew ? null : AppTheme.dividerDark,
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(shape: BoxShape.circle, color: AppTheme.primaryDark),
        child: avatar,
      ),
    );

    return InkWell(
      onTap: onClick,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 90,
        height: 128,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                avatar,
                if (isLoading)
                  const Positioned.fill(child: Center(child: CupertinoActivityIndicator(color: AppTheme.white))),
                if (isNew)
                  Positioned(
                    bottom: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        gradient: AppTheme.accentGradient,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppTheme.primaryDark, width: 1.5),
                      ),
                      child: const Text(
                        'ՆՈՐ',
                        style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (showAdminUI && group != null)
                  Positioned(
                    top: -4,
                    right: -6,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _adminButton(Icons.edit_outlined, AppTheme.textPrimary, () => _handleEditGroup(context, group)),
                        const SizedBox(width: 2),
                        _adminButton(Icons.delete_outline, AppTheme.accent, () => _confirmDeleteGroup(context, group)),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              group?.name ?? "",
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _adminButton(IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle),
        child: Icon(icon, color: color, size: 15),
      ),
    );
  }
}
