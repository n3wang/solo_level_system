import 'package:flutter/foundation.dart';

/// Cross-screen jumps for the main shell (Settings tabs live under index 3).
class AppNav {
  AppNav._();

  static const int timerTab = 0;
  static const int statsTab = 1;
  static const int workoutTab = 2;
  static const int settingsTab = 3;

  /// Settings → Account (sign-in + integrations). Tabs are
  /// General, Focus, Workout, Audio, Account.
  static const int settingsIntegrationsTab = 4;

  /// Deprecated alias — prefer [settingsIntegrationsTab].
  static const int settingsAccountTab = settingsIntegrationsTab;

  /// Main bottom/rail tab. Listeners clear after handling.
  static final ValueNotifier<int?> requestedMainTab = ValueNotifier<int?>(null);

  /// Settings inner tab. Listeners clear after handling.
  static final ValueNotifier<int?> requestedSettingsTab = ValueNotifier<int?>(
    null,
  );

  static void openSettingsIntegrations() {
    requestedSettingsTab.value = null;
    requestedSettingsTab.value = settingsIntegrationsTab;
    requestedMainTab.value = null;
    requestedMainTab.value = settingsTab;
  }

  /// Deprecated alias — prefer [openSettingsIntegrations].
  static void openSettingsAccount() => openSettingsIntegrations();
}
