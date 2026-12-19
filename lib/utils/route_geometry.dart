import 'dart:math' as math;

/// Plain lat/lng pair, independent of any map package.
class GeoPoint {
  final double lat;
  final double lng;

  const GeoPoint(this.lat, this.lng);

  List<double> toList() => [lat, lng];

  static GeoPoint fromList(List raw) =>
      GeoPoint((raw[0] as num).toDouble(), (raw[1] as num).toDouble());

  @override
  bool operator ==(Object other) =>
      other is GeoPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

class GeoBounds {
  final double south;
  final double west;
  final double north;
  final double east;

  const GeoBounds(this.south, this.west, this.north, this.east);

  static GeoBounds? of(Iterable<GeoPoint> points) {
    GeoBounds? out;
    for (final p in points) {
      out = out == null
          ? GeoBounds(p.lat, p.lng, p.lat, p.lng)
          : GeoBounds(
              math.min(out.south, p.lat),
              math.min(out.west, p.lng),
              math.max(out.north, p.lat),
              math.max(out.east, p.lng),
            );
    }
    return out;
  }

  bool intersects(GeoBounds other) =>
      south <= other.north &&
      north >= other.south &&
      west <= other.east &&
      east >= other.west;

  bool contains(GeoPoint p) =>
      p.lat >= south && p.lat <= north && p.lng >= west && p.lng <= east;

  List<double> toList() => [south, west, north, east];

  static GeoBounds fromList(List raw) => GeoBounds(
    (raw[0] as num).toDouble(),
    (raw[1] as num).toDouble(),
    (raw[2] as num).toDouble(),
    (raw[3] as num).toDouble(),
  );
}

/// Route math kept free of Flutter so it is unit-testable and costs no API.
class RouteGeometry {
  RouteGeometry._();

  static const _earthRadius = 6371000.0;

