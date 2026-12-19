import 'dart:math' as math;

/// One accepted GPS sample. [startsSegment] breaks the line so a GPS hole
/// is not drawn as a straight run.
class TrackPoint {
  final DateTime at;
  final double lat;
  final double lng;
  final double? accuracyMeters;
  final double? altitude;
  final bool startsSegment;

  const TrackPoint({
    required this.at,
    required this.lat,
    required this.lng,
    this.accuracyMeters,
    this.altitude,
    this.startsSegment = false,
  });

  TrackPoint copyWith({bool? startsSegment}) {
    return TrackPoint(
      at: at,
      lat: lat,
      lng: lng,
      accuracyMeters: accuracyMeters,
      altitude: altitude,
      startsSegment: startsSegment ?? this.startsSegment,
    );
  }

  Map<String, dynamic> toMap() => {
    'at': at.toIso8601String(),
    'lat': lat,
    'lng': lng,
    'accuracyMeters': accuracyMeters,
    'altitude': altitude,
    'startsSegment': startsSegment,
  };

  factory TrackPoint.fromMap(Map raw) {
    return TrackPoint(
      at: DateTime.parse(raw['at'] as String),
      lat: (raw['lat'] as num).toDouble(),
      lng: (raw['lng'] as num).toDouble(),
      accuracyMeters: (raw['accuracyMeters'] as num?)?.toDouble(),
      altitude: (raw['altitude'] as num?)?.toDouble(),
      startsSegment: raw['startsSegment'] == true,
    );
  }
}

enum _TrackKind { reject, accept }

class _TrackDecision {
  final _TrackKind kind;
  final double meters;
  final bool startsSegment;

  const _TrackDecision.reject()
    : kind = _TrackKind.reject,
      meters = 0,
      startsSegment = false;

  const _TrackDecision.accept({
    required this.meters,
    required this.startsSegment,
  }) : kind = _TrackKind.accept;
}

/// Open running session. Duration comes from timestamps, so it survives
/// the process dying. Distance and steps are filled in when a sensor works.
class RunSession {
  static const maxAccuracyMeters = 30.0;
  static const maxSpeedMps = 8.0;
  static const minSegmentMeters = 3.0;
  static const gap = Duration(seconds: 30);
  static const strideMeters = 0.78;

  final String id;
  final DateTime startedAt;
  final int? startedElapsedRealtimeMs;

  DateTime lastAliveAt;
  DateTime? endedAt;
  int pausedMs;
  DateTime? pauseStartedAt;
  String status;

  int? stepBaseline;
  int stepsCarried;
  int? steps;
  int? stepReadingAtPause;

  double gpsDistanceMeters;
  final List<TrackPoint> points;
  String? workoutSessionId;

  /// Route card this run was started from, to draw as a ghost and count.
  String? targetRouteCardId;

  RunSession({
    required this.id,
    required this.startedAt,
    required this.lastAliveAt,
    this.startedElapsedRealtimeMs,
    this.endedAt,
    this.pausedMs = 0,
    this.pauseStartedAt,
    this.status = 'active',
    this.stepBaseline,
    this.stepsCarried = 0,
    this.steps,
    this.stepReadingAtPause,
    this.gpsDistanceMeters = 0,
    List<TrackPoint>? points,
    this.workoutSessionId,
    this.targetRouteCardId,
  }) : points = points ?? <TrackPoint>[];

  bool get isOpen => status == 'active' || status == 'paused';

  Duration elapsedAt(DateTime now) {
    final end = endedAt ?? now;
    var paused = pausedMs;
    final pauseStart = pauseStartedAt;
    if (pauseStart != null) {
      final extra = end.difference(pauseStart).inMilliseconds;
      if (extra > 0) paused += extra;
    }
    final raw = end.difference(startedAt).inMilliseconds - paused;
    if (raw <= 0) return Duration.zero;
    return Duration(milliseconds: raw);
  }

  /// True when the monotonic clock went backwards, which means a reboot.
  static bool deviceRebooted({
    required int? startedElapsedRealtimeMs,
    required int? nowElapsedRealtimeMs,
  }) {
    if (startedElapsedRealtimeMs == null || nowElapsedRealtimeMs == null) {
      return false;
    }
    return nowElapsedRealtimeMs + 1000 < startedElapsedRealtimeMs;
  }

  double get displayDistanceMeters {
    if (gpsDistanceMeters > 0) return gpsDistanceMeters;
    final stepCount = steps;
    if (stepCount != null && stepCount > 0) {
      return stepCount * strideMeters;
    }
    return 0;
  }

