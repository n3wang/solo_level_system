import 'package:flutter/material.dart';
import 'package:solo_level_system/config/app_environment.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/utils/card_repository.dart';

/// Icon for a card type wire string (or [CardType]).
IconData collectibleTypeIcon(String type) {
  switch (CardType.parse(type)) {
    case CardType.phy:
      return Icons.person_outline;
    case CardType.reward:
      return Icons.card_giftcard;
    case CardType.room:
      return Icons.weekend_outlined;
    case CardType.music:
      return Icons.music_note;
    case CardType.exercise:
      return Icons.fitness_center;
    case CardType.option:
      return Icons.tune;
    case CardType.route:
      return Icons.route;
    case CardType.collection:
      return Icons.diamond_outlined;
  }
}

/// Category chips as icons only (reward create / filters feel).
IconData collectibleCategoryIcon(String category) {
  switch (category.trim().toLowerCase()) {
    case 'electronics':
      return Icons.devices;
    case 'entertainment':
      return Icons.sports_esports;
    case 'food':
      return Icons.restaurant;
    case 'shopping':
      return Icons.shopping_bag_outlined;
    case 'activities':
      return Icons.directions_run;
    case 'tools':
      return Icons.build_outlined;
    case 'books':
      return Icons.menu_book_outlined;
    case 'health':
      return Icons.favorite_outline;
    case 'travel':
      return Icons.flight_takeoff;
    case 'lofi':
    case 'music':
      return Icons.music_note;
    case 'room':
      return Icons.weekend_outlined;
    default:
      return Icons.category_outlined;
  }
}

const List<String> kRewardCategories = [
  'general',
  'electronics',
  'entertainment',
  'food',
  'shopping',
  'activities',
  'tools',
  'books',
  'health',
  'travel',
];

/// Catalog type filters for Cards hub (no `all` — pick a specific type).
const List<String> kCollectibleTypeFilters = [
  'phy',
  'collection',
  'reward',
  'room',
  'music',
  'exercise',
  'option',
  'route',
];

/// Special filter value for bookmarked cards (hub + overview).
const String kCollectibleBookmarkFilter = 'bookmarked';

/// Overview acquired list may still filter with `all` inside the week window.
const List<String> kCollectibleOverviewTypeFilters = [
  'all',
  kCollectibleBookmarkFilter,
  ...kCollectibleTypeFilters,
];

/// Whether unowned catalog art/copy should be shown in full (test/demo).
///
/// Pass [forceReveal] from games / previews where the player already needs
/// to see the card face (hub still uses acquire-to-reveal).
bool revealCollectibleContents(
  CatalogCard card, {
  bool acquiredReveal = false,
  bool forceReveal = false,
}) {
  if (forceReveal || acquiredReveal) return true;
  if (AppEnvironment.revealUnacquiredCardDetails) return true;
  return card.isAcquired;
}

/// Spoiler copy for locked cards (Pokemon TCG-style acquire-to-reveal).
String collectibleAcquirePrompt(CardType type) {
  switch (type) {
    case CardType.music:
      return 'Acquire to listen.';
    case CardType.phy:
      return 'Acquire to discover.';
    case CardType.exercise:
      return 'Acquire to unlock.';
    case CardType.route:
      return 'Run it to save it.';
    case CardType.room:
    case CardType.reward:
    case CardType.collection:
    case CardType.option:
      return 'Acquire to view.';
  }
}

/// Points cost shown on a locked tile.
String collectibleCardPointsText(CatalogCard card) => '${card.pointsCost}';

/// Catalog descriptions use `;` as a paragraph break.
List<String> collectibleDescriptionParagraphs(String raw) {
  return raw
      .split(';')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
}

/// Card mastery (0–5 hearts), earned by collecting copies of the same card:
/// 1, 2, 4, 8 and 16 copies. Locked cards have none.
int collectibleMasteryHearts(CatalogCard card) {
  if (!card.isAcquired) return 0;
  final copies = card.acquisitionCount < 1 ? 1 : card.acquisitionCount;
  var hearts = 0;
  for (final threshold in kMasteryCopyThresholds) {
    if (copies >= threshold) hearts++;
  }
  return hearts;
}

/// Copies needed for each mastery heart.
const List<int> kMasteryCopyThresholds = [1, 2, 4, 8, 16];

/// Divider line between a card's picture and its nameplate, coloured by
/// card type from the active [AppColorPalette] (5 colours, so related types
/// share one). Dimmed while the card is locked.
Color collectibleTypeAccent(CatalogCard card) {
  final Color color;
  switch (card.type) {
    case CardType.music:
      color = AppColorPalette.color5;
    case CardType.room:
    case CardType.option:
      color = AppColorPalette.color3;
    case CardType.exercise:
    case CardType.route:
      color = AppColorPalette.color1;
    case CardType.reward:
      color = AppColorPalette.color4;
    case CardType.collection:
    case CardType.phy:
      color = AppColorPalette.color2;
  }
  return card.isAcquired ? color : color.withValues(alpha: 0.45);
}

/// True when the card has a bitmap picture (photo, cover, scan, sprite)
/// rather than only a type icon.
bool collectibleHasPicture(CatalogCard card, {String? overrideLocalImagePath}) {
  final local = overrideLocalImagePath ?? card.localImagePath;
  return (local != null && local.isNotEmpty) ||
      (card.imageAsset != null && card.imageAsset!.isNotEmpty) ||
      (card.imageIndex != null && card.imageIndex! > 0);
}

/// Catalog icon sprites (drawn on white) are shown whole; photos, covers and
/// scans crop to fill the picture area from the top.
BoxFit collectiblePictureFit(
  CatalogCard card, {
  String? overrideLocalImagePath,
}) {
  final local = overrideLocalImagePath ?? card.localImagePath;
  final hasLocal = local != null && local.isNotEmpty;
  return !hasLocal &&
          (CollectibleCardLayout.isIconAsset(card.imageAsset) ||
              (card.imageIndex != null && card.imageIndex! > 0))
      ? BoxFit.contain
      : BoxFit.cover;
}
