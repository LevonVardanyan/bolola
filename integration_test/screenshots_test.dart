import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:integration_test/integration_test.dart';
import 'package:politicsstatements/main.dart' as app;
import 'package:politicsstatements/redesign/resources/prefs.dart';
import 'package:politicsstatements/redesign/services/subscription_service.dart';

/// Store screenshots: flutter drive --driver=test_driver/integration_test.dart
///   --target=integration_test/screenshots_test.dart --dart-define=SCREENSHOTS=true
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester t, [int seconds = 3]) async {
    for (var i = 0; i < seconds * 4; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    await settle(t, 2);
    await binding.takeScreenshot(name);
  }

  testWidgets('store screenshots', (t) async {
    // The simulator reinstalls the app each run, so choose production before startup.
    await GetStorage.init();
    saveProductionEnvironment(true);
    app.main();
    await settle(t, 14);

    // 1. Home
    await shot(t, '01_home');

    // 2. A group: Kargin Haghordum
    final group = find.text('Կարգին Հաղորդում');
    if (group.evaluate().isNotEmpty) {
      await t.tap(group.first);
      await settle(t, 8);
      await shot(t, '02_group');
      // 3. Swipe mode (Plus)
      SubscriptionService.instance.isSubscribed.value = true;
      final swipe = find.byIcon(Icons.swipe_vertical_rounded);
      if (swipe.evaluate().isNotEmpty) {
        await t.tap(swipe.first);
        await settle(t, 8);
        await shot(t, '03_swipe');
        t.state<NavigatorState>(find.byType(Navigator).first).pop();
        await settle(t, 2);
      }
      t.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(t, 3);
    }

    // 4. Top
    final top = find.byIcon(Icons.local_fire_department_outlined);
    if (top.evaluate().isNotEmpty) {
      await t.tap(top.first);
      await settle(t, 8);
      await shot(t, '04_top');
    }
    // 5. Home again then search
    final home = find.byIcon(Icons.home_outlined);
    if (home.evaluate().isNotEmpty) {
      await t.tap(home.first);
      await settle(t, 3);
    }
    final search = find.text('Գտնել ֆրազը, հայատառ կամ լատինատառ');
    if (search.evaluate().isNotEmpty) {
      await t.tap(search.first);
      await settle(t, 3);
      await t.enterText(find.byType(TextField).first, 'ախպեր');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t, 15);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(t, 3);
      await shot(t, '05_search');
    }
  });
}
