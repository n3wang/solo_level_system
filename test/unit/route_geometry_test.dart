import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/utils/route_geometry.dart';

void main() {
  const metersPerDegree = 111194.9;

  group('simplify', () {
    test('keeps endpoints and drops collinear points', () {
      final line = [
        for (var i = 0; i <= 50; i++) GeoPoint(-34.6 + i * 1e-4, -58.43),
      ];
      final out = RouteGeometry.simplify(line, toleranceM: 3);
      expect(out.first, line.first);
      expect(out.last, line.last);
      expect(out.length, 2);
    });

    test('keeps a real corner', () {
      final line = [
        const GeoPoint(0, 0),
        const GeoPoint(0, 0.0005),
        const GeoPoint(0, 0.001),
        const GeoPoint(0.0005, 0.001),
        const GeoPoint(0.001, 0.001),
      ];
      final out = RouteGeometry.simplify(line, toleranceM: 3);
      expect(out, contains(const GeoPoint(0, 0.001)));
      expect(out.length, 3);
    });
  });

  group('encoded polyline', () {
    test('matches the documented Google example', () {
      final line = [
        const GeoPoint(38.5, -120.2),
        const GeoPoint(40.7, -120.95),
        const GeoPoint(43.252, -126.453),
      ];
      expect(RouteGeometry.encode(line), '_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    });

    test('round-trips to 1e-5 precision, segments too', () {
      final a = [
        const GeoPoint(-34.60712, -58.43561),
        const GeoPoint(-34.6, -58.4),
      ];
      final b = [const GeoPoint(1.23456, 2.34567), const GeoPoint(1.3, 2.4)];
      final decoded = RouteGeometry.decodeSegments(
        RouteGeometry.encodeSegments([a, b]),
      );
      expect(decoded.length, 2);
      for (var s = 0; s < 2; s++) {
        final original = [a, b][s];
        for (var i = 0; i < original.length; i++) {
          expect(decoded[s][i].lat, closeTo(original[i].lat, 1e-5));
          expect(decoded[s][i].lng, closeTo(original[i].lng, 1e-5));
        }
      }
      expect(RouteGeometry.decodeSegments(''), isEmpty);
      expect(RouteGeometry.decodeSegments(null), isEmpty);
    });
  });

  group('polygon', () {
    final square = [
      const GeoPoint(0, 0),
      const GeoPoint(0, 0.01),
      const GeoPoint(0.01, 0.01),
      const GeoPoint(0.01, 0),
    ];

    test('point in polygon', () {
      expect(
        RouteGeometry.pointInPolygon(const GeoPoint(0.005, 0.005), square),
        isTrue,
      );
      expect(
        RouteGeometry.pointInPolygon(const GeoPoint(0.02, 0.005), square),
        isFalse,
      );
    });

    test('area is close to the real size', () {
      final side = 0.01 * metersPerDegree;
      expect(
        RouteGeometry.areaM2(square),
        closeTo(side * side, side * side * 0.01),
      );
    });

    test('cells are stable and their ring contains the point', () {
      const p = GeoPoint(-34.6071, -58.4356);
      final key = RouteGeometry.cellKey(p);
      expect(RouteGeometry.cellKey(p), key);
      final ring = RouteGeometry.cellRing(key);
      final bounds = GeoBounds.of(ring)!;
      expect(bounds.contains(p), isTrue);
    });
  });

  test('densify spaces points about every step', () {
    final line = [const GeoPoint(0, 0), GeoPoint(100 / metersPerDegree, 0)];
    final dense = RouteGeometry.densify(line, stepM: 10);
    expect(dense.length, inInclusiveRange(10, 11));
    expect(RouteGeometry.lengthMeters(dense), closeTo(100, 0.5));
  });
}
