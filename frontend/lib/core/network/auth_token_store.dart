import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the JWT in platform secure storage and keeps a synchronous copy in
/// memory so the Dio interceptor can attach it without awaiting.
class AuthTokenStore {
  static const String storageKey = 'auth_token';

  final FlutterSecureStorage _storage;
  String? _token;

  AuthTokenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  String? get token => _token;

  bool get hasToken => _token != null && _token!.isNotEmpty;

  Future<String?> load() async {
    _token = await _storage.read(key: storageKey);
    return _token;
  }

  Future<void> save(String token) async {
    _token = token;
    await _storage.write(key: storageKey, value: token);
  }

  Future<void> clear() async {
    _token = null;
    await _storage.delete(key: storageKey);
  }
}
