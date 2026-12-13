import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_test/hive_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/user_settings_model.dart';
import 'package:solo_level_system/services/api_client.dart';
import 'package:solo_level_system/services/auth_service.dart';
import 'package:solo_level_system/services/solo_sync_service.dart';

/// Delta sync (d005 phase 0): what goes over the wire, and what comes back.
void main() {
  late List<Map<String, dynamic>> requests;
  late Map<String, dynamic> Function(Map<String, dynamic> body) respond;
  late SoloSyncService sync;
  late Box<PomodoroModel> pomos;
  late Box<UserSettingsModel> settings;

  setUp(() async {
    await setUpTestHive();
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(PomodoroModelAdapter());
    if (!Hive.isAdapterRegistered(UserSettingsModelAdapter().typeId)) {
      Hive.registerAdapter(UserSettingsModelAdapter());
    }
    await Hive.openBox('app_init_flags');
    pomos = await Hive.openBox<PomodoroModel>('pomodoros');
    settings = await Hive.openBox<UserSettingsModel>('userSettings');
    await settings.put('settings', UserSettingsModel());

    requests = [];
    var version = 0;
    respond = (_) => {
          'exists': true,
          'version': '${++version}',
          'payloadKind': 'delta',
          'payload': <String, dynamic>{},
        };
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add(body);
      return http.Response(jsonEncode(respond(body)), 200);
    });
    sync = SoloSyncService(client: ApiClient(httpClient: client));
    AccountSession.instance.loggedIn.value = true;
  });

  tearDown(() async {
    AccountSession.instance.loggedIn.value = false;
    await tearDownTestHive();
  });

  Map<String, dynamic> payloadOf(Map<String, dynamic> request) =>
      request['payload'] as Map<String, dynamic>;

  Future<void> addSession(String id, DateTime start) =>
      pomos.put(id, PomodoroModel(startTime: start, clientId: id));

  test('first sync uploads everything; with no changes nothing is sent', () async {
    await addSession('a', DateTime.utc(2026, 12, 1, 9));
    await addSession('b', DateTime.utc(2026, 12, 1, 10));

    expect(await sync.syncNow(), isTrue);
    expect(payloadOf(requests.single)['pomodoros'], hasLength(2));
    expect(requests.single.containsKey('baseVersion'), isFalse);

    await sync.syncNow(pushOnly: true);
    expect(requests, hasLength(1), reason: 'nothing changed, no request');
  });

  test('a new session uploads alone, with the version this device has', () async {
    await addSession('a', DateTime.utc(2026, 12, 1, 9));
    await sync.syncNow();

    await addSession('c', DateTime.utc(2026, 12, 2, 9));
    await sync.syncNow(pushOnly: true);

    final second = requests.last;
    expect(second['baseVersion'], '1');
    final sent = payloadOf(second);
    expect((sent['pomodoros'] as List).map((p) => p['clientId']), ['c']);
    expect(sent.containsKey('settings'), isFalse, reason: 'settings unchanged');
  });

  test('settings: untouched fields keep the epoch stamp, edited ones get now', () async {
    await sync.syncNow();
    final firstStamps =
        payloadOf(requests.single)['settings']['fieldUpdatedAt'] as Map;
    expect(firstStamps['theme'], '1970-01-01T00:00:00.000Z');

    final s = settings.get('settings')!..theme = 'dark';
    await settings.put('settings', s);
    await sync.syncNow(pushOnly: true);

    final stamps = payloadOf(requests.last)['settings']['fieldUpdatedAt'] as Map;
    expect(stamps['theme'], isNot('1970-01-01T00:00:00.000Z'));
    expect(stamps['language'], '1970-01-01T00:00:00.000Z');
  });

  test('another device\'s session from a full payload is applied, not echoed', () async {
    respond = (_) => {
          'exists': true,
          'version': '9',
          'payloadKind': 'full',
          'payload': {
            'pomodoros': [
              {
                'clientId': 'remote',
                'startTime': '2026-12-03T09:00:00.000Z',
                'durationMinutes': 25,
                'updatedAt': '2026-12-03T09:00:00.000Z',
              },
            ],
          },
        };
    await addSession('local', DateTime.utc(2026, 12, 3, 8));

    await sync.syncNow();
    expect(pomos.get('remote'), isNotNull);

    await sync.syncNow(pushOnly: true);
    final pushes = requests.skip(1).toList();
    final echoed = pushes.expand(
      (r) => (payloadOf(r)['pomodoros'] as List? ?? const []).map((p) => p['clientId']),
    );
    expect(echoed, isNot(contains('remote')));
  });

  test('records the server lacks are re-sent after a full payload', () async {
    await addSession('a', DateTime.utc(2026, 12, 1, 9));
    await sync.syncNow();

    // Server lost its data: next full response doesn't contain "a".
    respond = (_) => {
          'exists': true,
          'version': '50',
          'payloadKind': 'full',
          'payload': {'pomodoros': <dynamic>[]},
        };
    await sync.syncNow();
    respond = (_) => {
          'exists': true,
          'version': '51',
          'payloadKind': 'delta',
          'payload': <String, dynamic>{},
        };
    await sync.syncNow(pushOnly: true);

    expect((payloadOf(requests.last)['pomodoros'] as List).map((p) => p['clientId']),
        contains('a'));
  });

  test('a sync requested during a sync runs afterwards instead of being dropped', () async {
    await addSession('a', DateTime.utc(2026, 12, 1, 9));
    final first = sync.syncNow();
    await addSession('b', DateTime.utc(2026, 12, 1, 10));
    final second = sync.syncNow(pushOnly: true);

    await Future.wait([first, second]);

    final sentIds = requests
        .expand((r) => (payloadOf(r)['pomodoros'] as List? ?? const []))
        .map((p) => p['clientId'])
        .toSet();
    expect(sentIds, containsAll(['a', 'b']));
  });

  test('logout forgets acknowledgements so the next account gets everything', () async {
    await settings.put('settings', UserSettingsModel());
    await sync.syncNow();
    await sync.logoutAndWipeStats();

    await addSession('next-account', DateTime.utc(2026, 12, 5));
    await sync.syncNow(pushOnly: true);

    expect(payloadOf(requests.last).containsKey('settings'), isTrue);
  });
}
