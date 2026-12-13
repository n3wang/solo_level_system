import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:hive_test/hive_test.dart';
import 'package:solo_level_system/services/token_store.dart';

void main() {
  group('TokenStore persistence', () {
    setUp(() async {
      await setUpTestHive();
      TokenStore.clearMemory();
      TokenStore.skipDevAutoLoginThisSession = false;
    });

    tearDown(() async {
      TokenStore.clearMemory();
      await tearDownTestHive();
    });

    test('save with remember-me keeps tokens after memory clear', () async {
      await TokenStore.setRememberMe(true);
      await TokenStore.save(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
        email: 'user@example.com',
      );

      TokenStore.clearMemory();

      expect(await TokenStore.accessToken(), 'access-1');
      expect(await TokenStore.refreshToken(), 'refresh-1');
      expect(await TokenStore.email(), 'user@example.com');
      expect(await TokenStore.rememberMe(), isTrue);
      expect(Hive.box('account_session').get('solo_remember_me'), 'true');
    });

    test('save with remember-me off keeps tokens only in memory', () async {
      await TokenStore.setRememberMe(false);
      await TokenStore.save(
        accessToken: 'access-temp',
        refreshToken: 'refresh-temp',
        email: 'temp@example.com',
      );

      expect(await TokenStore.accessToken(), 'access-temp');

      TokenStore.clearMemory();

      expect(await TokenStore.accessToken(), isNull);
      expect(await TokenStore.refreshToken(), isNull);
    });

    test('turning remember-me back on persists current session', () async {
      await TokenStore.setRememberMe(false);
      await TokenStore.save(
        accessToken: 'access-2',
        refreshToken: 'refresh-2',
        email: 'keep@example.com',
      );

      await TokenStore.setRememberMe(true);
      TokenStore.clearMemory();

      expect(await TokenStore.accessToken(), 'access-2');
      expect(await TokenStore.refreshToken(), 'refresh-2');
      expect(await TokenStore.email(), 'keep@example.com');
    });
  });
}