  static double distanceMeters(GeoPoint a, GeoPoint b) {
    final phi1 = a.lat * math.pi / 180;
    final phi2 = b.lat * math.pi / 180;
    final dPhi = (b.lat - a.lat) * math.pi / 180;
    final dLng = (b.lng - a.lng) * math.pi / 180;
    final h =
        math.sin(dPhi / 2) * math.sin(dPhi / 2) +
        math.cos(phi1) *
            math.cos(phi2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * _earthRadius * math.asin(math.min(1.0, math.sqrt(h)));
  }

  static double lengthMeters(List<GeoPoint> line) {
    var total = 0.0;
    for (var i = 1; i < line.length; i++) {
      total += distanceMeters(line[i - 1], line[i]);
    }
    return total;
  }

  /// Douglas–Peucker in a local metric projection. Endpoints are kept.
  static List<GeoPoint> simplify(List<GeoPoint> line, {double toleranceM = 3}) {
    if (line.length < 3) return List.of(line);
    final lat0 = line.first.lat * math.pi / 180;
    final cosLat = math.cos(lat0);
    double x(GeoPoint p) => p.lng * math.pi / 180 * _earthRadius * cosLat;
    double y(GeoPoint p) => p.lat * math.pi / 180 * _earthRadius;

    final keep = List<bool>.filled(line.length, false);
    keep[0] = true;
    keep[line.length - 1] = true;
    final stack = <List<int>>[
      [0, line.length - 1],
    ];
    while (stack.isNotEmpty) {
      final range = stack.removeLast();
      final start = range[0];
      final end = range[1];
      if (end - start < 2) continue;
      final ax = x(line[start]), ay = y(line[start]);
      final bx = x(line[end]), by = y(line[end]);
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var maxDist = -1.0;
      var index = -1;
      for (var i = start + 1; i < end; i++) {
        final px = x(line[i]), py = y(line[i]);
        double dist;
        if (len2 == 0) {
          dist = math.sqrt((px - ax) * (px - ax) + (py - ay) * (py - ay));
        } else {
          var t = ((px - ax) * dx + (py - ay) * dy) / len2;
          t = t.clamp(0.0, 1.0);
          final cx = ax + t * dx, cy = ay + t * dy;
          dist = math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
        }
        if (dist > maxDist) {
          maxDist = dist;
          index = i;
        }
      }
      if (maxDist > toleranceM && index > 0) {
        keep[index] = true;
        stack
          ..add([start, index])
          ..add([index, end]);
      }
    }
    return [
      for (var i = 0; i < line.length; i++)
        if (keep[i]) line[i],
    ];
  }

  /// Google encoded polyline (precision 5).
  static String encode(List<GeoPoint> line) {
    final out = StringBuffer();
    var prevLat = 0, prevLng = 0;
    void writeValue(int value) {
      var v = value < 0 ? ~(value << 1) : value << 1;
      while (v >= 0x20) {
        out.writeCharCode((0x20 | (v & 0x1f)) + 63);
        v >>= 5;
      }
      out.writeCharCode(v + 63);
    }

    for (final p in line) {
      final lat = (p.lat * 1e5).round();
      final lng = (p.lng * 1e5).round();
      writeValue(lat - prevLat);
      writeValue(lng - prevLng);
      prevLat = lat;
      prevLng = lng;
    }
    return out.toString();
  }

  static List<GeoPoint> decode(String encoded) {
    final out = <GeoPoint>[];
    var index = 0, lat = 0, lng = 0;
    int readValue() {
      var result = 0, shift = 0, b = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
    }

    while (index < encoded.length) {
      lat += readValue();
      if (index >= encoded.length) break;
      lng += readValue();
      out.add(GeoPoint(lat / 1e5, lng / 1e5));
    }
    return out;
  }

  /// Several segments in one string, separated by a space (not a polyline char).
  static String encodeSegments(List<List<GeoPoint>> segments) =>
      segments.map(encode).join(' ');

  static List<List<GeoPoint>> decodeSegments(String? encoded) {
    if (encoded == null || encoded.isEmpty) return const [];
    return encoded
        .split(' ')
        .where((part) => part.isNotEmpty)
        .map(decode)
        .where((line) => line.isNotEmpty)
        .toList();
  }

  /// Ray casting. [ring] may or may not repeat its first point.
  static bool pointInPolygon(GeoPoint p, List<GeoPoint> ring) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i], b = ring[j];
      if ((a.lat > p.lat) != (b.lat > p.lat) &&
          p.lng < (b.lng - a.lng) * (p.lat - a.lat) / (b.lat - a.lat) + a.lng) {
        inside = !inside;
      }
    }
    return inside;
  }

  static GeoPoint centroid(List<GeoPoint> ring) {
    var lat = 0.0, lng = 0.0;
    for (final p in ring) {
      lat += p.lat;
      lng += p.lng;
    }
    return GeoPoint(lat / ring.length, lng / ring.length);
  }

  /// Approximate area in m² (shoelace in a local projection).
  static double areaM2(List<GeoPoint> ring) {
    if (ring.length < 3) return 0;
    final cosLat = math.cos(ring.first.lat * math.pi / 180);
    double x(GeoPoint p) => p.lng * math.pi / 180 * _earthRadius * cosLat;
    double y(GeoPoint p) => p.lat * math.pi / 180 * _earthRadius;
    var sum = 0.0;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      sum += x(ring[j]) * y(ring[i]) - x(ring[i]) * y(ring[j]);
    }
    return sum.abs() / 2;
  }

  /// Key of the ~[cellMeters] grid cell holding [p]. Stable across runs:
  /// the column width comes from the row's latitude, not the point's, so
  /// every point in a row uses the same grid.
  static String cellKey(GeoPoint p, {double cellMeters = 25}) {
    final latStep = cellMeters / 111320.0;
    final row = (p.lat / latStep).floor();
    final col = (p.lng / _lngStep(row, latStep, cellMeters)).floor();
    return '$row:$col';
  }

  static double _lngStep(int row, double latStep, double cellMeters) {
    final rowLat = row * latStep;
    return cellMeters / (111320.0 * math.cos(rowLat * math.pi / 180)).abs();
  }

  /// Corners of the cell [key], for drawing.
  static List<GeoPoint> cellRing(String key, {double cellMeters = 25}) {
    final parts = key.split(':');
    final row = int.parse(parts[0]);
    final col = int.parse(parts[1]);
    final latStep = cellMeters / 111320.0;
    final south = row * latStep;
    final north = south + latStep;
    final lngStep = _lngStep(row, latStep, cellMeters);
    final west = col * lngStep;
    final east = west + lngStep;
    return [
      GeoPoint(south, west),
      GeoPoint(south, east),
      GeoPoint(north, east),
      GeoPoint(north, west),
    ];
  }

  /// Points every [stepM] meters along [line], endpoints included.
  static List<GeoPoint> densify(List<GeoPoint> line, {double stepM = 10}) {
    if (line.length < 2) return List.of(line);
    final out = <GeoPoint>[line.first];
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1], b = line[i];
      final d = distanceMeters(a, b);
      final n = (d / stepM).floor();
      for (var k = 1; k <= n; k++) {
        // Stop short of b so the endpoint is not doubled.
        if (d - k * stepM < 0.5) break;
        final t = k * stepM / d;
        out.add(
          GeoPoint(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t),
        );
      }
      out.add(b);
    }
    return out;
  }
}
