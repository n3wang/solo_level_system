import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_art.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_chrome.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_meta.dart';

/// Standard grid / overview tile. Category is an icon; card-type icons are
/// omitted so the art can read as the card face.
class CollectibleCardTile extends StatelessWidget {
  final CatalogCard card;
  final VoidCallback? onTap;
  final int? availablePoints;
  final String? overrideLocalImagePath;

  /// Always show real art (e.g. create-reward preview).
  final bool forceRevealContents;

  /// Photo / heatmap previews: fill the face and hide title, points, icons.
  final bool artOnly;

  const CollectibleCardTile({
    super.key,
    required this.card,
    this.onTap,
    this.availablePoints,
    this.overrideLocalImagePath,
    this.forceRevealContents = false,
    this.artOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canAfford = availablePoints == null
        ? true
        : availablePoints! >= card.pointsCost;
    final revealed = forceRevealContents || revealCollectibleContents(card);
    final localPath = overrideLocalImagePath ?? card.localImagePath;
    final hasPaintedArt =
        (localPath != null && localPath.isNotEmpty) ||
        (card.imageAsset != null && card.imageAsset!.isNotEmpty) ||
        (card.imageIndex != null && card.imageIndex! > 0);
    final fullBleed =
        revealed &&
        (CollectibleCardLayout.isFullBleedAsset(card.imageAsset) ||
            (artOnly && hasPaintedArt));
    final radius = BorderRadius.circular(AppUiSizes.radiusMd);
    // Locked cards get a dashed outline instead of the solid one.
    final locked = !card.isAcquired && !artOnly;

    final face = fullBleed
        ? _buildFullBleedFace(
            context,
            scheme: scheme,
            radius: radius,
            revealed: revealed,
            canAfford: canAfford,
          )
        : (revealed && hasPaintedArt && !card.isProgram)
        ? _buildTopArtFace(
            context,
            scheme: scheme,
            radius: radius,
            canAfford: canAfford,
          )
        : _buildSquareFace(
            context,
            scheme: scheme,
            radius: radius,
            revealed: revealed,
            canAfford: canAfford,
          );

    return InkWell(
      borderRadius: radius,
      onTap: onTap,
      child: locked
          ? CustomPaint(
              foregroundPainter: _DashedRRectPainter(
                color: scheme.outline.withValues(alpha: 0.7),
                radius: AppUiSizes.radiusMd,
              ),
              child: face,
            )
          : face,
    );
  }

  /// Solid outline for owned cards; none when locked (dashed is painted on
  /// top instead).
  BorderSide _outline(ColorScheme scheme) => card.isAcquired || artOnly
      ? BorderSide(color: scheme.outline.withValues(alpha: 0.6))
      : BorderSide.none;

  /// Picture runs edge to edge from the top of the card; title and footer
  /// sit below it, status icons float over the art's top-right corner.
  Widget _buildTopArtFace(
    BuildContext context, {
    required ColorScheme scheme,
    required BorderRadius radius,
    required bool canAfford,
  }) {
    final localPath = overrideLocalImagePath ?? card.localImagePath;
    final hasLocal = localPath != null && localPath.isNotEmpty;
    // Only catalog icon sprites (drawn on white) are shown whole; photos,
    // album covers (PNG included) and GIFs crop to fill from the top edge.
    final fit =
        !hasLocal &&
            (CollectibleCardLayout.isIconAsset(card.imageAsset) ||
                (card.imageIndex != null && card.imageIndex! > 0))
        ? BoxFit.contain
        : BoxFit.cover;

    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: _outline(scheme),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Same ratio on every tile: art is 3/4 of the card's height.
          AspectRatio(
            aspectRatio: CollectibleCardLayout.tileArtAspectRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CollectibleCardArt(
                  card: card,
                  expand: true,
                  fit: fit,
                  overrideLocalImagePath: overrideLocalImagePath,
                ),
                Positioned(
                  top: AppUiSizes.xs,
                  right: AppUiSizes.xs,
                  child: CollectibleCardStatusIcons(
                    card: card,
                    revealed: true,
                    onImage: true,
                    canAfford: canAfford,
                  ),
                ),
              ],
            ),
          ),
          // Remaining 1/4: title.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppUiSizes.xs,
                vertical: AppUiSizes.xxs,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  card.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: CollectibleCardLayout.tileTitleFontSize,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSquareFace(
    BuildContext context, {
    required ColorScheme scheme,
    required BorderRadius radius,
    required bool revealed,
    required bool canAfford,
  }) {
    // Cost sits with the top-right icons; the footer is only the timer.
    final showDuration = card.isProgram && card.durationSeconds > 0;
    final outline = _outline(scheme);
    return Container(
      padding: const EdgeInsets.all(AppUiSizes.xs),
      decoration: BoxDecoration(
        borderRadius: radius,
        border: outline == BorderSide.none
            ? null
            : Border.fromBorderSide(outline),
        color: scheme.surface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: CollectibleCardStatusIcons(
              card: card,
              revealed: revealed,
              canAfford: canAfford,
            ),
          ),
          Expanded(
            // Hidden (unrevealed) cards leave the face empty — no "?" art.
            child: !revealed
                ? const SizedBox.shrink()
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final artSize = CollectibleCardLayout.artSizeForWidth(
                        constraints.maxWidth,
                        maxHeight: constraints.maxHeight,
                      );
                      return Center(
                        child: CollectibleCardArt(
                          card: card,
                          size: artSize,
                          overrideLocalImagePath: overrideLocalImagePath,
                          revealContents: revealed,
                        ),
                      );
                    },
                  ),
          ),
          Text(
            card.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: CollectibleCardLayout.tileTitleFontSize,
              height: 1.15,
            ),
          ),
          if (showDuration) ...[
            const SizedBox(height: AppUiSizes.xxs),
            Row(
              children: [
                Icon(
                  Icons.timer_outlined,
                  size: 10,
                  color: scheme.onSurface.withValues(alpha: 0.6),
                ),
                const SizedBox(width: 2),
                Text(
                  card.formattedDuration,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.6),
                    fontWeight: FontWeight.w600,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFullBleedFace(
    BuildContext context, {
    required ColorScheme scheme,
    required BorderRadius radius,
    required bool revealed,
    required bool canAfford,
  }) {
    return Material(
      color: CollectibleCardLayout.isPngAsset(card.imageAsset)
          ? Colors.white
          : Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: _outline(scheme),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CollectibleCardArt(
            card: card,
            expand: true,
            overrideLocalImagePath: overrideLocalImagePath,
            revealContents: revealed,
          ),
          if (!artOnly) ...[
            Positioned(
              top: AppUiSizes.xs,
              right: AppUiSizes.xs,
              child: CollectibleCardStatusIcons(
                card: card,
                revealed: revealed,
                onImage: true,
                canAfford: canAfford,
              ),
            ),
            Positioned(
              left: AppUiSizes.xs,
              right: AppUiSizes.xs,
              bottom: AppUiSizes.xs,
              child: Row(
                children: [
                  Flexible(
                    child: CollectibleCardTitlePill(
                      card.title,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: CollectibleCardLayout.tileTitleFontSize,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dashed rounded-rectangle outline for locked (not yet acquired) cards.
class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;
  final double dash;
  final double gap;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1,
    this.dash = 4,
    this.gap = 3,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.strokeWidth != strokeWidth ||
      old.dash != dash ||
      old.gap != gap;
}
