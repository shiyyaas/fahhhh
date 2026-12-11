import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_endpoints.dart';
import '../../features/auth/providers/auth_provider.dart';

class ApiClient {
  final Dio dio;
  final SharedPreferences? _prefs;
  final FlutterSecureStorage _secureStorage;
  final void Function()? _onUnauthorized;
  Future<void> _sessionOperation = Future<void>.value();

  ApiClient({
    SharedPreferences? prefs,
    Dio? customDio,
    FlutterSecureStorage? secureStorage,
    void Function()? onUnauthorized,
  }) : _prefs = prefs,
       _secureStorage = secureStorage ?? const FlutterSecureStorage(),
       _onUnauthorized = onUnauthorized,
       dio =
           customDio ??
           Dio(
             BaseOptions(
               baseUrl: ApiEndpoints.baseUrl,
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 15),
               headers: {
                 'Content-Type': 'application/json',
                 'Accept': 'application/json',
               },
             ),
           ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path != ApiEndpoints.login) {
            final token = await _withSessionToken(_readSessionToken);
            if (token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) async {
          if (error.response?.statusCode == 401) {
            final bearer = error.requestOptions.headers['Authorization'];
            if (bearer is String && bearer.startsWith('Bearer ')) {
              await _withSessionToken(() async {
                final token = await _readSessionToken(migrate: false);
                if (token != null &&
                    token.isNotEmpty &&
                    bearer == 'Bearer $token') {
                  await _clearSession();
                  _onUnauthorized?.call();
                }
              });
            }
          }
          return handler.next(error);
        },
      ),
    );
  }

  // Keep an expired request from clearing credentials while login saves them.
  Future<T> _withSessionToken<T>(Future<T> Function() operation) {
    final result = _sessionOperation.then((_) => operation());
    _sessionOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<String?> _readSessionToken({bool migrate = true}) async {
    final fallbackToken = _prefs?.getString('auth_token_fallback');
    if (fallbackToken != null && fallbackToken.isNotEmpty) {
      if (migrate) {
        try {
          await _secureStorage.write(key: 'auth_token', value: fallbackToken);
          await _prefs?.remove('auth_token');
          await _prefs?.remove('auth_token_fallback');
        } catch (_) {
          // Keep the latest token available until secure storage works again.
        }
      }
      return fallbackToken;
    }

    final legacyToken = _prefs?.getString('auth_token');
    String? secureToken;
    try {
      secureToken = await _secureStorage.read(key: 'auth_token');
      if (migrate && legacyToken != null) {
        if (secureToken != null && secureToken.isNotEmpty) {
          await _prefs?.remove('auth_token');
        } else if (legacyToken.isNotEmpty) {
          await _secureStorage.write(key: 'auth_token', value: legacyToken);
          await _prefs?.remove('auth_token');
        }
      }
    } catch (_) {
      // Keep the legacy preference available if secure storage is unavailable.
    }
    return secureToken != null && secureToken.isNotEmpty
        ? secureToken
        : legacyToken;
  }

  Future<void> saveSessionToken(String token) => _withSessionToken(() async {
    var storedSecurely = false;
    try {
      await _secureStorage.write(key: 'auth_token', value: token);
      storedSecurely = true;
    } catch (_) {
      if (await _prefs?.setString('auth_token_fallback', token) != true) {
        rethrow;
      }
      try {
        await _secureStorage.delete(key: 'auth_token');
      } catch (_) {
        // The fallback token takes precedence even if the old entry remains.
      }
    }
    await _prefs?.setBool('auth_session_active', true);
    if (storedSecurely) {
      await _prefs?.remove('auth_token_fallback');
      await _prefs?.remove('auth_token');
    }
  });

  Future<void> clearSession() => _withSessionToken(_clearSession);

  Future<void> _clearSession() async {
    try {
      await _secureStorage.delete(key: 'auth_token');
    } catch (_) {}
    await _prefs?.remove('auth_token');
    await _prefs?.remove('auth_token_fallback');
    await _prefs?.remove('auth_session_active');
    await _prefs?.remove('cached_user_profile');
  }

  // Common convenience HTTP helpers
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.get<T>(path, queryParameters: queryParameters, options: options);
  }

  /// Collects every page of a paginated list endpoint into one list.
  ///
  /// The backend caps each response at [pageSize] items and reports
  /// `totalPages`, so callers that need the full list must follow it.
  Future<List<dynamic>> getAllPages(
    String path, {
    required String listKey,
    required String errorMessage,
    int pageSize = 100,
  }) async {
    final items = <dynamic>[];
    var page = 1;
    var totalPages = 1;
    while (page <= totalPages) {
      final response = await get(
        path,
        queryParameters: {'page': page, 'limit': pageSize},
      );
      final data = response.data;
      if (data is! Map || data['success'] != true) {
        throw Exception(
          data is Map && data['message'] != null
              ? data['message'].toString()
              : errorMessage,
        );
      }
      final pageItems = data[listKey];
      if (pageItems is! List) {
        throw FormatException('Invalid $listKey response');
      }
      items.addAll(pageItems);
      final reportedPages = data['totalPages'];
      totalPages = reportedPages is int ? reportedPages : 1;
      page++;
    }
    return items;
  }

  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.post<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.put<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.delete<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  void onUnauthorized() {
    ref.read(authNotifierProvider.notifier).handleSessionExpired();
  }

  try {
    final prefs = ref.watch(sharedPreferencesProvider);
    return ApiClient(prefs: prefs, onUnauthorized: onUnauthorized);
  } catch (_) {
    return ApiClient(onUnauthorized: onUnauthorized);
  }
});
