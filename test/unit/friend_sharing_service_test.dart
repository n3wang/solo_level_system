import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_test/hive_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solo_level_system/services/api_client.dart';
import 'package:solo_level_system/services/friend_service.dart';

/// Wire format of per-friend sharing updates and the offline cache patch.
void main() {
  late List<http.Request> requests;
  late FriendService service;

  setUp(() async {
    await setUpTestHive();
    requests = [];
    service = FriendService(
      client: ApiClient(
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') {
            return http.Response(
              jsonEncode([
                {
                  'userId': 'a',
                  'displayName': 'Al',
                  'mySharing': {
                    'shareFocusSessions': true,
                    'shareWorkoutSessions': true,
                    'shareJournal': true,
                  },
                },
              ]),
              200,
            );
          }
          return http.Response(jsonEncode({'success': true}), 200);
        }),
      ),
    );
  });

  tearDown(() async => tearDownTestHive());

  test('single-friend update sends only the changed flags', () async {
    expect(await service.updateSharing('a', shareJournal: false), isTrue);

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/api/friends/a/sharing');
    expect(jsonDecode(requests.single.body), {'shareJournal': false});
  });

  test('project names flag goes out on its own', () async {
    await service.updateSharing('a', shareProjectNames: false);

    expect(jsonDecode(requests.single.body), {'shareProjectNames': false});
  });

  test('bulk update targets everyone unless ids are given', () async {
    await service.updateSharingForAll({'shareFocusSessions': false});
    await service.updateSharingForAll({'shareJournal': true}, friendUserIds: ['a']);

    expect(requests[0].url.path, '/api/friends/sharing');
    expect(jsonDecode(requests[0].body), {'shareFocusSessions': false});
    expect(jsonDecode(requests[1].body), {
      'shareJournal': true,
      'friendUserIds': ['a'],
    });
  });

  test('successful update patches the cached friend list for offline use', () async {
    await service.fetchMine(); // fills the cache
    await service.updateSharing('a', shareWorkoutSessions: false);

    final cached = (Hive.box('friend_cache').get('__mine__') as List).first as Map;
    final sharing = cached['mySharing'] as Map;
    expect(sharing['shareWorkoutSessions'], isFalse);
    expect(sharing['shareFocusSessions'], isTrue);
  });
}
