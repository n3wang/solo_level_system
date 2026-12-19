import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_meta.dart';

/// Title / category capsule used on full-bleed card faces.
class CollectibleCardTitlePill extends StatelessWidget {
  final String text;
  final bool emphasis;
  final TextStyle? style;

  const CollectibleCardTitlePill(
    this.text, {
    super.key,
    this.emphasis = false,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: emphasis
            ? Colors.white.withValues(alpha: 0.94)
            : Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style:
            style ??
            Theme.of(context).textTheme.labelSmall?.copyWith(
              color: emphasis ? Colors.black87 : Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 11,
              height: 1.1,
            ),
      ),
    );
  }
}

/// Black nameplate along the bottom of every card (tile and detail): a thin
/// type-coloured divider line on top, the title in small white type, then the
/// mastery hearts. Fills the height its parent gives it.
class CollectibleCardNameplate extends StatelessWidget {
  final CatalogCard card;
  final double titleSize;
  final double heartSize;
  final double accentWidth;
  final EdgeInsetsGeometry padding;
  final int titleMaxLines;

  /// Extra lines under the hearts (detail facts, program duration).
  final List<Widget> footer;

  /// Follow the system font size. Off on grid tiles: the plate is a fixed
  /// share of a ~80px card, so scaled text would not fit.
  final bool scaleText;

  /// Draw the divider as a moving wave (e.g. while the card's music plays).
  final bool waving;

  /// Faded palette for a card not yet owned. Defaults to the card's state.
  final bool? locked;

  const CollectibleCardNameplate({
    super.key,
    required this.card,
    this.titleSize = CollectibleCardLayout.tileTitleFontSize,
    this.heartSize = CollectibleCardLayout.tileHeartSize,
    this.accentWidth = 2.5,
    this.padding = const EdgeInsets.fromLTRB(4, 3, 4, 2),
    this.titleMaxLines = 2,
    this.footer = const [],
    this.scaleText = false,
    this.waving = false,
    this.locked,
  });

  static const Color background = Color(0xFF121212);

  /// Plate for cards not yet acquired: a soft slate instead of black, so
  /// locked cards read as faded next to owned ones.
  static const Color lockedBackground = Color(0xFF4A4A50);

  @override
  Widget build(BuildContext context) {
    final hearts = collectibleMasteryHearts(card);
    final locked = this.locked ?? !card.isAcquired;
    final plateColor = locked ? lockedBackground : background;
    final typeAccent = collectibleTypeAccent(card);
    final accent = locked
        ? Color.lerp(typeAccent, lockedBackground, 0.55)!
        : typeAccent;
    final titleColor = locked
        ? Colors.white.withValues(alpha: 0.72)
        : Colors.white;
    final plate = DecoratedBox(
      decoration: BoxDecoration(
        color: plateColor,
        // While waving the border keeps its space but the wave paints the line.
        border: Border(
          top: BorderSide(
            color: waving ? plateColor : accent,
            width: accentWidth,
          ),
        ),
      ),
      // Content is laid out at its natural height and clipped, so a long
      // title can never paint an overflow stripe.
      child: ClipRect(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: scaleText ? double.infinity : 1.0,
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minHeight: 0,
            maxHeight: double.infinity,
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Half a letter of air between the divider and the title.
                  SizedBox(height: titleSize * 0.5),
                  Text(
                    card.title,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: titleColor,
                      fontWeight: FontWeight.w700,
                      fontSize: titleSize,
                      height: 1.1,
                    ),
                  ),
                  if (hearts > 0) ...[
                    SizedBox(height: heartSize * 0.2),
                    CollectibleMasteryHearts(count: hearts, size: heartSize),
                  ],
                  ...footer,
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!waving) return plate;
    // The wave's troughs sit where the straight line was and its crests rise
    // into the picture; the black plate fills everything under the wave.
    final amplitude = accentWidth * 1.6;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: plate),
        Positioned(
          left: 0,
          right: 0,
          top: -(amplitude * 2 + accentWidth),
          height: amplitude * 2 + accentWidth * 2,
          child: IgnorePointer(
            child: CollectibleWaveLine(
              color: accent,
              fillBelow: plateColor,
              strokeWidth: accentWidth,
              amplitude: amplitude,
            ),
          ),
        ),
      ],
    );
  }
}

/// A line along the bottom of its box that ripples upward like a sound wave,
/// with [fillBelow] painted under it. Its troughs touch the bottom
/// [strokeWidth] band, so at zero amplitude it is a straight line there.
/// Fades its amplitude in when it appears; holds still when the system asks
/// for reduced motion.
class CollectibleWaveLine extends StatefulWidget {
  final Color color;
  final Color? fillBelow;
  final double strokeWidth;
  final double amplitude;

