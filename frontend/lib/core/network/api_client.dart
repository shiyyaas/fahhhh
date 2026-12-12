import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_endpoints.dart';
import 'session_providers.dart';

class ApiClient {
  final Dio dio;
  final SharedPreferences? _prefs;
  final FlutterSecureStorage _secureStorage;
  final void Function()? _onUnauthorized;
  Future<void> _sessionOperation = Future<void>.value();
  bool _sessionCleared = false;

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
          const publicPaths = {
            ApiEndpoints.login,
            ApiEndpoints.forgotPassword,
            ApiEndpoints.resetPassword,
          };
          if (!publicPaths.contains(options.path)) {
            try {
              final token = await _withSessionToken(() async {
                final token = await _readSessionToken();
                if (token == null && _prefs?.getBool('auth_session_active') == true) {
                  try {
                    await _clearSession();
                  } finally {
                    _onUnauthorized?.call();
                  }
                }
                return token;
              });
              if (token != null) {
                options.headers['Authorization'] = 'Bearer $token';
              }
            } catch (error) {
              return handler.reject(
                DioException(
                  requestOptions: options,
                  message: 'Unable to read the session from secure storage.',
                  error: error,
                ),
              );
            }
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) async {
          if (error.response?.statusCode == 401) {
            final bearer = error.requestOptions.headers['Authorization'];
            if (bearer is String && bearer.startsWith('Bearer ')) {
              try {
                await _withSessionToken(() async {
                  final token = await _readSessionToken(migrate: false);
                  if (token != null &&
                      token.isNotEmpty &&
                      bearer == 'Bearer $token') {
                    try {
                      await _clearSession();
                    } finally {
                      _onUnauthorized?.call();
                    }
                  }
                });
              } catch (_) {
                debugPrint('Unable to finish clearing the expired session.');
              }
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
    if (_sessionCleared || _prefs?.getBool('auth_session_active') == false) {
      return null;
    }
    final fallback = _prefs?.getString('auth_token_fallback');
    final legacy = _prefs?.getString('auth_token');
    if (_prefs != null &&
        _prefs.getBool('auth_session_active') != true &&
        (fallback == null || fallback.isEmpty) &&
        (legacy == null || legacy.isEmpty)) {
      return null;
    }
    final stored = await _secureStorage.read(key: 'auth_token');
    if (!migrate) return stored;
    final token = fallback?.isNotEmpty == true ? fallback : stored ?? legacy;
    if (token == null || token.isEmpty) return null;
    if (token != stored) {
      await _secureStorage.write(key: 'auth_token', value: token);
    }
    if (fallback != null || legacy != null) {
      await _prefs?.setBool('auth_session_active', true);
      await _prefs?.remove('auth_token_fallback');
      await _prefs?.remove('auth_token');
    }
    return token;
  }

  Future<void> saveSessionToken(String token) => _withSessionToken(() async {
    try {
      await _secureStorage.write(key: 'auth_token', value: token);
    } catch (_) {
      try {
        await _clearSession();
      } catch (_) {
        debugPrint('Unable to delete the session token after a failed write.');
      }
      throw Exception(
        'Unable to store your session securely. Try signing in again.',
      );
    }
    _sessionCleared = false;
    await _prefs?.remove('auth_token_fallback');
    await _prefs?.remove('auth_token');
    await _prefs?.setBool('auth_session_active', true);
  });

  Future<void> cacheProfileIfCurrent(
    String profile,
    bool Function() isCurrent,
  ) => _withSessionToken(() async {
    if (isCurrent()) {
      await _prefs?.setString('cached_user_profile', profile);
    }
  });

  Future<void> clearSession() => _withSessionToken(_clearSession);

  Future<void> _clearSession() async {
    _sessionCleared = true;
    await _prefs?.setBool('auth_session_active', false);
    await _prefs?.remove('auth_token');
    await _prefs?.remove('auth_token_fallback');
    await _prefs?.remove('cached_user_profile');
    await _secureStorage.delete(key: 'auth_token');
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
    Map<String, dynamic> filters = const {},
  }) async {
    final items = <dynamic>[];
    var page = 1;
    var totalPages = 1;
    while (page <= totalPages) {
      final response = await get(
        path,
        queryParameters: {...filters, 'page': page, 'limit': pageSize},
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
      if (reportedPages is! int || reportedPages < 1) {
        throw FormatException('Invalid $listKey pagination response');
      }
      totalPages = reportedPages;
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
  final onUnauthorized = ref.watch(onUnauthorizedProvider);
  try {
    final prefs = ref.watch(sharedPreferencesProvider);
    return ApiClient(prefs: prefs, onUnauthorized: onUnauthorized);
  } catch (_) {
    return ApiClient(onUnauthorized: onUnauthorized);
  }
});