  /// `gps` when any GPS distance was accepted, otherwise `steps`, otherwise `none`.
  String get distanceSource {
    if (gpsDistanceMeters > 0) return 'gps';
    final stepCount = steps;
    if (stepCount != null && stepCount > 0) return 'steps';
    return 'none';
  }

  String? get distanceLabel {
    final meters = displayDistanceMeters;
    if (meters <= 0) return null;
    final text = formatMeters(meters);
    if (distanceSource == 'steps') return '$text from steps';
    return text;
  }

  /// Below this speed between two fixes the runner counts as stopped.
  static const movingSpeedMps = 0.5;

  /// Time spent moving: gaps between consecutive points of one segment
  /// whose speed is at least [movingSpeedMps]. Falls back to elapsed time
  /// when there is no GPS track.
  Duration movingTimeAt(DateTime now) {
    final segments = segmentsOf(points);
    if (segments.isEmpty) return elapsedAt(endedAt ?? now);
    var ms = 0;
    for (final segment in segments) {
      for (var i = 1; i < segment.length; i++) {
        final a = segment[i - 1];
        final b = segment[i];
        final dt = b.at.difference(a.at).inMilliseconds;
        if (dt <= 0) continue;
        final meters = haversineMeters(a.lat, a.lng, b.lat, b.lng);
        if (meters / (dt / 1000.0) >= movingSpeedMps) ms += dt;
      }
    }
    final elapsed = elapsedAt(endedAt ?? now);
    if (ms > elapsed.inMilliseconds) return elapsed;
    return Duration(milliseconds: ms);
  }

  /// Seconds per km over moving time, or null under 100 m.
  double? avgPaceSecPerKmAt(DateTime now) {
    final meters = displayDistanceMeters;
    if (meters < 100) return null;
    final seconds = movingTimeAt(now).inMilliseconds / 1000.0;
    if (seconds <= 0) return null;
    return seconds / (meters / 1000.0);
  }

  String? avgPaceLabelAt(DateTime now) {
    final pace = avgPaceSecPerKmAt(now);
    if (pace == null) return null;
    return formatPace(pace);
  }

  static String formatPace(double secPerKm) {
    final total = secPerKm.round();
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds /km';
  }

