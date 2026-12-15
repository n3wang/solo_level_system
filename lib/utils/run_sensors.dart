import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/run_platform.dart';

/// GPS and the Android step counter while a run screen is open.
/// Failures are swallowed so the timer still runs.
class RunSensors {
  StreamSubscription<Position>? _gps;
  StreamSubscription<StepCount>? _steps;
  int? latestSteps;

  Future<void> start({
    required void Function(TrackPoint point) onPoint,
    required void Function(int cumulative) onSteps,
  }) async {
    if (!RunPlatform.isMobile) return;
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
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await Permission.activityRecognition.request();
      if (!status.isGranted) return;
      _steps = Pedometer.stepCountStream.listen((event) {
        latestSteps = event.steps;
        onSteps(event.steps);
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _startGps(void Function(TrackPoint point) onPoint) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      _gps =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 8,
            ),
          ).listen((position) {
            onPoint(
              TrackPoint(
                at: position.timestamp,
                lat: position.latitude,
                lng: position.longitude,
                accuracyMeters: position.accuracy,
              ),
            );
          }, onError: (_) {});
    } catch (_) {}
  }
}
