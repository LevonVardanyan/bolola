import 'dart:io';
import 'package:integration_test/integration_test_driver_extended.dart';

// Writes screenshots taken by integration_test/screenshots_test.dart to $SHOTS_DIR.
Future<void> main() => integrationDriver(
      onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
        final dir = Platform.environment['SHOTS_DIR'] ?? 'screenshots';
        File('$dir/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
        return true;
      },
    );
