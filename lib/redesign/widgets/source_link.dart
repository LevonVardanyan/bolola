import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:politicsstatements/redesign/resources/models/media_item.dart';
import 'package:politicsstatements/redesign/resources/theme.dart';
import 'package:politicsstatements/redesign/services/subscription_service.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';
import 'package:url_launcher/url_launcher.dart';

const String kTermsUrl = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';
const String kPrivacyUrl = 'https://bolola.org/privacy/';

bool hasSourceLink(MediaItem item) => (item.sourceUrl ?? '').startsWith('http');

/// "29:14" from a youtube ?t= link, or empty.
String sourceMomentLabel(MediaItem item) {
  final t = Uri.tryParse(item.sourceUrl ?? '')?.queryParameters['t'];
  final s = int.tryParse((t ?? '').replaceAll('s', ''));
  if (s == null) return '';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

Future<void> openSourceLink(BuildContext context, MediaItem item, String source) async {
  final subs = SubscriptionService.instance;
  final params = <String, Object>{
    'source': source,
    'alias': item.alias ?? '',
    'group': item.groupAlias ?? '',
    'subscribed': subs.isSubscribed.value ? 1 : 0,
  };
  sendEvent('source_link_tap', params);
  if (subs.isSubscribed.value) {
    await launchUrl(Uri.parse(item.sourceUrl!), mode: LaunchMode.externalApplication);
    sendEvent('source_link_open', params);
    return;
  }
  final bought = await showPlusPaywall(context, source: source, item: item);
  if (bought) {
    await launchUrl(Uri.parse(item.sourceUrl!), mode: LaunchMode.externalApplication);
    sendEvent('source_link_open', {...params, 'subscribed': 1, 'after_purchase': 1});
  } else {
    sendEvent('paywall_close', {...params, 'bought': 0});
  }
}

/// Bolola Plus paywall. Returns true when the user is subscribed afterwards.
Future<bool> showPlusPaywall(BuildContext context, {required String source, MediaItem? item, bool swipe = false, String? feature}) async {
  feature ??= swipe ? 'swipe' : 'source_link';
  final subs = SubscriptionService.instance;
  sendEvent('paywall_show', {'source': source, 'alias': item?.alias ?? '', 'group': item?.groupAlias ?? '', 'feature': feature});
  final bought = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surfaceDark,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => _Paywall(item: item, source: source, feature: feature!),
  );
  return bought == true && subs.isSubscribed.value;
}

class _Paywall extends StatefulWidget {
  final MediaItem? item;
  final String source;
  final String feature;
  const _Paywall({required this.item, required this.source, required this.feature});

  @override
  State<_Paywall> createState() => _PaywallState();
}

class _PaywallState extends State<_Paywall> {
  final subs = SubscriptionService.instance;

  @override
  void initState() {
    super.initState();
    subs.isSubscribed.addListener(_onChange);
  }

  @override
  void dispose() {
    subs.isSubscribed.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (subs.isSubscribed.value && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final price = subs.product?.price;
    final moment = widget.item != null ? sourceMomentLabel(widget.item!) : '';
    final store = defaultTargetPlatform == TargetPlatform.iOS ? 'App Store' : 'Google Play';
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppTheme.dividerDark, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(gradient: AppTheme.accentGradient, borderRadius: BorderRadius.circular(16)),
                child: const Icon(Icons.smart_display_rounded, color: Colors.white, size: 32),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Bolola Plus',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textPrimary, fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            ..._features(moment),
            const SizedBox(height: 20),
            ValueListenableBuilder<bool>(
              valueListenable: subs.isBusy,
              builder: (context, busy, _) {
                final enabled = price != null && !busy;
                return SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: enabled ? () => subs.buy(widget.source) : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.accent,
                      disabledBackgroundColor: AppTheme.cardDark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
                    ),
                    child: busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : Text(
                            price != null ? 'Բաժանորդագրվել · $price / ամիս' : 'Բաժանորդագրությունը հիմա հասանելի չէ',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Ամսական բաժանորդագրություն, ինքնաշխատ երկարաձգվում է ամեն ամիս։ Կարող ես չեղարկել ցանկացած պահի $store-ի կարգավորումներում։',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 11.5, height: 1.35),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _link('Վերականգնել գնումը', () => subs.restore(widget.source)),
                _dot(),
                _link('Պայմաններ', () => launchUrl(Uri.parse(kTermsUrl), mode: LaunchMode.externalApplication)),
                _dot(),
                _link('Գաղտնիություն', () => launchUrl(Uri.parse(kPrivacyUrl), mode: LaunchMode.externalApplication)),
              ],
            ),
          ],
        ),
      ),
    ),
    );
  }

  List<Widget> _features(String moment) {
    final list = <List<Object>>[
      ['swipe', Icons.swipe_vertical_rounded, 'Սահեցնելու ռեժիմ', 'Թերթիր կլիպերը մեկը մյուսի հետևից՝ խառը կամ մեկ խմբից։'],
      ['source_link', Icons.smart_display_rounded, 'Բնօրինակը YouTube-ում',
          'Բացիր տեսանյութը հենց այն պահից, որտեղ ասվել է ֆրազը${moment.isNotEmpty ? ' (այս մեկը՝ $moment)' : ''}։'],
      ['captions', Icons.subtitles_rounded, 'Կիսվիր ենթագրերով', 'Ուղարկիր կլիպը ֆրազի տեքստով՝ հասկանալի առանց ձայնի։'],
      ['trim', Icons.content_cut_rounded, 'Կտրիր կլիպը', 'Ընտրիր կլիպի ուզածդ հատվածը, ապա կիսվիր կամ պահիր։'],
      ['download', Icons.download_rounded, 'Պահիր հեռախոսում', 'Ներբեռնիր ցանկացած կլիպ քո պատկերասրահ։'],
      ['request', Icons.movie_filter_rounded, 'Պատվիրիր կլիպ', 'Գրիր ֆրազը կամ պահը, և մենք կկտրենք այն քեզ համար։'],
    ];
    list.sort((x, y) => (x[0] == widget.feature ? 0 : 1) - (y[0] == widget.feature ? 0 : 1));
    return [
      for (final f in list) ...[
        _feature(f[1] as IconData, f[2] as String, f[3] as String, highlight: f[0] == widget.feature),
        const SizedBox(height: 8),
      ]
    ];
  }

  Widget _feature(IconData icon, String title, String text, {bool highlight = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.cardDark,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: highlight ? AppTheme.accent : AppTheme.dividerDark),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: highlight ? AppTheme.accent : AppTheme.textPrimary, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(text, style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 13, height: 1.3)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _dot() => const Text('·', style: TextStyle(color: AppTheme.textSecondary2));

  Widget _link(String text, VoidCallback onTap) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 32)),
        child: Text(text, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12, decoration: TextDecoration.underline)),
      );
}
