import 'package:flutter/material.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_art.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_chrome.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_meta.dart';

/// Standard grid / overview tile. Category is an icon; card-type icons are
/// omitted so the art can read as the card face.
/// Share of the art area an exercise sprite fills on a grid tile.
const double exerciseSpriteScale = 0.7;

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
    final hasPicture = collectibleHasPicture(
      card,
      overrideLocalImagePath: overrideLocalImagePath,
    );
    final radius = BorderRadius.circular(AppUiSizes.radiusMd);
    // Locked cards get a dashed outline instead of the solid one.
    final locked = !card.isAcquired && !artOnly;

    final face = artOnly && revealed && hasPicture
        ? _buildArtOnlyFace(scheme: scheme, radius: radius)
        : _buildCardFace(
            context,
            scheme: scheme,
            radius: radius,
            revealed: revealed,
            hasPicture: hasPicture,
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

  /// One design for every card: picture (or centred icon art) on top, black
  /// [CollectibleCardNameplate] with title + mastery hearts below, status
  /// icons over the picture's top-right corner.
  Widget _buildCardFace(
    BuildContext context, {
    required ColorScheme scheme,
    required BorderRadius radius,
    required bool revealed,
    required bool hasPicture,
    required bool canAfford,
  }) {
    final showPicture = revealed && hasPicture && !card.isProgram;
    final fit = collectiblePictureFit(
      card,
      overrideLocalImagePath: overrideLocalImagePath,
    );
    // Photos and page scans cover the whole card under the nameplate; icon
    // sprites (drawn on white) stay whole above it. White status icons only
    // read on a covering picture.
    final coverFull = showPicture && fit == BoxFit.cover;
    final iconsOnImage = coverFull;
    final showDuration = card.isProgram && card.durationSeconds > 0;

    final Widget art;
    if (showPicture) {
      final picture = CollectibleCardArt(
        card: card,
        expand: true,
        fit: fit,
        alignment: Alignment.topCenter,
        applyRotation: !CollectibleCardLayout.isFullBleedAsset(card.imageAsset),
        overrideLocalImagePath: overrideLocalImagePath,
      );
      // Exercise sprites read too large edge to edge: draw them at 70%,
      // centred in the space above the nameplate.
      art = card.type == CardType.exercise && fit == BoxFit.contain
          ? Center(
              child: FractionallySizedBox(
                widthFactor: exerciseSpriteScale,
                heightFactor: exerciseSpriteScale,
                child: picture,
              ),
            )
          : picture;
    } else if (!revealed) {
      // Hidden (unrevealed) cards leave the face empty — no "?" art.
      art = const SizedBox.shrink();
    } else {
      art = Padding(
        padding: const EdgeInsets.only(top: 16, bottom: AppUiSizes.xxs),
        child: LayoutBuilder(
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
      );
    }

    return Material(
      // Not-yet-owned cards sit on a muted grey instead of bright white.
      color: card.isAcquired ? scheme.surface : scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: _outline(scheme),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final plateHeight = CollectibleCardLayout.nameplateHeight(
            constraints.maxHeight,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                bottom: coverFull ? 0 : plateHeight,
                child: art,
              ),
              Positioned(
                top: AppUiSizes.xs,
                right: AppUiSizes.xs,
                child: CollectibleCardStatusIcons(
                  card: card,
                  revealed: revealed,
                  onImage: iconsOnImage,
                  canAfford: canAfford,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: plateHeight,
                child: CollectibleCardNameplate(
                  card: card,
                  footer: [
                    if (showDuration)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.timer_outlined,
                              size: 7,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              card.formattedDuration,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w600,
                                fontSize: 7,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Photo / heatmap previews: picture fills the whole face, no chrome.
  Widget _buildArtOnlyFace({
    required ColorScheme scheme,
    required BorderRadius radius,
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
      child: CollectibleCardArt(
        card: card,
        expand: true,
        overrideLocalImagePath: overrideLocalImagePath,
      ),
    );
  }
}

/// Dashed rounded-rectangle outline for locked (not yet acquired) cards.
class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  static const double strokeWidth = 1;
  static const double dash = 4;
  static const double gap = 3;

  const _DashedRRectPainter({required this.color, required this.radius});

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
      old.color != color || old.radius != radius;
}