  const CollectibleWaveLine({
    super.key,
    required this.color,
    this.fillBelow,
    required this.strokeWidth,
    required this.amplitude,
  });

  @override
  State<CollectibleWaveLine> createState() => _CollectibleWaveLineState();
}

class _CollectibleWaveLineState extends State<CollectibleWaveLine>
    with TickerProviderStateMixin {
  /// Seconds since the wave appeared. A plain clock rather than a repeating
  /// controller, so the shape never comes back round to the same frame.
  final ValueNotifier<double> _time = ValueNotifier(0);
  late final Ticker _ticker = createTicker(
    (elapsed) => _time.value = elapsed.inMicroseconds / 1e6,
  );
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  )..forward();
  late final _WaveBeats _beats = _WaveBeats(math.Random());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _WavePainter(
          time: _time,
          grow: CurvedAnimation(parent: _grow, curve: Curves.easeOut),
          beats: _beats,
          color: widget.color,
          fillBelow: widget.fillBelow,
          strokeWidth: widget.strokeWidth,
          amplitude: widget.amplitude,
        ),
        size: Size.infinite,
      ),
    );
  }
}

/// Random "beats": a kick every 0.35–1.1 s with a random strength and a
/// random spot along the line, decaying quickly. Gives the wave the uneven
/// pulse of music without listening to it.
class _WaveBeats {
  final math.Random _rng;
  final List<({double at, double strength, double x})> _hits = [];
  double _next = 0.2;

  _WaveBeats(this._rng);

  /// Bump at horizontal fraction [fx] (0..1) at time [t], in 0..1.
  double at(double t, double fx) {
    while (t >= _next) {
      _hits.add((
        at: _next,
        strength: 0.35 + _rng.nextDouble() * 0.65,
        x: _rng.nextDouble(),
      ));
      _next += 0.35 + _rng.nextDouble() * 0.75;
    }
    _hits.removeWhere((h) => t - h.at > 1.2);
    var sum = 0.0;
    for (final h in _hits) {
      final age = t - h.at;
      if (age < 0) continue;
      // Quick attack, exponential decay, strongest near its spot but felt
      // along the whole line.
      final attack = math.min(1.0, age / 0.06);
      final decay = math.exp(-age * 4.5);
      final dx = (fx - h.x).abs();
      final spread = 0.45 + 0.55 * math.exp(-dx * dx * 8);
      sum += h.strength * attack * decay * spread;
    }
    return sum.clamp(0.0, 1.0);
  }
}

class _WavePainter extends CustomPainter {
  final ValueListenable<double> time;
  final Animation<double> grow;
  final _WaveBeats beats;
  final Color color;
  final Color? fillBelow;
  final double strokeWidth;
  final double amplitude;

  _WavePainter({
    required this.time,
    required this.grow,
    required this.beats,
    required this.color,
    required this.fillBelow,
    required this.strokeWidth,
    required this.amplitude,
  }) : super(repaint: Listenable.merge([time, grow]));

  static const _tau = 2 * math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final g = grow.value;
    if (size.width <= 0) return;
    // Slow drifting loudness: sines at unrelated rates never line up again.
    final drift =
        0.55 + 0.25 * math.sin(t * 0.73) + 0.2 * math.sin(t * 1.91 + 1.3);
    final path = Path();
    final step = 2.0;
    for (double x = 0; ; x += step) {
      final px = math.min(x, size.width);
      final fx = px / size.width;
      // Three travelling sines with irrational wavelength and speed ratios.
      final shape =
          0.5 * math.sin(px / 52 * _tau - t * 3.1) +
          0.3 * math.sin(px / 31.4 * _tau + t * 4.7) +
          0.2 * math.sin(px / 17.9 * _tau - t * 7.3);
      // A loudness bump that wanders along the line.
      final sway = 0.65 + 0.35 * math.sin(fx * 5.3 - t * 1.37);
      final energy = (drift * sway * 0.6 + beats.at(t, fx) * 0.75).clamp(
        0.08,
        1.0,
      );
      final a = amplitude * energy * g;
      // Troughs (shape = 1) stay on the bottom band's centre; crests rise.
      final y = size.height - strokeWidth / 2 - a + a * shape;
      if (x == 0) {
        path.moveTo(px, y);
      } else {
        path.lineTo(px, y);
      }
      if (px >= size.width) break;
    }
    final fill = fillBelow;
    if (fill != null) {
      final under = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(under, Paint()..color = fill);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.color != color ||
      old.fillBelow != fillBelow ||
      old.strokeWidth != strokeWidth ||
      old.amplitude != amplitude;
}

/// Row of [count] filled hearts (card mastery).
class CollectibleMasteryHearts extends StatelessWidget {
  final int count;
  final double size;
  final Color color;

