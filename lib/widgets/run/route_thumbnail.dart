import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:solo_level_system/utils/route_geometry.dart';

/// Route drawn locally from stored points: no map tiles, no API calls.
/// Used for lists, cards and tiles, and as the desktop map fallback.
class RouteThumbnail extends StatelessWidget {
  final List<List<GeoPoint>> segments;
  final Color color;
  final double strokeWidth;
  final EdgeInsets padding;
  final bool showEnds;

  const RouteThumbnail({
    super.key,
    required this.segments,
    required this.color,
    this.strokeWidth = 3,
    this.padding = const EdgeInsets.all(12),
    this.showEnds = true,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: RoutePainter(
        segments: segments,
        color: color,
        strokeWidth: strokeWidth,
        padding: padding,
        showEnds: showEnds,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class RoutePainter extends CustomPainter {
  final List<List<GeoPoint>> segments;
  final Color color;
  final double strokeWidth;
  final EdgeInsets padding;
  final bool showEnds;

  RoutePainter({
    required this.segments,
    required this.color,
    this.strokeWidth = 3,
    this.padding = const EdgeInsets.all(12),
    this.showEnds = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final all = segments.expand((s) => s).toList();
    if (all.isEmpty) return;
    final bounds = GeoBounds.of(all)!;
    // Equirectangular with the longitude squeezed by latitude, so the shape
    // keeps its real proportions.
    final cosLat = math.cos((bounds.south + bounds.north) / 2 * math.pi / 180);
    final spanX = math.max((bounds.east - bounds.west) * cosLat, 1e-6);
    final spanY = math.max(bounds.north - bounds.south, 1e-6);
    final w = size.width - padding.horizontal;
    final h = size.height - padding.vertical;
    if (w <= 0 || h <= 0) return;
    final scale = math.min(w / spanX, h / spanY);
    final offX = padding.left + (w - spanX * scale) / 2;
    final offY = padding.top + (h - spanY * scale) / 2;
    Offset project(GeoPoint p) => Offset(
      offX + (p.lng - bounds.west) * cosLat * scale,
      offY + (bounds.north - p.lat) * scale,
    );

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final segment in segments) {
      if (segment.length < 2) continue;
      final path = Path()
        ..moveTo(project(segment.first).dx, project(segment.first).dy);
      for (final p in segment.skip(1)) {
        final o = project(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, paint);
    }
    if (showEnds) {
      final r = strokeWidth * 1.4;
      canvas.drawCircle(
        project(all.first),
        r,
        Paint()..color = const Color(0xFF43A047),
      );
      canvas.drawCircle(
        project(all.last),
        r,
        Paint()..color = const Color(0xFF212121),
      );
    }
  }

  @override
  bool shouldRepaint(covariant RoutePainter old) =>
      old.segments != segments ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
