import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_tile.dart';

/// Compact trading-card preview (journal lines, week heatmap photos).
class CollectibleCardMini extends StatelessWidget {
  final CatalogCard card;
  final double width;
  final VoidCallback? onTap;
  final String? overrideLocalImagePath;
  final bool artOnly;
  final bool forceRevealContents;

  const CollectibleCardMini({
    super.key,
    required this.card,
    this.width = 48,
    this.onTap,
    this.overrideLocalImagePath,
    this.artOnly = false,
    this.forceRevealContents = true,
  });

  @override
  Widget build(BuildContext context) {
    final height = width / CollectibleCardLayout.aspectRatio;
    const sourceWidth = 96.0;
    final sourceHeight = sourceWidth / CollectibleCardLayout.aspectRatio;
    return SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: sourceWidth,
          height: sourceHeight,
          child: Material(
            elevation: 2,
            shadowColor: Colors.black45,
            borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
            clipBehavior: Clip.antiAlias,
            child: CollectibleCardTile(
              card: card,
              onTap: onTap,
              overrideLocalImagePath: overrideLocalImagePath,
              forceRevealContents: forceRevealContents,
              artOnly: artOnly,
            ),
          ),
        ),
      ),
    );
  }
}
