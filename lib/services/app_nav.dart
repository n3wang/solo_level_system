import 'package:flutter/foundation.dart';

/// Cross-screen jumps for the main shell (Settings tabs live under index 3).
class AppNav {
  AppNav._();

  static const int timerTab = 0;
  static const int statsTab = 1;
  static const int workoutTab = 2;
  static const int settingsTab = 3;

  /// Settings → Account (Appearance…Audio Quality, then Account).
  static const int settingsAccountTab = 6;

  /// Main bottom/rail tab. Listeners clear after handling.
  static final ValueNotifier<int?> requestedMainTab = ValueNotifier<int?>(null);

  /// Settings inner tab. Listeners clear after handling.
  static final ValueNotifier<int?> requestedSettingsTab =
      ValueNotifier<int?>(null);

  static void openSettingsAccount() {
    requestedSettingsTab.value = null;
    requestedSettingsTab.value = settingsAccountTab;
    requestedMainTab.value = null;
    requestedMainTab.value = settingsTab;
  }
}
