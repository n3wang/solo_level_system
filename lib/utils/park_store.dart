import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:solo_level_system/utils/park_matcher.dart';
import 'package:solo_level_system/utils/route_geometry.dart';

/// Captured-park progress, merged across runs.
class ParkCapture {
  final String osmId;
  final String name;
  final DateTime firstCapturedAt;
  DateTime lastRunAt;
  int runCount;
  Set<String> cells;

  ParkCapture({
    required this.osmId,
    required this.name,
    required this.firstCapturedAt,
    required this.lastRunAt,
    required this.runCount,
    required this.cells,
  });

  Map<String, dynamic> toMap() => {
    'osmId': osmId,
    'name': name,
    'firstCapturedAt': firstCapturedAt.toIso8601String(),
    'lastRunAt': lastRunAt.toIso8601String(),
    'runCount': runCount,
    'cells': cells.toList(),
  };

  static ParkCapture fromMap(Map raw) => ParkCapture(
    osmId: raw['osmId'] as String,
    name: raw['name'] as String,
    firstCapturedAt: DateTime.parse(raw['firstCapturedAt'] as String),
    lastRunAt: DateTime.parse(raw['lastRunAt'] as String),
    runCount: (raw['runCount'] as num).toInt(),
    cells: ((raw['cells'] as List?) ?? const []).cast<String>().toSet(),
  );
}

/// Park outlines come from the free OpenStreetMap Overpass API, never from
/// a billed Google API. Each ~5 km area tile is fetched once and cached for
/// [tileTtl]; an empty tile is cached too so it is never asked again.
class ParkStore {
  ParkStore._();

  static final ParkStore instance = ParkStore._();

  static const parksBoxName = 'parks';
  static const tilesBoxName = 'parkTiles';
  static const capturesBoxName = 'parkCaptures';
  static const flagsBoxName = 'app_init_flags';
  static const pendingKey = 'pendingParkRuns';

  static const tileDegrees = 0.05;
  static const tileTtl = Duration(days: 90);
  static const _maxTilesPerRun = 9;
  static const _overpassUrl = 'https://overpass-api.de/api/interpreter';

  /// Parks smaller than this are pocket greens, not worth a card.
  static const minAreaM2 = 3000.0;

  Future<Box> _box(String name) async {
    if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
    return Hive.box(name);
  }

  Future<void> ensureOpen() async {
    await _box(parksBoxName);
    await _box(tilesBoxName);
    await _box(capturesBoxName);
  }

  static List<String> tileKeysFor(GeoBounds bounds) {
    final rowS = (bounds.south / tileDegrees).floor();
    final rowN = (bounds.north / tileDegrees).floor();
    final colW = (bounds.west / tileDegrees).floor();
    final colE = (bounds.east / tileDegrees).floor();
    return [
      for (var r = rowS; r <= rowN; r++)
        for (var c = colW; c <= colE; c++) '$r:$c',
    ];
  }

  static GeoBounds tileBounds(String key) {
    final parts = key.split(':');
    final r = int.parse(parts[0]);
    final c = int.parse(parts[1]);
    return GeoBounds(
      r * tileDegrees,
      c * tileDegrees,
      (r + 1) * tileDegrees,
      (c + 1) * tileDegrees,
    );
  }

  /// Parks already on the phone that touch [bounds]. No network. Used by
  /// the live map so a run never waits on (or pays for) a fetch.
  List<ParkRecord> cachedParksFor(GeoBounds bounds) {
    if (!Hive.isBoxOpen(parksBoxName)) return const [];
    final out = <ParkRecord>[];
    for (final raw in Hive.box(parksBoxName).values) {
      if (raw is! Map) continue;
      final park = ParkRecord.fromMap(raw);
      if (park.bounds.intersects(bounds)) out.add(park);
    }
    return out;
  }

  /// Parks touching [bounds], fetching only tiles that are missing or stale.
  /// Throws when a needed tile cannot be fetched, so callers can retry later.
  Future<List<ParkRecord>> parksFor(GeoBounds bounds) async {
    await ensureOpen();
    final tiles = await _box(tilesBoxName);
    final keys = tileKeysFor(bounds).take(_maxTilesPerRun);
    final now = DateTime.now();
    for (final key in keys) {
      final entry = tiles.get(key);
      if (entry is Map) {
        final fetchedAt = DateTime.tryParse('${entry['fetchedAt']}');
        if (fetchedAt != null && now.difference(fetchedAt) < tileTtl) continue;
      }
      await _fetchTile(key);
    }
    return cachedParksFor(bounds);
  }

