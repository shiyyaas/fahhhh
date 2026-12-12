import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be provided at startup.');
});

final onUnauthorizedProvider = Provider<void Function()>((ref) {
  throw UnimplementedError(
    'The session-expired handler must be provided at startup.',
  );
});
