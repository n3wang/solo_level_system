import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/utils/journal_service.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('journal_test');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(29)) {
      Hive.registerAdapter(JournalEntryModelAdapter());
    }
    await Hive.openBox('app_init_flags');
    await JournalService.ensureBox();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Box<JournalEntryModel> box() => Hive.box<JournalEntryModel>(JournalService.boxName);

  test('opening the journal shows a quote without recording it', () async {
    final today = JournalService.dayOnly(DateTime.now());
    final quote = await JournalService.ensureDailyQuote(day: today);
    expect(quote, isNotNull);
    expect(box().values, isEmpty);
    expect(JournalService.daysWithEntries(includeToday: false), isEmpty);
  });

  test('writing text registers the pending quote once', () async {
    final today = JournalService.dayOnly(DateTime.now());
    final pending = await JournalService.ensureDailyQuote(day: today);
    await JournalService.addText(text: 'first');
    await JournalService.addText(text: 'second');

    final quotes = box().values.where((e) => e.isQuote).toList();
    expect(quotes, hasLength(1));
    expect(quotes.single.text, pending!.text);
    expect(box().values.where((e) => e.isText), hasLength(2));
  });

  test('past days without a registered quote show none', () async {
    final yesterday = JournalService.dayOnly(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    expect(await JournalService.ensureDailyQuote(day: yesterday), isNull);
  });

  test('Solo is the default; Friends stamps new entries and queues them', () async {
    final solo = await JournalService.addText(text: 'private');
    expect(JournalService.isSharedWithFriends(solo), isFalse);

    await JournalService.setFriendsVisibilityEnabled(true);
    final shared = await JournalService.addText(text: 'for friends');
    expect(JournalService.isSharedWithFriends(shared), isTrue);
    // Offline / signed out: saved locally, not published, waiting in outbox.
    expect(JournalService.isPublished(shared), isFalse);
    expect(Hive.box('journalShare_outbox').get(shared.id), {'op': 'publish'});
  });
}
