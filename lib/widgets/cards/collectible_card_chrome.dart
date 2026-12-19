import 'package:flutter/material.dart';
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
  });

  static const Color background = Color(0xFF121212);

  @override
  Widget build(BuildContext context) {
    final hearts = collectibleMasteryHearts(card);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        border: Border(
          top: BorderSide(
            color: collectibleTypeAccent(card),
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
                  Text(
                    card.title,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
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
  }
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
