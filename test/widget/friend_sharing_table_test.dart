import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/services/friend_service.dart';
import 'package:solo_level_system/widgets/friends/friend_sharing_table.dart';

/// In-memory FriendService: records calls, optionally fails them.
class _FakeFriendService extends FriendService {
  _FakeFriendService(this.friends, {this.inviteCode = 'ABCD12'});

  final List<Map<String, dynamic>> friends;
  final String inviteCode;
  final List<(String?, Map<String, bool>)> updates = [];
  bool fail = false;

  @override
  Future<List<Map<String, dynamic>>> fetchMine() async => friends;

  @override
  Future<FriendInvite?> fetchInvite() async => FriendInvite(code: inviteCode);

  @override
  Future<bool> updateSharingFields(String friendUserId, Map<String, bool> changes) async {
    updates.add((friendUserId, changes));
    return !fail;
  }

  @override
  Future<bool> updateSharingForAll(Map<String, bool> changes, {List<String>? friendUserIds}) async {
    updates.add((null, changes));
    return !fail;
  }
}

void main() {
  Map<String, dynamic> friend(
    String id,
    String name, {
    bool focus = true,
    bool journal = true,
    bool projects = true,
  }) =>
      {
        'userId': id,
        'displayName': name,
        'mySharing': {
          'shareFocusSessions': focus,
          'shareWorkoutSessions': true,
          'shareJournal': journal,
          'shareProjectNames': projects,
        },
      };

  Future<void> pump(WidgetTester tester, FriendService service) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: FriendSharingTable(service: service)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  // Columns in FriendShareColumn.all order. Checkboxes: one header row
  // ("all friends", row 0) then one row per friend.
  const focus = 0, projects = 2, journal = 3;
  final columns = FriendShareColumn.all.length;
  int cell(int row, int column) => row * columns + column;
  Finder checkbox(int index) => find.byType(Checkbox).at(index);
  bool? valueOf(WidgetTester tester, int index) =>
      tester.widget<Checkbox>(checkbox(index)).value;

  testWidgets('one row per friend, sorted, with current sharing', (tester) async {
    await pump(tester, _FakeFriendService([
      friend('b', 'Bea', journal: false),
      friend('a', 'Al'),
    ]));

    expect(find.text('Al'), findsOneWidget);
    expect(find.text('Bea'), findsOneWidget);
    expect(valueOf(tester, cell(1, journal)), isTrue, reason: 'Al shares journal');
    expect(valueOf(tester, cell(2, journal)), isFalse, reason: 'Bea does not');
    expect(valueOf(tester, cell(0, journal)), isNull, reason: 'journal header is mixed');
    expect(valueOf(tester, cell(0, focus)), isTrue, reason: 'everyone shares focus');
  });

  testWidgets('toggling a cell saves only that field for that friend', (tester) async {
    final service = _FakeFriendService([friend('a', 'Al')]);
    await pump(tester, service);

    await tester.tap(checkbox(cell(1, focus)));
    await tester.pumpAndSettle();

    expect(service.updates.single.$1, 'a');
    expect(service.updates.single.$2, {'shareFocusSessions': false});
    expect(valueOf(tester, cell(1, focus)), isFalse);
  });

  testWidgets('header checkbox turns a mixed column on for everyone in one call', (tester) async {
    final service = _FakeFriendService([
      friend('a', 'Al', focus: false),
      friend('b', 'Bea'),
    ]);
    await pump(tester, service);

    await tester.tap(checkbox(cell(0, focus)));
    await tester.pumpAndSettle();

    expect(service.updates.single.$1, isNull, reason: 'bulk update');
    expect(service.updates.single.$2, {'shareFocusSessions': true});
    expect(valueOf(tester, cell(1, focus)), isTrue);
    expect(valueOf(tester, cell(2, focus)), isTrue);
    expect(valueOf(tester, cell(0, focus)), isTrue);
  });

  testWidgets('a failed save rolls back and says so', (tester) async {
    final service = _FakeFriendService([friend('a', 'Al')])..fail = true;
    await pump(tester, service);

    await tester.tap(checkbox(cell(1, journal)));
    await tester.pump();
    await tester.pump();

    expect(valueOf(tester, cell(1, journal)), isTrue);
    expect(find.textContaining('Could not save'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a failed bulk save restores each friend\'s own value', (tester) async {
    final service = _FakeFriendService([
      friend('a', 'Al', focus: false),
      friend('b', 'Bea'),
    ])..fail = true;
    await pump(tester, service);

    await tester.tap(checkbox(cell(0, focus)));
    await tester.pump();
    await tester.pump();

    expect(valueOf(tester, cell(1, focus)), isFalse);
    expect(valueOf(tester, cell(2, focus)), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('Projects column hides project names for one friend', (tester) async {
    final service = _FakeFriendService([friend('a', 'Al'), friend('b', 'Bea', projects: false)]);
    await pump(tester, service);

    expect(find.text('Projects'), findsOneWidget);
    expect(valueOf(tester, cell(0, projects)), isNull);

    await tester.tap(checkbox(cell(1, projects)));
    await tester.pumpAndSettle();

    expect(service.updates.single.$2, {'shareProjectNames': false});
    expect(valueOf(tester, cell(0, projects)), isFalse);
  });

  testWidgets('no friends shows friend code QR and code fields', (tester) async {
    await pump(tester, _FakeFriendService([]));

    expect(find.byType(Checkbox), findsNothing);
    expect(find.textContaining('No friends yet'), findsNothing);
    expect(find.text('User code: ABCD12'), findsOneWidget);
    expect(find.text('Friend code'), findsOneWidget);
    expect(find.byIcon(Icons.copy), findsOneWidget);
  });
}
