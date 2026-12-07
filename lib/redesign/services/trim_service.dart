import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const MethodChannel _trimChannel = MethodChannel('bolola/trim');

/// Re-encodes [inputPath] between [startMs] and [endMs] into a new .mp4 in the temp dir.
/// Returns the output path; throws [PlatformException] on failure.
Future<String> trimVideo(String inputPath, int startMs, int endMs) async {
  final dir = await getTemporaryDirectory();
  final output = '${dir.path}/trim_${DateTime.now().millisecondsSinceEpoch}.mp4';
  final result = await _trimChannel.invokeMethod<String>('trim', <String, dynamic>{
    'input': inputPath,
    'output': output,
    'startMs': startMs,
    'endMs': endMs,
  });
  if (result == null || result.isEmpty) {
    throw PlatformException(code: 'trim_failed', message: 'No output path');
  }
  return result;
}