  Future<void> _fetchTile(String key) async {
    final b = tileBounds(key);
    final bbox = '${b.south},${b.west},${b.north},${b.east}';
    final query =
        '[out:json][timeout:25];'
        '(way["leisure"="park"]($bbox);relation["leisure"="park"]($bbox););'
        'out geom;';
    debugPrint('ParkStore: Overpass fetch for tile $key');
    final response = await http
        .post(
          Uri.parse(_overpassUrl),
          headers: {'User-Agent': 'IRLQuest-run/1.0'},
          body: {'data': query},
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw http.ClientException('Overpass ${response.statusCode}');
    }
    final parks = parseOverpass(response.body);
    final parksBox = await _box(parksBoxName);
    for (final park in parks) {
      await parksBox.put(park.osmId, park.toMap());
    }
    final tiles = await _box(tilesBoxName);
    await tiles.put(key, {
      'fetchedAt': DateTime.now().toIso8601String(),
      'ids': parks.map((p) => p.osmId).toList(),
    });
  }

  /// Named parks from an Overpass `out geom` response.
  static List<ParkRecord> parseOverpass(String body) {
    final json = jsonDecode(body);
    final elements = (json is Map ? json['elements'] : null) as List? ?? [];
    final out = <ParkRecord>[];
    for (final el in elements) {
      if (el is! Map) continue;
      final tags = el['tags'];
      final name = tags is Map ? tags['name'] : null;
      if (name is! String || name.trim().isEmpty) continue;
      final type = el['type'];
      final id = '$type/${el['id']}';
      List<List<GeoPoint>> rings;
      if (type == 'way') {
        rings = [_geom(el['geometry'])];
      } else if (type == 'relation') {
        final members = (el['members'] as List?) ?? const [];
        rings = _assembleRings([
          for (final m in members)
            if (m is Map && m['role'] == 'outer' && m['geometry'] is List)
              _geom(m['geometry']),
        ]);
      } else {
        continue;
      }
      final park = ParkRecord.build(osmId: id, name: name.trim(), rings: rings);
      if (park != null && park.areaM2 >= minAreaM2) out.add(park);
    }
    return out;
  }

  static List<GeoPoint> _geom(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final p in raw)
        if (p is Map && p['lat'] is num && p['lon'] is num)
          GeoPoint((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
    ];
  }

  /// Joins outer member ways end to end into closed rings.
  static List<List<GeoPoint>> _assembleRings(List<List<GeoPoint>> parts) {
    final pool = parts.where((p) => p.length >= 2).toList();
    final rings = <List<GeoPoint>>[];
    while (pool.isNotEmpty) {
      final ring = List<GeoPoint>.of(pool.removeAt(0));
      var grew = true;
      while (grew && ring.first != ring.last) {
        grew = false;
        for (var i = 0; i < pool.length; i++) {
          final part = pool[i];
          if (part.first == ring.last) {
            ring.addAll(part.skip(1));
          } else if (part.last == ring.last) {
            ring.addAll(part.reversed.skip(1));
          } else {
            continue;
          }
          pool.removeAt(i);
          grew = true;
          break;
        }
      }
      if (ring.length >= 3) rings.add(ring);
    }
    return rings;
  }

  ParkCapture? capture(String osmId) {
    if (!Hive.isBoxOpen(capturesBoxName)) return null;
    final raw = Hive.box(capturesBoxName).get(osmId);
    return raw is Map ? ParkCapture.fromMap(raw) : null;
  }

  /// Records a captured visit and merges its cells. Returns the capture and
  /// whether this run captured the park for the first time.
  Future<(ParkCapture, bool)> recordVisit(ParkVisit visit, DateTime at) async {
    final box = await _box(capturesBoxName);
    final existing = box.get(visit.park.osmId);
    final ParkCapture capture;
    final isNew = existing is! Map;
    if (existing is Map) {
      capture = ParkCapture.fromMap(existing)
        ..lastRunAt = at
        ..runCount += 1;
      capture.cells = {...capture.cells, ...visit.cells};
    } else {
      capture = ParkCapture(
        osmId: visit.park.osmId,
        name: visit.park.name,
        firstCapturedAt: at,
        lastRunAt: at,
        runCount: 1,
        cells: visit.cells,
      );
    }
    await box.put(capture.osmId, capture.toMap());
    return (capture, isNew);
  }

  // ---- offline retry --------------------------------------------------------

  Future<List<String>> pendingRunIds() async {
    final flags = await _box(flagsBoxName);
    final raw = flags.get(pendingKey);
    return raw is List ? raw.cast<String>() : <String>[];
  }

  Future<void> addPending(String runId) async {
    final flags = await _box(flagsBoxName);
    final list = await pendingRunIds();
    if (!list.contains(runId)) await flags.put(pendingKey, [...list, runId]);
  }

  Future<void> removePending(String runId) async {
    final flags = await _box(flagsBoxName);
    final list = await pendingRunIds();
    await flags.put(pendingKey, list.where((id) => id != runId).toList());
  }
}
