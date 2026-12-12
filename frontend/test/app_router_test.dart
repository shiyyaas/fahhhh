import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fahhhh/core/network/api_client.dart';
import 'package:fahhhh/core/routes/app_router.dart';
import 'package:fahhhh/features/auth/models/auth_state.dart';
import 'package:fahhhh/features/auth/models/current_user.dart';
import 'package:fahhhh/features/auth/models/user_role.dart';
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/auth/repositories/auth_repository.dart';
import 'package:fahhhh/features/auth/screens/login_screen.dart';

import 'support/fake_dio_adapter.dart';

class _RejectingAuthRepository implements AuthRepository {
  @override
  Future<void> forgotPassword(String email) => throw UnimplementedError();

  @override
  Future<void> resetPassword(String token, String newPassword) =>
      throw UnimplementedError();

  @override
  Future<CurrentUser> login(String email, String password) async {
    throw Exception('Invalid credentials');
  }
}

class _SuccessfulAuthRepository implements AuthRepository {
  @override
  Future<void> forgotPassword(String email) => throw UnimplementedError();

  @override
  Future<void> resetPassword(String token, String newPassword) =>
      throw UnimplementedError();

  @override
  Future<CurrentUser> login(String email, String password) async =>
      CurrentUser(email: email, name: 'Test Student', role: UserRole.student);
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'a profile response after logout does not restore the session',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final apiClient = apiClientWith(
        FakeDioAdapter(
          (_) => {
            'success': true,
            'user': {
              'name': 'Updated',
              'email': 'student@mescas.org',
              'phone': '123',
            },
          },
        ),
        prefs: prefs,
      );
      final responseArrived = Completer<void>();
      final releaseResponse = Completer<void>();
      apiClient.dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) async {
            responseArrived.complete();
            await releaseResponse.future;
            handler.next(response);
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(_SuccessfulAuthRepository()),
          apiClientProvider.overrideWithValue(apiClient),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authNotifierProvider, (_, _) {});
      final notifier = container.read(authNotifierProvider.notifier);
      await notifier.login('student@mescas.org', 'Password@123');
      final save = notifier.updateProfile(
        name: 'Updated',
        email: null,
        phone: '123',
      );
      await responseArrived.future;
      await notifier.logout();
      releaseResponse.complete();
      await save;

      expect(container.read(authNotifierProvider), isA<Unauthenticated>());
      expect(prefs.getString('cached_user_profile'), isNull);
    },
  );

  test(
    'an avatar response after logout does not restore the session',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final responseArrived = Completer<void>();
      final releaseResponse = Completer<void>();
      final apiClient = apiClientWith(
        FakeDioAdapter(
          (_) => {
            'success': true,
            'user': {'avatar': 'https://example.com/avatar.png'},
          },
        ),
        prefs: prefs,
      );
      apiClient.dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) async {
            responseArrived.complete();
            await releaseResponse.future;
            handler.next(response);
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(_SuccessfulAuthRepository()),
          apiClientProvider.overrideWithValue(apiClient),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authNotifierProvider, (_, _) {});
      final notifier = container.read(authNotifierProvider.notifier);
      await notifier.login('student@mescas.org', 'Password@123');

      final upload = notifier.uploadAvatar(
        XFile.fromData(Uint8List.fromList([1]), name: 'avatar.png'),
      );
      await responseArrived.future;
      await notifier.logout();
      releaseResponse.complete();

      expect(await upload, isNull);
      expect(container.read(authNotifierProvider), isA<Unauthenticated>());
      expect(prefs.getString('cached_user_profile'), isNull);
    },
  );

  test(
    'profile updates preserve an untouched server email and refresh the cache',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = FakeDioAdapter((request) {
        final data = request.data as Map;
        return {
          'success': true,
          'user': {
            'name': data['name'],
            'email': data['email'] ?? 'server@mescas.org',
            'phone': data['phone'],
          },
        };
      });
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(_SuccessfulAuthRepository()),
          apiClientProvider.overrideWithValue(
            apiClientWith(adapter, prefs: prefs),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authNotifierProvider, (_, _) {});
      final notifier = container.read(authNotifierProvider.notifier);
      await notifier.login('cached@mescas.org', 'Password@123');

      await notifier.updateProfile(
        name: 'New name',
        email: null,
        phone: '1234567890',
      );
      expect(adapter.requests.single.data, {
        'name': 'New name',
        'phone': '1234567890',
      });
      expect(
        container.read(authNotifierProvider).user?.email,
        'server@mescas.org',
      );
      expect(
        prefs.getString('cached_user_profile'),
        contains('server@mescas.org'),
      );

      await notifier.updateProfile(
        name: 'New name',
        email: 'replacement@mescas.org',
        phone: '1234567890',
        currentPassword: 'Password@123',
      );
      expect(adapter.requests.last.data, {
        'name': 'New name',
        'phone': '1234567890',
        'email': 'replacement@mescas.org',
        'currentPassword': 'Password@123',
      });
    },
  );

  final redirectCases = <(String, String)>[
    ('/profile/edit?tab=contact#details', '/profile/edit?tab=contact#details'),
    ('//invalid.example', '/home'),
    ('https://invalid.example', '/home'),
    (r'\\invalid.example', '/home'),
    ('/login', '/home'),
    ('/', '/home'),
  ];

  for (final (destination, expected) in redirectCases) {
    testWidgets('login redirects from $destination to $expected', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(_SuccessfulAuthRepository()),
          apiClientProvider.overrideWithValue(
            apiClientWith(FakeDioAdapter((_) => {'success': false})),
          ),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      final protectedRoute = destination.startsWith('/profile/');
      router.go(
        protectedRoute
            ? destination
            : Uri(
                path: '/login',
                queryParameters: {'from': destination},
              ).toString(),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      final loginUri = router.routerDelegate.currentConfiguration.uri;
      expect(loginUri.path, '/login');
      expect(loginUri.queryParameters['from'], destination);

      await container
          .read(authNotifierProvider.notifier)
          .login('student@mescas.org', 'Password@123');
      await tester.pump();
      await tester.pump();

      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        expected,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });
  }

  testWidgets(
    'failed login keeps the same router and stays on the login page',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(_RejectingAuthRepository()),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(routerProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) =>
                MaterialApp.router(routerConfig: ref.watch(routerProvider)),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.byType(LoginPage), findsOneWidget);

      await container
          .read(authNotifierProvider.notifier)
          .login('student@mescas.org', 'wrong-password');
      await tester.pump();

      expect(container.read(authNotifierProvider), isA<AuthenticationFailed>());
      expect(identical(container.read(routerProvider), router), isTrue);
      expect(find.byType(LoginPage), findsOneWidget);
    },
  );
}
