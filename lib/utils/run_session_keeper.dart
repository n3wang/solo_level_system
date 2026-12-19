import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:solo_level_system/utils/run_sensors.dart';
import 'package:solo_level_system/utils/run_session_store.dart';

/// Writes [RunSession.lastAliveAt] while this process has acknowledged the
/// run. Does not start on a cold launch until the user says they are still
/// running, so "I stopped" can still end at the previous heartbeat.
///
/// Also owns the GPS and step sensors, so leaving the run screen (or locking
/// the phone) does not stop the route from being recorded. Screens listen to
/// [revision] to repaint when a point or step arrives.
class RunSessionKeeper with WidgetsBindingObserver {
  RunSessionKeeper._();

  static final RunSessionKeeper instance = RunSessionKeeper._();

  static bool acknowledgedThisProcess = false;

  final RunSessionStore store = RunSessionStore.instance;
  final RunSensors sensors = RunSensors();

  /// Bumped whenever the tracked session changes from a sensor.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  RunSession? session;

  /// Newest GPS fix, kept even when the track rejects it (poor accuracy,
  /// paused run), so the map can still show where the runner is.
  TrackPoint? lastFix;
  Timer? _timer;
  bool _observing = false;

  int? get latestSteps => sensors.latestSteps;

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

  /// Starts GPS and steps for the tracked session. Safe to call repeatedly.
  Future<void> startSensors() {
    return sensors.start(onPoint: _onPoint, onSteps: _onSteps);
  }

  void _onPoint(TrackPoint point) {
    final current = session;
    if (current == null) return;
    lastFix = point;
    if (current.status == 'active') current.addTrackPoint(point);
    revision.value++;
  }

  void _onSteps(int cumulative) {
    final current = session;
    if (current == null || current.status != 'active') return;
    current.applyStepCounter(cumulative);
    revision.value++;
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
    lastFix = null;
    await sensors.stop();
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
