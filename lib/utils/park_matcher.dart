import 'package:solo_level_system/utils/route_geometry.dart';

/// A park outline from OpenStreetMap, cached on the phone.
class ParkRecord {
  final String osmId;
  final String name;

  /// Outer rings. A park relation can have several.
  final List<List<GeoPoint>> rings;
  final GeoBounds bounds;
  final double areaM2;

  const ParkRecord({
    required this.osmId,
    required this.name,
    required this.rings,
    required this.bounds,
    required this.areaM2,
  });

  bool contains(GeoPoint p) {
    if (!bounds.contains(p)) return false;
    for (final ring in rings) {
      if (RouteGeometry.pointInPolygon(p, ring)) return true;
    }
    return false;
  }

  Map<String, dynamic> toMap() => {
    'osmId': osmId,
    'name': name,
    'rings': rings.map(RouteGeometry.encode).toList(),
    'bounds': bounds.toList(),
    'areaM2': areaM2,
  };

  static ParkRecord fromMap(Map raw) {
    final rings = (raw['rings'] as List)
        .map((e) => RouteGeometry.decode(e as String))
        .where((ring) => ring.length >= 3)
        .toList();
    return ParkRecord(
      osmId: raw['osmId'] as String,
      name: raw['name'] as String,
      rings: rings,
      bounds: GeoBounds.fromList(raw['bounds'] as List),
      areaM2: (raw['areaM2'] as num).toDouble(),
    );
  }

  /// Builds a park from simplified outer rings, or null if unusable.
  static ParkRecord? build({
    required String osmId,
    required String name,
    required List<List<GeoPoint>> rings,
  }) {
    final usable = rings
        .map((ring) => RouteGeometry.simplify(ring, toleranceM: 2))
        .where((ring) => ring.length >= 3)
        .toList();
    if (usable.isEmpty) return null;
    final bounds = GeoBounds.of(usable.expand((r) => r));
    if (bounds == null) return null;
    final area = usable.fold<double>(
      0,
      (sum, ring) => sum + RouteGeometry.areaM2(ring),
    );
    return ParkRecord(
      osmId: osmId,
      name: name,
      rings: usable,
      bounds: bounds,
      areaM2: area,
    );
  }
}

/// One park a run went through.
class ParkVisit {
  final ParkRecord park;
  final double insideMeters;
  final Set<String> cells;

  const ParkVisit({
    required this.park,
    required this.insideMeters,
    required this.cells,
  });

  bool get captured => insideMeters >= ParkMatcher.captureMeters;
}

/// "Just enter it" capture: a park counts once the route spends
/// [captureMeters] inside it. Pure Dart, no network.
class ParkMatcher {
  ParkMatcher._();

  static const captureMeters = 200.0;
  static const cellMeters = 25.0;
  static const _stepMeters = 10.0;

  /// Parks the route entered, sorted by meters inside (most first).
  /// Only parks with at least one sample inside are returned.
  static List<ParkVisit> match(
    List<List<GeoPoint>> segments,
    Iterable<ParkRecord> parks,
  ) {
    final routeBounds = GeoBounds.of(segments.expand((s) => s));
    if (routeBounds == null) return const [];
    final candidates = parks
        .where((park) => park.bounds.intersects(routeBounds))
        .toList();
    if (candidates.isEmpty) return const [];

    final dense = segments
        .map((s) => RouteGeometry.densify(s, stepM: _stepMeters))
        .toList();
    final visits = <ParkVisit>[];
    for (final park in candidates) {
      var inside = 0.0;
      final cells = <String>{};
      for (final line in dense) {
        bool? prevIn;
        for (var i = 0; i < line.length; i++) {
          final p = line[i];
          final isIn = park.contains(p);
          if (isIn) {
            cells.add(RouteGeometry.cellKey(p, cellMeters: cellMeters));
            if (prevIn == true) {
              inside += RouteGeometry.distanceMeters(line[i - 1], p);
            }
          }
          prevIn = isIn;
        }
      }
      if (cells.isNotEmpty) {
        visits.add(ParkVisit(park: park, insideMeters: inside, cells: cells));
      }
    }
    visits.sort((a, b) => b.insideMeters.compareTo(a.insideMeters));
    return visits;
  }
}
