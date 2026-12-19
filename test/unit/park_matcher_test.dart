import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_test/hive_test.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/park_matcher.dart';
import 'package:solo_level_system/utils/park_store.dart';
import 'package:solo_level_system/utils/route_card_service.dart';
import 'package:solo_level_system/utils/route_geometry.dart';

void main() {
  const metersPerDegree = 111194.9;
  double m(double meters) => meters / metersPerDegree;

  // A ~500 m square park with its south-west corner at the origin.
  final park = ParkRecord.build(
    osmId: 'way/1',
    name: 'Parque Test',
    rings: [
      [
        const GeoPoint(0, 0),
        GeoPoint(0, m(500)),
        GeoPoint(m(500), m(500)),
        GeoPoint(m(500), 0),
        const GeoPoint(0, 0),
      ],
    ],
  )!;

  group('capture', () {
    test('300 m inside the park captures it', () {
      final route = [
        [GeoPoint(m(100), m(-50)), GeoPoint(m(100), m(250))],
      ];
      final visits = ParkMatcher.match(route, [park]);
      expect(visits.single.captured, isTrue);
      expect(visits.single.insideMeters, closeTo(250, 15));
      expect(visits.single.cells, isNotEmpty);
    });

    test('grazing the edge does not capture it', () {
      final route = [
        [GeoPoint(m(-50), m(100)), GeoPoint(m(50), m(100))],
      ];
      final visits = ParkMatcher.match(route, [park]);
      expect(visits.single.captured, isFalse);
    });

    test('a route elsewhere matches nothing', () {
      final route = [
        [const GeoPoint(10, 10), const GeoPoint(10.01, 10)],
      ];
      expect(ParkMatcher.match(route, [park]), isEmpty);
    });

    test('park records survive storage', () {
      final again = ParkRecord.fromMap(park.toMap());
      expect(again.name, 'Parque Test');
      expect(again.contains(GeoPoint(m(250), m(250))), isTrue);
      expect(again.areaM2, closeTo(250000, 5000));
    });
  });

  test('overpass ways and multi-part relations are parsed', () {
    const body = '''
{"elements":[
 {"type":"way","id":5,"tags":{"name":"Plaza Uno","leisure":"park"},
  "geometry":[{"lat":0,"lon":0},{"lat":0,"lon":0.001},{"lat":0.001,"lon":0.001},{"lat":0.001,"lon":0},{"lat":0,"lon":0}]},
 {"type":"way","id":6,"tags":{"leisure":"park"},
  "geometry":[{"lat":0,"lon":0},{"lat":0,"lon":0.01},{"lat":0.01,"lon":0}]},
 {"type":"relation","id":7,"tags":{"name":"Parque Dos","leisure":"park"},
  "members":[
   {"role":"outer","geometry":[{"lat":1,"lon":1},{"lat":1,"lon":1.01}]},
   {"role":"outer","geometry":[{"lat":1.01,"lon":1.01},{"lat":1,"lon":1.01}]},
   {"role":"outer","geometry":[{"lat":1.01,"lon":1.01},{"lat":1.01,"lon":1},{"lat":1,"lon":1}]}
  ]}
]}''';
    final parks = ParkStore.parseOverpass(body);
    expect(parks.map((p) => p.name), ['Plaza Uno', 'Parque Dos']);
    final dos = parks.last;
    expect(dos.osmId, 'relation/7');
    expect(dos.contains(const GeoPoint(1.005, 1.005)), isTrue);
  });

  test('tile keys cover the bounds', () {
    final keys = ParkStore.tileKeysFor(
      const GeoBounds(-34.61, -58.44, -34.59, -58.42),
    );
    expect(keys, isNotEmpty);
    for (final key in keys) {
      final b = ParkStore.tileBounds(key);
      expect(b.north - b.south, closeTo(ParkStore.tileDegrees, 1e-9));
    }
  });

  group('with Hive', () {
    setUp(() async {
      await setUpTestHive();
      if (!Hive.isAdapterRegistered(26)) {
        Hive.registerAdapter(CardModelAdapter());
      }
    });

    tearDown(() async {
      await tearDownTestHive();
    });

    test('visited cells merge across runs', () async {
      final store = ParkStore.instance;
      final first = ParkVisit(park: park, insideMeters: 300, cells: {'1:1'});
      final second = ParkVisit(park: park, insideMeters: 300, cells: {'1:2'});
      final (_, isNew) = await store.recordVisit(first, DateTime(2026));
      final (capture, again) = await store.recordVisit(
        second,
        DateTime(2026, 2),
      );
      expect(isNew, isTrue);
      expect(again, isFalse);
      expect(capture.runCount, 2);
      expect(capture.cells, {'1:1', '1:2'});
      expect(store.capture('way/1')!.cells, {'1:1', '1:2'});
    });

    test('a similar run counts as the same route card', () async {
      final start = DateTime(2026, 12, 18, 20);
      RunSession run(String id, double meters, int seconds) {
        final session = RunSession(
          id: id,
          startedAt: start,
          lastAliveAt: start,
          gpsDistanceMeters: meters,
        );
        session.seal(
          endedAt: start.add(Duration(seconds: seconds)),
          status: 'completed',
        );
        return session;
      }

      final loop = [
        [
          GeoPoint(m(10), m(10)),
          GeoPoint(m(10), m(400)),
          GeoPoint(m(400), m(400)),
          GeoPoint(m(20), m(15)),
        ],
      ];
      final card = await RouteCardService.saveFromRun(
        name: 'Parque Test loop',
        parkOsmId: 'way/1',
        parkName: 'Parque Test',
        session: run('a', 6000, 4000),
        segments: loop,
        workoutId: 'w1',
      );
      expect(card.cardType, CardType.route);
      expect(RouteCardService.isLoop(loop), isTrue);
      expect(RouteCardService.routeCardsSync().single.id, card.id);

      final near = GeoPoint(m(60), m(10));
      expect(
        RouteCardService.findMatch(
          distanceMeters: 6500,
          start: near,
          parkOsmId: 'way/1',
        )?.id,
        card.id,
      );
      expect(
        RouteCardService.findMatch(
          distanceMeters: 8000,
          start: near,
          parkOsmId: 'way/1',
        ),
        isNull,
        reason: 'more than 15% longer',
      );
      expect(
        RouteCardService.findMatch(
          distanceMeters: 6000,
          start: GeoPoint(m(400), m(400)),
          parkOsmId: 'way/1',
        ),
        isNull,
        reason: 'starts too far away',
      );

      final best = await RouteCardService.recordRun(
        card,
        run('b', 6100, 3900),
        workoutId: 'w2',
      );
      expect(best, isTrue);
      expect(RouteCardService.runCountOf(card), 2);
      expect(RouteCardService.bestSecondsOf(card), 3900);
      // Same workout again is ignored.
      await RouteCardService.recordRun(
        card,
        run('b', 6100, 3900),
        workoutId: 'w2',
      );
      expect(RouteCardService.runCountOf(card), 2);
    });
  });
}