  static String formatMeters(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(2)} km';
  }

  static String formatClock(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  void beginPause(DateTime now, {int? latestStepReading}) {
    if (status != 'active' || pauseStartedAt != null) return;
    pauseStartedAt = now;
    status = 'paused';
    stepReadingAtPause = latestStepReading;
    lastAliveAt = now;
  }

  void endPause(DateTime now, {int? latestStepReading}) {
    final pauseStart = pauseStartedAt;
    if (pauseStart == null) return;
    final extra = now.difference(pauseStart).inMilliseconds;
    if (extra > 0) pausedMs += extra;
    pauseStartedAt = null;
    status = 'active';
    final atPause = stepReadingAtPause;
    final baseline = stepBaseline;
    if (baseline != null &&
        atPause != null &&
        latestStepReading != null &&
        latestStepReading >= atPause) {
      stepBaseline = baseline + (latestStepReading - atPause);
    }
    stepReadingAtPause = null;
    if (latestStepReading != null) {
      applyStepCounter(latestStepReading);
    }
    lastAliveAt = now;
  }

  /// Android step counter is cumulative since boot.
  void applyStepCounter(int cumulative) {
    final baseline = stepBaseline;
    if (baseline == null) {
      stepBaseline = cumulative;
      steps ??= 0;
      return;
    }
    if (cumulative < baseline) {
      stepsCarried = steps ?? stepsCarried;
      stepBaseline = cumulative;
      steps = stepsCarried;
      return;
    }
    steps = stepsCarried + (cumulative - baseline);
  }

  void addTrackPoint(TrackPoint next) {
    final prev = points.isEmpty ? null : points.last;
    final decision = _consider(prev, next);
    if (decision.kind == _TrackKind.reject) return;
    points.add(next.copyWith(startsSegment: decision.startsSegment));
    gpsDistanceMeters += decision.meters;
  }

  void seal({required DateTime endedAt, required String status}) {
    var end = endedAt;
    if (end.isBefore(startedAt)) end = startedAt;
    final pauseStart = pauseStartedAt;
    if (pauseStart != null) {
      final extra = end.difference(pauseStart).inMilliseconds;
      if (extra > 0) pausedMs += extra;
      pauseStartedAt = null;
    }
    this.endedAt = end;
    this.status = status;
    if (!lastAliveAt.isAfter(end)) {
      lastAliveAt = end;
    }
  }

  static _TrackDecision _consider(TrackPoint? prev, TrackPoint next) {
    final accuracy = next.accuracyMeters;
    if (accuracy != null && accuracy > maxAccuracyMeters) {
      return const _TrackDecision.reject();
    }
    if (prev == null) {
      return const _TrackDecision.accept(meters: 0, startsSegment: true);
    }
    final dtMs = next.at.difference(prev.at).inMilliseconds;
    if (dtMs <= 0) return const _TrackDecision.reject();
    if (dtMs > gap.inMilliseconds) {
      return const _TrackDecision.accept(meters: 0, startsSegment: true);
    }
    final meters = haversineMeters(prev.lat, prev.lng, next.lat, next.lng);
    final dtSeconds = dtMs / 1000.0;
    if (meters / dtSeconds > maxSpeedMps) {
      return const _TrackDecision.reject();
    }
    if (meters < minSegmentMeters) {
      return const _TrackDecision.reject();
    }
    return _TrackDecision.accept(meters: meters, startsSegment: false);
  }

  static double haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadius = 6371000.0;
    final phi1 = lat1 * math.pi / 180;
    final phi2 = lat2 * math.pi / 180;
    final dPhi = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a =
        math.sin(dPhi / 2) * math.sin(dPhi / 2) +
        math.cos(phi1) *
            math.cos(phi2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadius * math.asin(math.sqrt(a));
  }

  /// Polylines split wherever a point starts a new segment.
  static List<List<TrackPoint>> segmentsOf(List<TrackPoint> points) {
    final segments = <List<TrackPoint>>[];
    List<TrackPoint>? current;
    for (final point in points) {
      if (point.startsSegment || current == null) {
        current = <TrackPoint>[point];
        segments.add(current);
      } else {
        current.add(point);
      }
    }
    return segments.where((segment) => segment.length >= 2).toList();
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'startedAt': startedAt.toIso8601String(),
    'startedElapsedRealtimeMs': startedElapsedRealtimeMs,
    'lastAliveAt': lastAliveAt.toIso8601String(),
    'endedAt': endedAt?.toIso8601String(),
    'pausedMs': pausedMs,
    'pauseStartedAt': pauseStartedAt?.toIso8601String(),
    'status': status,
    'stepBaseline': stepBaseline,
    'stepsCarried': stepsCarried,
    'steps': steps,
    'stepReadingAtPause': stepReadingAtPause,
    'gpsDistanceMeters': gpsDistanceMeters,
    'points': points.map((point) => point.toMap()).toList(),
    'workoutSessionId': workoutSessionId,
    'targetRouteCardId': targetRouteCardId,
  };

  factory RunSession.fromMap(Map raw) {
    final pointsRaw = raw['points'];
    final points = <TrackPoint>[];
    if (pointsRaw is List) {
      for (final item in pointsRaw) {
        if (item is Map) points.add(TrackPoint.fromMap(item));
      }
    }
    return RunSession(
      id: raw['id'] as String,
      startedAt: DateTime.parse(raw['startedAt'] as String),
      startedElapsedRealtimeMs: (raw['startedElapsedRealtimeMs'] as num?)
          ?.toInt(),
      lastAliveAt: DateTime.parse(raw['lastAliveAt'] as String),
      endedAt: raw['endedAt'] == null
          ? null
          : DateTime.parse(raw['endedAt'] as String),
      pausedMs: (raw['pausedMs'] as num?)?.toInt() ?? 0,
      pauseStartedAt: raw['pauseStartedAt'] == null
          ? null
          : DateTime.parse(raw['pauseStartedAt'] as String),
      status: raw['status'] as String? ?? 'active',
      stepBaseline: (raw['stepBaseline'] as num?)?.toInt(),
      stepsCarried: (raw['stepsCarried'] as num?)?.toInt() ?? 0,
      steps: (raw['steps'] as num?)?.toInt(),
      stepReadingAtPause: (raw['stepReadingAtPause'] as num?)?.toInt(),
      gpsDistanceMeters: (raw['gpsDistanceMeters'] as num?)?.toDouble() ?? 0,
      points: points,
      workoutSessionId: raw['workoutSessionId'] as String?,
      targetRouteCardId: raw['targetRouteCardId'] as String?,
    );
  }
}
