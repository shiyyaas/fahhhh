import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fahhhh/core/routes/app_router.dart';
import 'package:fahhhh/features/auth/models/auth_state.dart';
import 'package:fahhhh/features/auth/models/current_user.dart';
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/auth/repositories/auth_repository.dart';
import 'package:fahhhh/features/auth/screens/login_screen.dart';

class _RejectingAuthRepository implements AuthRepository {
  @override
  Future<CurrentUser> login(String email, String password) async {
    throw Exception('Invalid credentials');
  }
}

void main() {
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
