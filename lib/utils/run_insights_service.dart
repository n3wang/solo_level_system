import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/park_matcher.dart';
import 'package:solo_level_system/utils/park_store.dart';
import 'package:solo_level_system/utils/route_card_service.dart';
import 'package:solo_level_system/utils/route_geometry.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:solo_level_system/utils/run_session_store.dart';

/// What a finished run means: parks entered, a matched or suggested route.
class RunInsights {
  final List<List<GeoPoint>> segments;
  final List<ParkVisit> visits;

  /// Parks captured for the first time by this run.
  final Set<String> newParkIds;

  /// Park holding most of the run, when at least [RunInsightsService.dominantShare].
  final ParkVisit? dominant;

  final CardModel? matchedCard;
  final bool newBest;
  final String? placeName;

  /// True when park data could not be loaded (offline); retried later.
  final bool parksPending;

  const RunInsights({
    required this.segments,
    this.visits = const [],
    this.newParkIds = const {},
    this.dominant,
    this.matchedCard,
    this.newBest = false,
    this.placeName,
    this.parksPending = false,
  });

  bool get canSuggestRoute => dominant != null && matchedCard == null;
}

/// Runs once per finished run and writes its results into the history row,
/// so later views (history, tiles) read them without any network or map API.
class RunInsightsService {
  RunInsightsService._();

  /// Share of the run inside one park before it counts as a park run.
  static const dominantShare = 0.6;

  static final _store = RunSessionStore.instance;
  static final _parks = ParkStore.instance;

  /// [targetCard] is the route card the run was started from, if any.
  static Future<RunInsights> process(
    RunSession session, {
    CardModel? targetCard,
  }) async {
    final segments = RunSessionStore.simplifiedSegments(session);
    if (segments.isEmpty) return RunInsights(segments: segments);
    final workoutId = session.workoutSessionId;
    final row = workoutId == null ? null : _store.historyRow(workoutId);
    final alreadyDone = row?.additionalData['insightsDone'] == true;
    final bounds = GeoBounds.of(segments.expand((s) => s))!;

    List<ParkRecord> parks;
    var pending = false;
    if (alreadyDone) {
      await _parks.ensureOpen();
      parks = _parks.cachedParksFor(bounds);
    } else {
      try {
        parks = await _parks.parksFor(bounds);
        await _parks.removePending(session.id);
      } catch (error) {
        debugPrint('RunInsights: park fetch failed: $error');
        await _parks.addPending(session.id);
        parks = _parks.cachedParksFor(bounds);
        pending = true;
      }
    }

    final visits = ParkMatcher.match(segments, parks);
    final captured = visits.where((v) => v.captured).toList();
    final newIds = <String>{};
    final ended = session.endedAt ?? session.lastAliveAt;
    if (!alreadyDone && !pending) {
      for (final visit in captured) {
        final (_, isNew) = await _parks.recordVisit(visit, ended);
        if (isNew) newIds.add(visit.park.osmId);
      }
    } else if (alreadyDone) {
      final stored = row?.additionalData['newParks'];
      if (stored is List) newIds.addAll(stored.cast<String>());
    }

    final routeMeters = segments.fold<double>(
      0,
      (sum, s) => sum + RouteGeometry.lengthMeters(s),
    );
    ParkVisit? dominant;
    if (captured.isNotEmpty && routeMeters > 0) {
      final top = captured.first;
      if (top.insideMeters / routeMeters >= dominantShare) dominant = top;
    }

    final match = RouteCardService.findMatch(
      distanceMeters: session.displayDistanceMeters,
      start: segments.first.first,
      parkOsmId: targetCard == null ? dominant?.park.osmId : null,
      preferred: targetCard,
    );
    var newBest = false;
    if (match != null && (dominant != null || targetCard != null)) {
      newBest = await RouteCardService.recordRun(
        match,
        session,
        workoutId: workoutId,
      );
    }

    var placeName = row?.additionalData['placeName'] as String?;
    placeName ??= dominant?.park.name;
    if (placeName == null && !alreadyDone) {
      placeName = await _reverseGeocode(segments.first.first);
    }

    if (workoutId != null && !alreadyDone) {
      await _store.updateHistoryData(workoutId, {
        'insightsDone': !pending,
        'parks': captured.map((v) => v.park.osmId).toList(),
        'newParks': newIds.toList(),
        'placeName': ?placeName,
        if (match != null) 'routeCardId': match.id,
      });
    }

    return RunInsights(
      segments: segments,
      visits: visits,
      newParkIds: newIds,
      dominant: dominant,
      matchedCard: (dominant != null || targetCard != null) ? match : null,
      newBest: newBest,
      placeName: placeName,
      parksPending: pending,
    );
  }

  /// Read-only view for history: cached parks only, nothing recorded.
  static Future<RunInsights> view(RunSession session) async {
    final segments = RunSessionStore.simplifiedSegments(session);
    if (segments.isEmpty) return RunInsights(segments: segments);
    await _parks.ensureOpen();
    final bounds = GeoBounds.of(segments.expand((s) => s))!;
    final visits = ParkMatcher.match(segments, _parks.cachedParksFor(bounds));
    final row = session.workoutSessionId == null
        ? null
        : _store.historyRow(session.workoutSessionId!);
    final cardId = row?.additionalData['routeCardId'];
    CardModel? card;
    if (cardId is String) {
      for (final c in RouteCardService.routeCardsSync()) {
        if (c.id == cardId) card = c;
      }
    }
    return RunInsights(
      segments: segments,
      visits: visits,
      matchedCard: card,
      placeName: row?.additionalData['placeName'] as String?,
    );
  }

  /// Retries runs whose park lookup failed offline. Call at app start.
  static Future<void> retryPending() async {
    try {
      final ids = await _parks.pendingRunIds();
      for (final id in ids) {
        final session = await _store.loadById(id);
        if (session == null || session.isOpen) {
          await _parks.removePending(id);
          continue;
        }
        await process(session);
      }
    } catch (error) {
      debugPrint('RunInsights: retry failed: $error');
    }
  }

  /// Free platform geocoder (no Google API key, no billing). One call per run.
  static Future<String?> _reverseGeocode(GeoPoint p) async {
    if (!RunPlatform.isMobile) return null;
    try {
      final marks = await geo.Geocoding()
          .placemarkFromCoordinates(p.lat, p.lng)
          .timeout(const Duration(seconds: 8));
      if (marks.isEmpty) return null;
      final m = marks.first;
      final parts = [
        m.subLocality,
        m.locality,
      ].whereType<String>().where((s) => s.trim().isNotEmpty).toList();
      return parts.isEmpty ? null : parts.join(', ');
    } catch (_) {
      return null;
    }
  }
}
