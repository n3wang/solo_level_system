import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:solo_level_system/utils/run_session_store.dart';

/// Writes [RunSession.lastAliveAt] while this process has acknowledged the
/// run. Does not start on a cold launch until the user says they are still
/// running, so "I stopped" can still end at the previous heartbeat.
class RunSessionKeeper with WidgetsBindingObserver {
  RunSessionKeeper._();

  static final RunSessionKeeper instance = RunSessionKeeper._();

  static bool acknowledgedThisProcess = false;

  final RunSessionStore store = RunSessionStore.instance;
  RunSession? session;
  Timer? _timer;
  bool _observing = false;

  void track(RunSession value) {
    session = value;
    acknowledgedThisProcess = true;
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      flush();
    });
  }

  Future<void> flush() async {
    final current = session;
    if (current == null || !current.isOpen) return;
    current.lastAliveAt = DateTime.now();
    final iosSteps = await RunPlatform.stepsSince(current.startedAt);
    if (iosSteps != null) current.steps = iosSteps;
    await store.save(current);
  }

  Future<void> stopTracking() async {
    _timer?.cancel();
    _timer = null;
    session = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        return;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
      case AppLifecycleState.inactive:
        flush();
    }
  }
}
