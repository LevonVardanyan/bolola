import 'package:politicsstatements/redesign/services/api_key_service.dart';
import 'package:politicsstatements/redesign/resources/rest_client.dart';
import 'package:dio/dio.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/bloc/appBloc.dart';
import 'package:politicsstatements/redesign/resources/repository.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/services/subscription_service.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:politicsstatements/redesign/widgets/source_link.dart';

/// Bolola Plus: ask for a phrase/moment to be cut into a clip.
Future<void> openClipRequest(BuildContext context, AppBloc appBloc, {required String source}) async {
  sendEvent('clip_request_tap', {'source': source, 'subscribed': SubscriptionService.instance.isSubscribed.value ? 1 : 0});
  if (!SubscriptionService.instance.isSubscribed.value) {
    final ok = await showPlusPaywall(context, source: 'request_$source', feature: 'request');
    if (!ok || !context.mounted) return;
  }
  final text = TextEditingController();
  final show = TextEditingController();
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surfaceDark,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) {
      bool sending = false;
      return StatefulBuilder(builder: (ctx, setS) {
        InputDecoration deco(String hint) => InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: AppTheme.textSecondary2),
              filled: true,
              fillColor: AppTheme.cardDark,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            );
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Պատվիրիր կլիպ', style: TextStyle(color: AppTheme.textPrimary, fontSize: 19, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text('Գրիր ֆրազը կամ նկարագրիր պահը։ Կկտրենք և կավելացնենք հավելվածում։',
                  style: TextStyle(color: AppTheme.textSecondary2, fontSize: 13)),
              const SizedBox(height: 14),
              TextField(
                controller: text,
                maxLines: 3,
                maxLength: 300,
                style: const TextStyle(color: AppTheme.textPrimary),
                decoration: deco('Օր.՝ «մի հատ վիսկի», Կարգին կասետ 3'),
              ),
              TextField(
                controller: show,
                maxLength: 80,
                style: const TextStyle(color: AppTheme.textPrimary),
                decoration: deco('Հաղորդում / ֆիլմ (ոչ պարտադիր)'),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: sending
                      ? null
                      : () async {
                          if (text.text.trim().length < 3) return;
                          setS(() => sending = true);
                          final ok = await appBloc.requestClip(text.text.trim(), show.text.trim());
                          if (ctx.mounted) Navigator.of(ctx).pop(ok);
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  ),
                  child: sending
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                      : const Text('Ուղարկել', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        );
      });
    },
  );
  if (sent == true) showToast('Ստացանք, շնորհակալություն');
  if (sent == false) showToast('Չհաջողվեց ուղարկել, փորձիր կրկին');
}

/// Admin list of clip requests (Firestore clipRequests).
class ClipRequestsPage extends StatelessWidget {
  const ClipRequestsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final col = repository.firebaseDB.collection('clipRequests');
    return Scaffold(
      backgroundColor: AppTheme.primaryDark,
      appBar: AppBar(
        backgroundColor: AppTheme.primaryDark,
        foregroundColor: AppTheme.textPrimary,
        title: const Text('Clip requests'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: col.orderBy('createdAt', descending: true).limit(300).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppTheme.accent));
          final docs = snap.data!.docs;
          if (docs.isEmpty) return const Center(child: Text('No requests yet', style: TextStyle(color: AppTheme.textSecondary2)));
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(color: AppTheme.dividerDark, height: 1),
            itemBuilder: (context, i) {
              final d = docs[i].data();
              final done = d['status'] == 'done';
              final when = DateTime.fromMillisecondsSinceEpoch((d['createdAt'] ?? 0) as int);
              return ListTile(
                title: Text(d['text'] ?? '',
                    style: TextStyle(color: done ? AppTheme.textSecondary2 : AppTheme.textPrimary, decoration: done ? TextDecoration.lineThrough : null)),
                subtitle: Text(
                  [if ((d['group'] ?? '').toString().isNotEmpty) d['group'], d['platform'] ?? '', '${when.day}.${when.month}.${when.year}'].join(' · '),
                  style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 12),
                ),
                trailing: Checkbox(
                  value: done,
                  activeColor: AppTheme.accent,
                  onChanged: (v) => docs[i].reference.update({'status': v == true ? 'done' : 'new'}),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Admin: searches that found nothing in the last 30 days — the list of clips to cut next.
class MissingSearchesPage extends StatelessWidget {
  const MissingSearchesPage({super.key});

  Future<List<Map<String, dynamic>>> _load() async {
    await ApiKeyService().waitForInitialization();
    final r = await Dio().get('$baseUrl/search-trends/missing',
        queryParameters: {'days': 30}, options: Options(headers: {'x-api-key': ApiKeyService().apiKey ?? ''}));
    return List<Map<String, dynamic>>.from(r.data['items'] ?? []);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primaryDark,
      appBar: AppBar(backgroundColor: AppTheme.primaryDark, foregroundColor: AppTheme.textPrimary, title: const Text('Searches with no result')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _load(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}', style: const TextStyle(color: AppTheme.textSecondary2)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppTheme.accent));
          final items = snap.data!;
          if (items.isEmpty) return const Center(child: Text('Nothing yet', style: TextStyle(color: AppTheme.textSecondary2)));
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(color: AppTheme.dividerDark, height: 1),
            itemBuilder: (context, i) => ListTile(
              title: Text(items[i]['q'] ?? '', style: const TextStyle(color: AppTheme.textPrimary)),
              trailing: Text('${items[i]['noResult']}×', style: const TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w700)),
            ),
          );
        },
      ),
    );
  }
}
