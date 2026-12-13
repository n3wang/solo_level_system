import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/sync/sync_change_tracker.dart';
import 'package:solo_level_system/sync/sync_hash.dart';

void main() {
  late DateTime now;
  late SyncChangeTracker tracker;

  setUp(() {
    now = DateTime.utc(2026, 12, 11, 10);
    tracker = SyncChangeTracker(MemorySyncMetaStore(), clock: () => now);
  });

  Future<SyncObservation> observe(
    Map<String, dynamic> data, {
    SyncGranularity granularity = SyncGranularity.record,
    DateTime? firstSeenAt,
    String id = 'r1',
  }) =>
      tracker.observe(
        collection: 'things',
        id: id,
        data: data,
        granularity: granularity,
        firstSeenAt: firstSeenAt,
      );

  test('hash ignores map key order', () {
    expect(
      SyncHash.of({'a': 1, 'b': {'x': 1, 'y': 2}}),
      SyncHash.of({'b': {'y': 2, 'x': 1}, 'a': 1}),
    );
    expect(SyncHash.of({'a': 1}), isNot(SyncHash.of({'a': 2})));
  });

  test('new record is dirty and uses its first-seen stamp', () async {
    final first = await observe({'v': 1}, firstSeenAt: DateTime.utc(2026, 1, 1));
    expect(first.dirty, isTrue);
    expect(first.payload['updatedAt'], '2026-01-01T00:00:00.000Z');
  });

  test('acknowledged and unchanged record is clean and keeps its stamp', () async {
    final first = await observe({'v': 1}, firstSeenAt: DateTime.utc(2026, 1, 1));
    await tracker.markAcked('things', 'r1', first.hash);
    now = now.add(const Duration(hours: 5));

    final again = await observe({'v': 1});

    expect(again.dirty, isFalse);
    expect(again.payload['updatedAt'], '2026-01-01T00:00:00.000Z');
  });

  test('local change gets a fresh stamp and becomes dirty', () async {
    final first = await observe({'v': 1}, firstSeenAt: DateTime.utc(2026, 1, 1));
    await tracker.markAcked('things', 'r1', first.hash);
    now = DateTime.utc(2026, 12, 11, 12);

    final changed = await observe({'v': 2});

    expect(changed.dirty, isTrue);
    expect(changed.payload['updatedAt'], '2026-12-11T12:00:00.000Z');
  });

  test('field-level: only the edited field gets a new stamp', () async {
    final epoch = DateTime.utc(1970);
    final first = await observe(
      {'theme': 'dark', 'minutes': 25},
      granularity: SyncGranularity.field,
      firstSeenAt: epoch,
    );
    await tracker.markAcked('things', 'r1', first.hash);
    now = DateTime.utc(2026, 12, 11, 12);

    final changed = await observe(
      {'theme': 'light', 'minutes': 25},
      granularity: SyncGranularity.field,
    );

    final stamps = changed.payload['fieldUpdatedAt'] as Map;
    expect(stamps['theme'], '2026-12-11T12:00:00.000Z');
    expect(stamps['minutes'], '1970-01-01T00:00:00.000Z');
  });

  test('edit during an in-flight sync stays dirty after the ack', () async {
    final sent = await observe({'v': 1});
    final edited = await observe({'v': 2}); // user edits before the response

    await tracker.markAcked('things', 'r1', sent.hash);

    final next = await observe({'v': 2});
    expect(next.dirty, isTrue);
    expect(next.hash, edited.hash);
  });

  test('accepted remote version is clean and carries the server stamps', () async {
    await tracker.acceptRemote(
      collection: 'things',
      id: 'r1',
      localData: {'theme': 'dark', 'minutes': 50},
      remote: {
        'updatedAt': '2026-12-10T08:00:00.000Z',
        'fieldUpdatedAt': {'minutes': '2026-12-10T08:00:00.000Z'},
      },
      granularity: SyncGranularity.field,
    );

    final observed = await observe(
      {'theme': 'dark', 'minutes': 50},
      granularity: SyncGranularity.field,
    );

    expect(observed.dirty, isFalse);
    expect(observed.payload['updatedAt'], '2026-12-10T08:00:00.000Z');
    expect((observed.payload['fieldUpdatedAt'] as Map)['minutes'],
        '2026-12-10T08:00:00.000Z');
  });

  test('changedSinceObserved spots edits made after the batch was built', () async {
    await observe({'v': 1});
    expect(tracker.changedSinceObserved('things', 'r1', {'v': 1}), isFalse);
    expect(tracker.changedSinceObserved('things', 'r1', {'v': 2}), isTrue);
    expect(tracker.changedSinceObserved('things', 'unknown', {'v': 2}), isFalse);
  });

  test('resetAck makes an acknowledged record dirty again', () async {
    final first = await observe({'v': 1});
    await tracker.markAcked('things', 'r1', first.hash);

    await tracker.resetAck('things', 'r1');

    expect((await observe({'v': 1})).dirty, isTrue);
  });

  test('stamps never leak into the content hash', () async {
    final a = await observe({'v': 1});
    final b = await observe({'v': 1, 'updatedAt': 'x', 'fieldUpdatedAt': {}});
    expect(a.hash, b.hash);
  });
}
