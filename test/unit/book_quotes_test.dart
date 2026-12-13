import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/utils/book_quote_service.dart';
import 'package:solo_level_system/utils/workout_motivation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled book quotes load and every miniature exists', () async {
    final quotes = await BookQuoteService.ensureLoaded();
    expect(quotes, isNotEmpty);

    final ids = <String>{};
    for (final q in quotes) {
      expect(ids.add(q.id), isTrue, reason: 'duplicate id ${q.id}');
      expect(q.quote.trim(), isNotEmpty, reason: q.id);
      expect(q.text.length, greaterThanOrEqualTo(q.quote.length ~/ 2));
      expect(q.title, isNotEmpty, reason: q.id);
      expect(q.frame, greaterThanOrEqualTo(0), reason: q.id);
      expect(
        File(q.thumbAsset).existsSync(),
        isTrue,
        reason: 'missing miniature ${q.thumbAsset}',
      );
    }
  });

  test(
    'book quote becomes a daily quote with miniature and full text',
    () async {
      await BookQuoteService.ensureLoaded();
      final q = BookQuoteService.random()!;
      final vm = WorkoutMotivationService.fromBookQuote(q);
      expect(vm.itemId, q.id);
      expect(vm.imageAsset, q.thumbAsset);
      expect(vm.fullText, q.text);
      expect(vm.author, contains(q.title));
      expect(vm.aboutAuthor, contains('page ${q.bookPage}'));
    },
  );

  test('random skips the excluded page when others exist', () async {
    final quotes = await BookQuoteService.ensureLoaded();
    final excluded = quotes.first.id;
    for (var i = 0; i < 50; i++) {
      expect(BookQuoteService.random(excludeId: excluded)!.id, isNot(excluded));
    }
  });
}
