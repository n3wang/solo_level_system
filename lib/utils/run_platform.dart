import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Phone clocks and the iOS pedometer query. Both return null when the
/// platform cannot answer, and the run continues with time only.
class RunPlatform {
  RunPlatform._();

  static const _channel = MethodChannel('solo_level_system/run_clock');

  static bool get isMobile {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// GPS is recorded on phones and, in the foreground only, in a browser.
  static bool get hasGps => isMobile || kIsWeb;

  static Future<int?> monotonicMillis() async {
    if (!isMobile) return null;
    try {
      final value = await _channel.invokeMethod<num>('elapsedRealtime');
      return value?.round();
    } catch (_) {
      return null;
    }
  }

  /// Steps between [start] and now. iOS can answer this after the app was
  /// killed. Other platforms return null and use the live step stream.
  static Future<int?> stepsSince(DateTime start) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      final value = await _channel.invokeMethod<num>('stepsSince', {
        'startMs': start.millisecondsSinceEpoch,
      });
      return value?.round();
    } catch (_) {
      return null;
    }
  }
}
