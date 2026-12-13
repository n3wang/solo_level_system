import 'dart:math';

import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_chrome.dart';

/// Opens a picture as a full-bleed trading card, like the collectible detail
/// dialog: the image first, tap to flip to [description] (scrollable), tap
/// again to go back. For pictures that are not catalog cards (book pages).
Future<void> showImageCardDialog({
  required BuildContext context,
  required String imageAsset,
  required String title,
  String? subtitle,
  required String description,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (context) => ImageCardDialog(
      imageAsset: imageAsset,
      title: title,
      subtitle: subtitle,
      description: description,
    ),
  );
}

class ImageCardDialog extends StatefulWidget {
  final String imageAsset;
  final String title;
  final String? subtitle;
  final String description;

  const ImageCardDialog({
    super.key,
    required this.imageAsset,
    required this.title,
    this.subtitle,
    required this.description,
  });

  @override
  State<ImageCardDialog> createState() => _ImageCardDialogState();
}

class _ImageCardDialogState extends State<ImageCardDialog> {
  bool _showDescription = false;

  /// Same sizing as the collectible detail card: as wide as the screen allows
  /// while the whole card still fits vertically.
  Size _cardSize(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenW = media.size.width;
    final screenH = media.size.height;
    final side = max(
      CollectibleCardLayout.detailCardMinMargin,
      screenW * (1 - CollectibleCardLayout.detailCardWidthFraction) / 2,
    );
    final maxWidth = (screenW - media.padding.horizontal - side * 4)
        .clamp(176.0, screenW)
        .toDouble();
    final maxHeight = (screenH - media.padding.vertical - AppUiSizes.md * 2)
        .clamp(176.0 / CollectibleCardLayout.modalAspectRatio, screenH)
        .toDouble();
    final width = min(
      maxWidth,
      maxHeight * CollectibleCardLayout.modalAspectRatio,
    ).toDouble();
    return Size(width, width / CollectibleCardLayout.modalAspectRatio);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = _cardSize(context);
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final horizontalInset = max(
      CollectibleCardLayout.detailCardMinMargin,
      (screen.width - size.width) / 2,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.fromLTRB(
        horizontalInset,
        padding.top + AppUiSizes.sm,
        horizontalInset,
        padding.bottom + AppUiSizes.sm,
      ),
      child: Material(
        color: Colors.white,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppUiSizes.modalRadius),
          side: BorderSide(
            color: scheme.onSurface.withValues(alpha: 0.85),
            width: AppUiSizes.mediumBorderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: InkWell(
            onTap: () => setState(() => _showDescription = !_showDescription),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  widget.imageAsset,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.menu_book_outlined,
                    size: 64,
                    color: scheme.primary,
                  ),
                ),
                if (_showDescription)
                  _buildDescription(context)
                else
                  Positioned(
                    left: AppUiSizes.md,
                    right: AppUiSizes.md,
                    bottom: AppUiSizes.md,
                    child: Wrap(
                      spacing: AppUiSizes.xs,
                      runSpacing: AppUiSizes.xs,
                      children: [
                        CollectibleCardTitlePill(widget.title),
                        if (widget.subtitle?.isNotEmpty == true)
                          CollectibleCardTitlePill(
                            widget.subtitle!,
                            emphasis: true,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDescription(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Positioned.fill(
      child: Padding(
        padding: const EdgeInsets.all(AppUiSizes.md),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppUiSizes.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (widget.subtitle?.isNotEmpty == true)
                  Text(
                    widget.subtitle!,
                    style: textTheme.labelSmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.75),
                    ),
                  ),
                const SizedBox(height: AppUiSizes.sm),
                Expanded(
                  child: SingleChildScrollView(
                    child: Text(
                      widget.description,
                      style: textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
