import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:solo_level_system/utils/maps/maps_loader.dart';
import 'package:solo_level_system/utils/park_matcher.dart';
import 'package:solo_level_system/utils/route_geometry.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:solo_level_system/widgets/run/route_thumbnail.dart';

/// Route line colour on maps and thumbnails.
const Color kRunRouteColor = Color(0xFFF4511E);

/// A park to shade on the map, with the cells the user has run through.
class ParkOverlay {
  final ParkRecord park;
  final bool captured;
  final Set<String> cells;

  const ParkOverlay({
    required this.park,
    required this.captured,
    this.cells = const {},
  });
}

/// Google map of a run. Live mode follows the runner and throttles redraws;
/// summary mode fits the route and can hand back a one-time snapshot so
/// other screens reuse a PNG instead of loading the map again.
class RunRouteMap extends StatefulWidget {
  final List<List<GeoPoint>> segments;

  /// A saved route to follow, drawn dashed under the live line.
  final List<List<GeoPoint>> ghost;
  final List<ParkOverlay> parks;

  /// Where the runner is now (live mode), even before the route has points.
  final GeoPoint? here;
  final bool live;
  final bool interactive;
  final bool liteMode;
  final ValueChanged<List<int>>? onSnapshot;

  const RunRouteMap({
    super.key,
    required this.segments,
    this.ghost = const [],
    this.parks = const [],
    this.here,
    this.live = false,
    this.interactive = true,
    this.liteMode = false,
    this.onSnapshot,
  });

  @override
  State<RunRouteMap> createState() => _RunRouteMapState();
}

class _RunRouteMapState extends State<RunRouteMap> {
  static const _liveThrottle = Duration(seconds: 3);
  static const _maxCellsDrawn = 400;

  GoogleMapController? _controller;
  late List<List<GeoPoint>> _shown;
  DateTime _lastApplied = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _pending;
  bool _follow = true;
  bool _snapshotTaken = false;

  /// Live camera has been zoomed in on the runner at least once.
  bool _centered = false;

  /// Point the live camera follows: the newest fix, else the route's end.
  GeoPoint? get _liveTarget => widget.here ?? _lastPoint(_shown);

  @override
  void initState() {
    super.initState();
    _shown = widget.segments;
  }

  @override
  void didUpdateWidget(covariant RunRouteMap old) {
    super.didUpdateWidget(old);
    if (!widget.live) {
      if (identical(old.segments, widget.segments)) return;
      _shown = widget.segments;
      _fit();
      return;
    }
    // Live: batch updates so the map redraws at most every few seconds.
    final wait = _liveThrottle - DateTime.now().difference(_lastApplied);
    if (wait <= Duration.zero) {
      _applyLive();
    } else {
      _pending ??= Timer(wait, () {
        _pending = null;
        if (mounted) _applyLive();
      });
    }
  }

  void _applyLive() {
    _lastApplied = DateTime.now();
    setState(() => _shown = widget.segments);
    final target = _liveTarget;
    final controller = _controller;
    if (_follow && target != null && controller != null) {
      final at = LatLng(target.lat, target.lng);
      controller.animateCamera(
        _centered
            ? CameraUpdate.newLatLng(at)
            : CameraUpdate.newLatLngZoom(at, 16.5),
      );
      _centered = true;
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  static GeoPoint? _lastPoint(List<List<GeoPoint>> segments) {
    for (final s in segments.reversed) {
      if (s.isNotEmpty) return s.last;
    }
    return null;
  }

  List<GeoPoint> get _allPoints => [
    ..._shown.expand((s) => s),
    ...widget.ghost.expand((s) => s),
  ];

  Future<void> _fit() async {
    final controller = _controller;
    if (controller == null) return;
    final points = widget.live ? [?_liveTarget] : _allPoints;
    if (points.isEmpty) return;
    final b = GeoBounds.of(points)!;
    final CameraUpdate update;
    if (widget.live || (b.north - b.south < 1e-5 && b.east - b.west < 1e-5)) {
      update = CameraUpdate.newLatLngZoom(
        LatLng(points.last.lat, points.last.lng),
        16.5,
      );
    } else {
      update = CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(b.south, b.west),
          northeast: LatLng(b.north, b.east),
        ),
        40,
      );
    }
    if (widget.live) _centered = true;
    try {
      await controller.moveCamera(update);
    } catch (_) {
      // Bounds before layout can throw on Android; retry once laid out.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (mounted) await controller.moveCamera(update);
    }
  }

  Future<void> _maybeSnapshot() async {
    final callback = widget.onSnapshot;
    if (callback == null || _snapshotTaken || widget.live) return;
    _snapshotTaken = true;
    // Give tiles a moment to load before capturing.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;
    try {
      final bytes = await _controller?.takeSnapshot();
      if (bytes != null && bytes.isNotEmpty) callback(bytes);
    } catch (_) {}
  }

