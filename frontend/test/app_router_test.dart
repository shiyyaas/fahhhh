import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
  Future<CurrentUser> login(String email, String password) async {
    throw Exception('Invalid credentials');
  }
}

class _SuccessfulAuthRepository implements AuthRepository {
  @override
  Future<CurrentUser> login(String email, String password) async =>
      CurrentUser(email: email, name: 'Test Student', role: UserRole.student);
}

void main() {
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
