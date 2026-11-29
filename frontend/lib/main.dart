import 'package:fahhhh/core/network/api_client.dart';
import 'package:fahhhh/core/network/auth_token_store.dart';
import 'package:fahhhh/core/routes/app_router.dart';
import 'package:fahhhh/core/theme_data/design_system.dart';
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final tokenStore = AuthTokenStore();
  await tokenStore.load();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authTokenStoreProvider.overrideWithValue(tokenStore),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: DesignSystem.lightTheme,
      routerConfig: router,
    );
  }
}
