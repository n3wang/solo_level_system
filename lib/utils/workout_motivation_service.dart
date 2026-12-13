import 'dart:math';

import 'package:hive/hive.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/utils/book_quote_service.dart';

class WorkoutQuoteVm {
  final String itemId;
  final String quote;
  final String author;
  final String aboutAuthor;
  final int? imageIndex;

  /// Bundled image shown instead of [imageIndex] (book page miniatures).
  final String? imageAsset;

  /// Longer source text behind [quote] (the whole book page).
  final String? fullText;

  const WorkoutQuoteVm({
    required this.itemId,
    required this.quote,
    required this.author,
    required this.aboutAuthor,
    this.imageIndex,
    this.imageAsset,
    this.fullText,
  });
}

class WorkoutMotivationService {
  WorkoutMotivationService._();

  static final Random _random = Random();

  static const WorkoutQuoteVm fallbackQuote = WorkoutQuoteVm(
    itemId: 'fallback_quote',
    quote:
        'You have power over your mind—not outside events. Realize this, and you will find strength.',
    author: 'Marcus Aurelius',
    aboutAuthor: '',
    imageIndex: null,
  );

  /// Share of daily quotes drawn from book pages when both pools have quotes.
  static const double bookQuoteShare = 0.5;

  /// Daily quote: an acquired card quote or a book page (see
  /// [BookQuoteService]; call its `ensureLoaded` first or no book page can
  /// be picked).
  static WorkoutQuoteVm? randomDailyQuote({
    String? excludeQuote,
    String? excludeItemId,
  }) {
    final acquired = randomAcquiredQuote(
      excludeQuote: excludeQuote,
      excludeItemId: excludeItemId,
    );
    final book = BookQuoteService.random(excludeId: excludeItemId);
    if (book == null) return acquired;
    if (acquired == null || _random.nextDouble() < bookQuoteShare) {
      return fromBookQuote(book);
    }
    return acquired;
  }

  static WorkoutQuoteVm fromBookQuote(BookQuote q) {
    return WorkoutQuoteVm(
      itemId: q.id,
      quote: q.quote,
      author: '${BookQuoteService.shortBookTitle} · ${q.title}',
      aboutAuthor: '${q.chapter} · page ${q.bookPage}',
      imageAsset: q.thumbAsset,
      fullText: q.text,
    );
  }

  static WorkoutQuoteVm? randomAcquiredQuote({
    String? excludeQuote,
    String? excludeItemId,
  }) {
    if (!Hive.isBoxOpen('motivationItems')) return null;
    final box = Hive.box<CardModel>('motivationItems');

    final quotePool = <WorkoutQuoteVm>[];
    for (final item in box.values) {
      if (item.type != 'phy' || !item.hasAnyAcquisition) continue;
      final quotes = _quoteOptions(item);
      for (final quote in quotes) {
        quotePool.add(
          WorkoutQuoteVm(
            itemId: item.id,
            quote: quote,
            author: item.quotePerson?.trim().isNotEmpty == true
                ? item.quotePerson!.trim()
                : item.title,
            aboutAuthor: item.description,
            imageIndex: item.imageIndex,
          ),
        );
      }
    }

    if (quotePool.isEmpty) return null;

    final filtered = quotePool.where((entry) {
      final sameQuote = excludeQuote != null && entry.quote == excludeQuote;
      final sameItem = excludeItemId != null && entry.itemId == excludeItemId;
      return !(sameQuote && sameItem);
    }).toList();

    final source = filtered.isEmpty ? quotePool : filtered;
    return source[_random.nextInt(source.length)];
  }

  static List<String> _quoteOptions(CardModel item) {
    final quotes = <String>[];
    final metadataQuotes = item.metadata['quotes'];
    if (metadataQuotes is List) {
      for (final quote in metadataQuotes) {
        final text = quote?.toString().trim() ?? '';
        if (text.isNotEmpty) quotes.add(text);
      }
    }
    final quoteText = item.quoteText?.trim() ?? '';
    if (quoteText.isNotEmpty) {
      quotes.addAll(
        quoteText.split(';').map((q) => q.trim()).where((q) => q.isNotEmpty),
      );
    }
    return quotes.toSet().toList();
  }
}
