import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/run_platform.dart';

/// GPS and the Android step counter while a run is open, screen on or off.
/// Failures are swallowed so the timer still runs.
class RunSensors {
  StreamSubscription<Position>? _gps;
  StreamSubscription<StepCount>? _steps;
  int? latestSteps;

  bool get isRunning => _gps != null || _steps != null;

  Future<void> start({
    required void Function(TrackPoint point) onPoint,
    required void Function(int cumulative) onSteps,
  }) async {
    if (!RunPlatform.hasGps || isRunning) return;
    await _startSteps(onSteps);
    await _startGps(onPoint);
  }

  Future<void> stop() async {
    await _gps?.cancel();
    await _steps?.cancel();
    _gps = null;
    _steps = null;
  }

  Future<void> _startSteps(void Function(int cumulative) onSteps) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await Permission.activityRecognition.request();
      if (!status.isGranted) return;
      _steps = Pedometer.stepCountStream.listen((event) {
        latestSteps = event.steps;
        onSteps(event.steps);
      }, onError: (_) {});
    } catch (_) {}
  }

  /// Platform settings that keep GPS running with the screen off: an
  /// Android foreground service with a notification, iOS background updates.
  static LocationSettings _settings() {
    // Browsers only track while the tab is open; plain settings.
    if (kIsWeb) {
      return const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Run in progress',
          notificationText: 'Recording your route',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        activityType: ActivityType.fitness,
        distanceFilter: 5,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
        pauseLocationUpdatesAutomatically: false,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    );
  }

  Future<void> _startGps(void Function(TrackPoint point) onPoint) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        // Android 13+: the foreground-service notification needs this.
        await Permission.notification.request();
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      _gps = Geolocator.getPositionStream(locationSettings: _settings()).listen(
        (position) {
          onPoint(
            TrackPoint(
              at: position.timestamp,
              lat: position.latitude,
              lng: position.longitude,
              accuracyMeters: position.accuracy,
              altitude: position.altitude,
            ),
          );
        },
        onError: (_) {},
      );
    } catch (_) {}
  }
}