  const CollectibleMasteryHearts({
    super.key,
    required this.count,
    required this.size,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Mastery $count of ${kMasteryCopyThresholds.length}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Padding(
              padding: EdgeInsets.only(right: size * 0.15),
              child: Icon(Icons.favorite, size: size, color: color),
            ),
        ],
      ),
    );
  }
}

/// Cost on a locked tile. Owned cards show nothing here: their copy count
/// sits with the status icons ([CollectibleCardStatusIcons]).
/// Set [overArt] on full-bleed tiles so the text reads on the image.
class CollectibleCardPointsLabel extends StatelessWidget {
  final CatalogCard card;
  final bool canAfford;
  final bool overArt;

  const CollectibleCardPointsLabel({
    super.key,
    required this.card,
    required this.canAfford,
    this.overArt = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (card.isAcquired) return const SizedBox.shrink();
    final color = canAfford ? scheme.primary : scheme.error;
    return Text(
      collectibleCardPointsText(card),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
        fontSize: 9,
        shadows: overArt
            ? const [
                Shadow(
                  color: Colors.black54,
                  blurRadius: 6,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
      ),
    );
  }
}

/// Tiny trading-card silhouette (catalog ratio) with the copy count inside.
class _CopyCardMark extends StatelessWidget {
  final int count;
  final Color color;
  final List<Shadow>? shadows;

  const _CopyCardMark({required this.count, required this.color, this.shadows});

  // Sized to sit beside the 13px category icon.
  static const double _width = 10;

  @override
  Widget build(BuildContext context) {
    final height = _width / CollectibleCardLayout.aspectRatio;
    return Container(
      width: _width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(1.5),
        border: Border.all(color: color, width: 1),
        boxShadow: shadows == null
            ? null
            : [
                for (final s in shadows!)
                  BoxShadow(color: s.color, blurRadius: s.blurRadius),
              ],
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: count >= 10 ? 5.5 : 6.5,
          fontWeight: FontWeight.w800,
          height: 1,
          shadows: shadows,
        ),
      ),
    );
  }
}

/// Category / lock / bookmark cluster shared by hub tiles.
class CollectibleCardStatusIcons extends StatelessWidget {
  final CatalogCard card;
  final bool revealed;

  /// Drawn straight on a picture: white with a soft shadow so the icons
  /// read on any image, without a background pill.
  final bool onImage;

  /// When set, locked cards lead the row with their points cost (red when
  /// [canAfford] is false). Null hides the cost.
  final bool? canAfford;

  const CollectibleCardStatusIcons({
    super.key,
    required this.card,
    required this.revealed,
    this.onImage = false,
    this.canAfford,
  });

  static const _imageShadows = [Shadow(color: Colors.black54, blurRadius: 4)];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shadows = onImage ? _imageShadows : null;
    Color tone(double alpha) =>
        onImage ? Colors.white : scheme.onSurface.withValues(alpha: alpha);
    final icons = <Widget>[
      if (!card.isAcquired && canAfford != null)
        CollectibleCardPointsLabel(
          card: card,
          canAfford: canAfford!,
          overArt: onImage,
        ),
      if (revealed)
        Icon(
          collectibleCategoryIcon(card.category),
          size: 13,
          color: tone(0.45),
          shadows: shadows,
        ),
      if (!card.isAcquired)
        Icon(Icons.lock_outline, size: 12, color: tone(0.35), shadows: shadows),
      if (card.isBookmarked)
        Icon(
          Icons.bookmark,
          size: 12,
          color: onImage ? Colors.white : scheme.primary,
          shadows: shadows,
        ),
      if (card.isAcquired)
        _CopyCardMark(
          count: card.acquisitionCount < 1 ? 1 : card.acquisitionCount,
          color: tone(0.6),
          shadows: shadows,
        ),
    ];
    if (icons.isEmpty) return const SizedBox.shrink();

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < icons.length; i++) ...[
          if (i > 0) const SizedBox(width: AppUiSizes.xs),
          icons[i],
        ],
      ],
    );
  }
}

/// Modal description body: `;` in catalog copy becomes a new paragraph
/// with a blank line between blocks.
class CollectibleDescriptionText extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const CollectibleDescriptionText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final paragraphs = collectibleDescriptionParagraphs(text);
    if (paragraphs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < paragraphs.length; i++) ...[
          if (i > 0) const SizedBox(height: AppUiSizes.md),
          Text(paragraphs[i], style: style),
        ],
      ],
    );
  }
}
