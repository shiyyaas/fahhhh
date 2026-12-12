import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fahhhh/core/network/api_client.dart';
import 'support/fake_dio_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a failed secure write never stores or sends a plaintext login token',
    () async {
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var secureToken = 'old-token';
      var failWrites = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return secureToken;
        if (failWrites) throw PlatformException(code: 'storage-unavailable');
        if (call.method == 'write') {
          secureToken = call.arguments['value'] as String;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = FakeDioAdapter((_) => {'success': true});
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
      dio.httpClientAdapter = adapter;
      final client = ApiClient(prefs: prefs, customDio: dio);

      await expectLater(client.saveSessionToken('new-token'), throwsException);
      await client.get('/profile');
      expect(secureToken, 'old-token');
      expect(prefs.getString('auth_token'), isNull);
      expect(prefs.getString('auth_token_fallback'), isNull);
      expect(prefs.getBool('auth_session_active'), isFalse);
      expect(adapter.requests.last.headers['Authorization'], isNull);

      failWrites = false;
      await client.saveSessionToken('new-token');
      await client.get('/profile');
      expect(secureToken, 'new-token');
      expect(prefs.getString('auth_token_fallback'), isNull);
      expect(
        adapter.requests.last.headers['Authorization'],
        'Bearer new-token',
      );
    },
  );

  test('an active marker without a stored token expires the session', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'auth_session_active': true});
    final prefs = await SharedPreferences.getInstance();
    final adapter = FakeDioAdapter((_) => {'success': true});
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
      ..httpClientAdapter = adapter;
    var expired = false;
    final client = ApiClient(
      customDio: dio,
      prefs: prefs,
      onUnauthorized: () => expired = true,
    );

    await client.get('/profile');
    expect(expired, isTrue);
    expect(prefs.getBool('auth_session_active'), isFalse);
    expect(adapter.requests.single.headers['Authorization'], isNull);
  });

  test(
    'getAllPages follows totalPages and combines every page in order',
    () async {
      final adapter = FakeDioAdapter((request) {
        final page = request.queryParameters['page'] as int;
        return {
          'success': true,
          'page': page,
          'totalPages': 3,
          'items': ['item-$page-a', 'item-$page-b'],
        };
      });

      FlutterSecureStorage.setMockInitialValues({});
      final items = await apiClientWith(adapter).getAllPages(
        '/things',
        listKey: 'items',
        errorMessage: 'Unable to load',
      );

      expect(items, [
        'item-1-a',
        'item-1-b',
        'item-2-a',
        'item-2-b',
        'item-3-a',
        'item-3-b',
      ]);
      expect(adapter.requests.map((r) => r.queryParameters['page']), [1, 2, 3]);
      expect(
        adapter.requests.every((r) => r.queryParameters['limit'] == 100),
        true,
      );
    },
  );

  test('getAllPages rejects a response without totalPages', () async {
    final adapter = FakeDioAdapter(
      (_) => {
        'success': true,
        'items': ['only'],
      },
    );

    await expectLater(
      apiClientWith(adapter).getAllPages(
        '/things',
        listKey: 'items',
        errorMessage: 'Unable to load',
      ),
      throwsFormatException,
    );
    expect(adapter.requests.length, 1);
  });

  test('getAllPages surfaces the backend message when a page fails', () async {
    final adapter = FakeDioAdapter(
      (_) => {'success': false, 'message': 'Forbidden'},
    );

    expect(
      apiClientWith(adapter).getAllPages(
        '/things',
        listKey: 'items',
        errorMessage: 'Unable to load',
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Forbidden'),
        ),
      ),
    );
  });
}
