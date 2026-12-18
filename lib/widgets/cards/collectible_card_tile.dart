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

    return InkWell(
      borderRadius: radius,
      onTap: onTap,
      child: fullBleed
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
            ),
    );
  }

  /// Picture runs edge to edge from the top of the card; title and footer
  /// sit below it, status icons float over the art's top-right corner.
  Widget _buildTopArtFace(
    BuildContext context, {
    required ColorScheme scheme,
    required BorderRadius radius,
    required bool canAfford,
  }) {
    // Programs (timed footers) use the square face; only cost remains here.
    final showFooter = !card.isAcquired;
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
        side: BorderSide(color: scheme.outline.withValues(alpha: 0.6)),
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
                  ),
                ),
              ],
            ),
          ),
          // Remaining 1/4: title (and cost on locked cards) on one row.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppUiSizes.xs,
                vertical: AppUiSizes.xxs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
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
                  if (showFooter) ...[
                    const SizedBox(width: AppUiSizes.xxs),
                    CollectibleCardPointsLabel(
                      card: card,
                      canAfford: canAfford,
                    ),
                  ],
                ],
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
    // Owned cards have no cost to show; skip the empty footer row so the
    // title gets the space.
    final showDuration = card.isProgram && card.durationSeconds > 0;
    final showFooter = showDuration || !card.isAcquired;
    return Container(
      padding: const EdgeInsets.all(AppUiSizes.xs),
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: scheme.outline.withValues(alpha: 0.6)),
        color: scheme.surface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: CollectibleCardStatusIcons(card: card, revealed: revealed),
          ),
          Expanded(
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
          if (showFooter) ...[
            const SizedBox(height: AppUiSizes.xxs),
            Row(
              children: [
                if (showDuration) ...[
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
                const Spacer(),
                CollectibleCardPointsLabel(card: card, canAfford: canAfford),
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
        side: BorderSide(color: scheme.outline.withValues(alpha: 0.6)),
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
                  const SizedBox(width: AppUiSizes.xs),
                  CollectibleCardPointsLabel(
                    card: card,
                    canAfford: canAfford,
                    overArt: true,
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
