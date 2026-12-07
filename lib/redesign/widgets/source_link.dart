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

/// Bolola Plus paywall (full screen). Returns true when the user is subscribed afterwards.
Future<bool> showPlusPaywall(BuildContext context, {required String source, MediaItem? item, bool swipe = false, String? feature}) async {
  feature ??= swipe ? 'swipe' : 'source_link';
  final subs = SubscriptionService.instance;
  sendEvent('paywall_show', {'source': source, 'alias': item?.alias ?? '', 'group': item?.groupAlias ?? '', 'feature': feature});
  final bought = await Navigator.of(context).push<bool>(PageRouteBuilder<bool>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, __, ___) => _Paywall(item: item, source: source, feature: feature!),
    transitionsBuilder: (_, anim, __, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(curved), child: child),
      );
    },
  ));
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

class _PaywallState extends State<_Paywall> with SingleTickerProviderStateMixin {
  final subs = SubscriptionService.instance;
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  @override
  void initState() {
    super.initState();
    subs.isSubscribed.addListener(_onChange);
  }

  @override
  void dispose() {
    subs.isSubscribed.removeListener(_onChange);
    _shine.dispose();
    super.dispose();
  }

  void _onChange() {
    if (subs.isSubscribed.value && mounted) Navigator.of(context).pop(true);
  }

  List<List<Object>> _featureList(String moment) {
    final list = <List<Object>>[
      ['swipe', Icons.swipe_vertical_rounded, 'Սահեցնելու ռեժիմ', 'Թերթիր կլիպերը մեկը մյուսի հետևից'],
      ['source_link', Icons.smart_display_rounded, 'Բնօրինակը YouTube-ում', moment.isNotEmpty ? 'Հենց այն պահից, որտեղ ասվել է ֆրազը ($moment)' : 'Հենց այն պահից, որտեղ ասվել է ֆրազը'],
      ['captions', Icons.subtitles_rounded, 'Կիսվիր ենթագրերով', 'Հասկանալի է նույնիսկ առանց ձայնի'],
      ['trim', Icons.content_cut_rounded, 'Կտրիր կլիպը', 'Ընտրիր ուզածդ հատվածը ու ուղարկիր'],
      ['download', Icons.download_rounded, 'Պահիր հեռախոսում', 'Ցանկացած կլիպ՝ քո պատկերասրահում'],
      ['request', Icons.movie_filter_rounded, 'Պատվիրիր կլիպ', 'Գրիր ֆրազը, մենք կկտրենք'],
    ];
    list.sort((x, y) => (x[0] == widget.feature ? 0 : 1) - (y[0] == widget.feature ? 0 : 1));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final price = subs.product?.price;
    final moment = widget.item != null ? sourceMomentLabel(widget.item!) : '';
    final store = defaultTargetPlatform == TargetPlatform.iOS ? 'App Store' : 'Google Play';
    final size = MediaQuery.of(context).size;
    final pad = MediaQuery.of(context).padding;
    final wide = size.width > 600;
    return Scaffold(
      backgroundColor: AppTheme.primaryDark,
      body: Stack(
        children: [
          // Hero: Armenian ornament gradient fading into the dark page.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: size.height * 0.42,
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Colors.white, Colors.transparent],
                stops: [0, 0.55, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: Image.asset('assets/images/paywall_bg.jpg', fit: BoxFit.cover),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 520 : double.infinity),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Row(
                        children: [
                          _roundButton(Icons.close_rounded, () => Navigator.of(context).pop(false)),
                          const Spacer(),
                          TextButton(
                            onPressed: () => subs.restore(widget.source),
                            child: const Text('Վերականգնել', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 92,
                                height: 92,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 10))],
                                ),
                                child: ClipRRect(borderRadius: BorderRadius.circular(24), child: Image.asset('assets/icon/icon.png', fit: BoxFit.cover)),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text('Bolola', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                                  child: const Text('PLUS', style: TextStyle(color: AppTheme.accent, fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Ամբողջական Bolola-ն՝ առանց սահմանների',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
                            ),
                            SizedBox(height: size.height * 0.05),
                            for (final f in _featureList(moment)) _featureRow(f[1] as IconData, f[2] as String, f[3] as String, f[0] == widget.feature),
                          ],
                        ),
                      ),
                    ),
                    // Plan + CTA, pinned to the bottom like modern paywalls.
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, pad.bottom > 0 ? 4 : 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            decoration: BoxDecoration(
                              color: AppTheme.accent.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppTheme.accent, width: 2),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.check_circle_rounded, color: AppTheme.accent, size: 24),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Ամսական', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                                      SizedBox(height: 2),
                                      Text('Չեղարկիր ցանկացած պահի', style: TextStyle(color: AppTheme.textSecondary2, fontSize: 12.5)),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(price ?? '—', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                                    const Text('/ ամիս', style: TextStyle(color: AppTheme.textSecondary2, fontSize: 12)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          ValueListenableBuilder<bool>(
                            valueListenable: subs.isBusy,
                            builder: (context, busy, _) => _ctaButton(
                              enabled: price != null && !busy,
                              busy: busy,
                              label: price != null ? 'Շարունակել' : 'Հասանելի չէ հիմա',
                              onTap: () => subs.buy(widget.source),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Ինքնաշխատ երկարաձգվում է ամեն ամիս։ Չեղարկիր $store-ի կարգավորումներում։',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 11, height: 1.3),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _link('Պայմաններ', () => launchUrl(Uri.parse(kTermsUrl), mode: LaunchMode.externalApplication)),
                              const Text('·', style: TextStyle(color: AppTheme.textSecondary2)),
                              _link('Գաղտնիություն', () => launchUrl(Uri.parse(kPrivacyUrl), mode: LaunchMode.externalApplication)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundButton(IconData icon, VoidCallback onTap) => Material(
        color: Colors.black.withValues(alpha: 0.25),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, color: Colors.white, size: 22)),
        ),
      );

  Widget _featureRow(IconData icon, String title, String text, bool highlight) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: highlight ? AppTheme.accentGradient : null,
                color: highlight ? null : AppTheme.cardDark,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(text, style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 13, height: 1.25)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _ctaButton({required bool enabled, required bool busy, required String label, required VoidCallback onTap}) {
    return Opacity(
      opacity: enabled || busy ? 1 : 0.5,
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          gradient: AppTheme.accentGradient,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [BoxShadow(color: AppTheme.accent.withValues(alpha: 0.45), blurRadius: 22, offset: const Offset(0, 8))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // moving shine
              AnimatedBuilder(
                animation: _shine,
                builder: (_, __) => FractionallySizedBox(
                  alignment: Alignment(-2.2 + _shine.value * 4.4, 0),
                  widthFactor: 0.28,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)]),
                    ),
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: enabled ? onTap : null,
                  child: Center(
                    child: busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : Text(label, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _link(String text, VoidCallback onTap) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 30)),
        child: Text(text, style: const TextStyle(color: AppTheme.textSecondary2, fontSize: 12, decoration: TextDecoration.underline)),
      );
}
