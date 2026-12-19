import 'package:hive/hive.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/route_geometry.dart';
import 'package:uuid/uuid.dart';

/// Saved park routes, stored as [CardType.route] cards in the regular card
/// box so they show in the cards hub. Everything a tile or card needs is in
/// `metadata`, so drawing them never touches a map API.
class RouteCardService {
  RouteCardService._();

  static const boxName = 'motivationItems';
  static const _uuid = Uuid();

  /// A run is the same route when its distance is within this fraction and
  /// it starts within [startRadiusM] of the saved start.
  static const distanceTolerance = 0.15;
  static const startRadiusM = 200.0;

  /// A route is a loop when it finishes this close to where it started.
  static const loopRadiusM = 150.0;

  static Future<Box<CardModel>> _box() async {
    if (!Hive.isBoxOpen(boxName)) await Hive.openBox<CardModel>(boxName);
    return Hive.box<CardModel>(boxName);
  }

  static List<CardModel> routeCardsSync() {
    if (!Hive.isBoxOpen(boxName)) return const [];
    final list = Hive.box<CardModel>(
      boxName,
    ).values.where((card) => card.cardType == CardType.route).toList();
    list.sort((a, b) => lastRunAt(b).compareTo(lastRunAt(a)));
    return list;
  }

  static DateTime lastRunAt(CardModel card) =>
      DateTime.tryParse('${card.metadata['lastRunAt']}') ?? card.createdAt;

  static List<List<GeoPoint>> segmentsOf(CardModel card) =>
      RouteGeometry.decodeSegments(card.metadata['route'] as String?);

  static double distanceOf(CardModel card) =>
      (card.metadata['distanceMeters'] as num?)?.toDouble() ?? 0;

  static int runCountOf(CardModel card) =>
      (card.metadata['runCount'] as num?)?.toInt() ?? 0;

  static int? bestSecondsOf(CardModel card) =>
      (card.metadata['bestSeconds'] as num?)?.toInt();

  static bool isLoop(List<List<GeoPoint>> segments) {
    if (segments.isEmpty) return false;
    return RouteGeometry.distanceMeters(
          segments.first.first,
          segments.last.last,
        ) <=
        loopRadiusM;
  }

  static String suggestedName(String parkName, List<List<GeoPoint>> segments) =>
      '$parkName ${isLoop(segments) ? 'loop' : 'run'}';

  /// Matching rule: same distance band and a nearby start. When
  /// [parkOsmId] is given only that park's cards are considered; a targeted
  /// run passes the card it was started from as [preferred].
  static CardModel? findMatch({
    required double distanceMeters,
    required GeoPoint start,
    String? parkOsmId,
    CardModel? preferred,
  }) {
    bool fits(CardModel card) {
      final saved = distanceOf(card);
      if (saved <= 0) return false;
      if ((distanceMeters - saved).abs() / saved > distanceTolerance) {
        return false;
      }
      final s = card.metadata['start'];
      if (s is! List) return false;
      return RouteGeometry.distanceMeters(GeoPoint.fromList(s), start) <=
          startRadiusM;
    }

    if (preferred != null && fits(preferred)) return preferred;
    for (final card in routeCardsSync()) {
      if (parkOsmId != null && card.metadata['parkOsmId'] != parkOsmId) {
        continue;
      }
      if (fits(card)) return card;
    }
    return null;
  }

  static CardRarity _rarityFor(double meters) {
    if (meters >= 10000) return CardRarity.epic;
    if (meters >= 6000) return CardRarity.rare;
    if (meters >= 3000) return CardRarity.uncommon;
    return CardRarity.common;
  }

  static Future<CardModel> saveFromRun({
    required String name,
    required String parkOsmId,
    required String parkName,
    required RunSession session,
    required List<List<GeoPoint>> segments,
    required String? workoutId,
    String? snapshotPath,
  }) async {
    final box = await _box();
    final ended = session.endedAt ?? session.lastAliveAt;
    final distance = session.displayDistanceMeters;
    final moving = session.movingTimeAt(ended).inSeconds;
    final pace = session.avgPaceSecPerKmAt(ended);
    final bounds = GeoBounds.of(segments.expand((s) => s));
    final now = DateTime.now();
    final kind = isLoop(segments) ? 'loop' : 'route';
    final card = CardModel(
      id: 'route_${_uuid.v4()}',
      type: CardType.route.wire,
      title: name,
      description:
          '${RunSession.formatMeters(distance)} $kind in $parkName.;'
          'Run it again from the Run page to beat your best.',
      category: 'running',
      pointsCost: 0,
      isAcquired: true,
      createdAt: now,
      acquiredAt: now,
      isSystem: false,
      acquisitionCount: 1,
      acquisitionHistory: [now],
      rarity: _rarityFor(distance).wire,
      metadata: {
        'parkOsmId': parkOsmId,
        'parkName': parkName,
        'route': RouteGeometry.encodeSegments(segments),
        'distanceMeters': distance,
        if (bounds != null) 'bounds': bounds.toList(),
        'start': segments.first.first.toList(),
        'isLoop': kind == 'loop',
        'runCount': 1,
        'bestSeconds': moving,
        'bestPaceSecPerKm': pace,
        'lastRunAt': ended.toIso8601String(),
        'workoutIds': [?workoutId],
        if (snapshotPath != null) 'localImagePath': snapshotPath,
      },
    );
    await box.put(card.id, card);
    return card;
  }

  /// Counts [session] as another run of [card]. Safe to call twice for the
  /// same workout. Returns true when this run set a new best.
  static Future<bool> recordRun(
    CardModel card,
    RunSession session, {
    required String? workoutId,
  }) async {
    final meta = Map<String, dynamic>.of(card.metadata);
    final done = ((meta['workoutIds'] as List?) ?? const []).cast<String>();
    if (workoutId != null && done.contains(workoutId)) return false;
    final ended = session.endedAt ?? session.lastAliveAt;
    final moving = session.movingTimeAt(ended).inSeconds;
    final best = (meta['bestSeconds'] as num?)?.toInt();
    final isBest = best == null || moving < best;
    meta['runCount'] = ((meta['runCount'] as num?)?.toInt() ?? 0) + 1;
    meta['lastRunAt'] = ended.toIso8601String();
    meta['workoutIds'] = [...done, ?workoutId];
    if (isBest) {
      meta['bestSeconds'] = moving;
      meta['bestPaceSecPerKm'] = session.avgPaceSecPerKmAt(ended);
    }
    card.metadata = meta;
    card.recordAcquisition();
    await card.save();
    return isBest;
  }

  static Future<void> setSnapshot(CardModel card, String path) async {
    card.metadata = {...card.metadata, 'localImagePath': path};
    await card.save();
  }
}