  Set<Polyline> _polylines() {
    final out = <Polyline>{};
    var i = 0;
    for (final s in widget.ghost) {
      out.add(
        Polyline(
          polylineId: PolylineId('ghost${i++}'),
          points: s.map((p) => LatLng(p.lat, p.lng)).toList(),
          color: Colors.black.withValues(alpha: 0.35),
          width: 6,
          patterns: [PatternItem.dash(18), PatternItem.gap(12)],
          zIndex: 1,
        ),
      );
    }
    i = 0;
    for (final s in _shown) {
      if (s.length < 2) continue;
      out.add(
        Polyline(
          polylineId: PolylineId('route${i++}'),
          points: s.map((p) => LatLng(p.lat, p.lng)).toList(),
          color: kRunRouteColor,
          width: 5,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
          zIndex: 2,
        ),
      );
    }
    return out;
  }

  Set<Marker> _markers() {
    final all = _shown.expand((s) => s).toList();
    final here = widget.here;
    // Browsers have no native blue location dot; draw one.
    final hereMarker = widget.live && kIsWeb && here != null
        ? Marker(
            markerId: const MarkerId('here'),
            position: LatLng(here.lat, here.lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueAzure,
            ),
            zIndexInt: 3,
          )
        : null;
    if (all.isEmpty) return {?hereMarker};
    return {
      ?hereMarker,
      Marker(
        markerId: const MarkerId('start'),
        position: LatLng(all.first.lat, all.first.lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        anchor: const Offset(0.5, 1),
      ),
      if (!widget.live && all.length > 1)
        Marker(
          markerId: const MarkerId('finish'),
          position: LatLng(all.last.lat, all.last.lng),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
    };
  }

  Set<Polygon> _polygons() {
    final out = <Polygon>{};
    var cellsDrawn = 0;
    for (final overlay in widget.parks) {
      var r = 0;
      for (final ring in overlay.park.rings) {
        out.add(
          Polygon(
            polygonId: PolygonId('${overlay.park.osmId}#${r++}'),
            points: ring.map((p) => LatLng(p.lat, p.lng)).toList(),
            fillColor: overlay.captured
                ? const Color(0xFF43A047).withValues(alpha: 0.22)
                : Colors.transparent,
            strokeColor: overlay.captured
                ? const Color(0xFF2E7D32)
                : Colors.grey.shade600,
            strokeWidth: 2,
            zIndex: 0,
          ),
        );
      }
      for (final key in overlay.cells) {
        if (cellsDrawn++ >= _maxCellsDrawn) break;
        out.add(
          Polygon(
            polygonId: PolygonId('${overlay.park.osmId}@$key'),
            points: RouteGeometry.cellRing(
              key,
            ).map((p) => LatLng(p.lat, p.lng)).toList(),
            fillColor: const Color(0xFF1B5E20).withValues(alpha: 0.28),
            strokeWidth: 0,
            strokeColor: Colors.transparent,
            zIndex: 0,
          ),
        );
      }
    }
    return out;
  }

  Widget _fallback() => ColoredBox(
    color: const Color(0xFFE8F0E3),
    child: RouteThumbnail(segments: _shown, color: kRunRouteColor),
  );

  @override
  Widget build(BuildContext context) {
    if (RunPlatform.isMobile) return _buildMap();
    if (!kIsWeb || !googleMapsSupported) return _fallback();
    // Web: the Maps JS script loads once, on first use.
    return FutureBuilder<bool>(
      future: ensureGoogleMapsLoaded(),
      builder: (context, snap) {
        if (snap.data == true) return _buildMap();
        if (snap.connectionState != ConnectionState.done) {
          return const ColoredBox(
            color: Color(0xFFE8F0E3),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _fallback();
      },
    );
  }

  Widget _buildMap() {
    final first = widget.live && widget.here != null
        ? widget.here
        : _shown.isNotEmpty && _shown.first.isNotEmpty
        ? _shown.first.first
        : (widget.ghost.isNotEmpty && widget.ghost.first.isNotEmpty
              ? widget.ghost.first.first
              : null);
    final map = GoogleMap(
      initialCameraPosition: CameraPosition(
        target: first == null
            ? const LatLng(0, 0)
            : LatLng(first.lat, first.lng),
        zoom: first == null ? 1 : (widget.live ? 16.5 : 15),
      ),
      polylines: _polylines(),
      markers: _markers(),
      polygons: _polygons(),
      myLocationEnabled: widget.live && !kIsWeb,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      compassEnabled: widget.interactive,
      liteModeEnabled: widget.liteMode && !kIsWeb,
      scrollGesturesEnabled: widget.interactive,
      zoomGesturesEnabled: widget.interactive,
      rotateGesturesEnabled: widget.interactive,
      tiltGesturesEnabled: false,
      onMapCreated: (controller) async {
        _controller = controller;
        await _fit();
        _maybeSnapshot();
      },
    );
    if (!widget.live) return map;
    return Stack(
      children: [
        Listener(
          // Any finger on the map stops follow mode until recentered.
          onPointerDown: (_) {
            if (_follow) setState(() => _follow = false);
          },
          child: map,
        ),
        if (!_follow)
          Positioned(
            right: 12,
            bottom: 12,
            child: FloatingActionButton.small(
              heroTag: 'run_recenter',
              onPressed: () {
                setState(() => _follow = true);
                _fit();
              },
              child: const Icon(Icons.navigation),
            ),
          ),
      ],
    );
  }
}
