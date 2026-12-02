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
          String? storedToken;
          try {
            storedToken = await _secureStorage.read(key: 'auth_token');
          } catch (_) {}
          final token = storedToken ?? _prefs?.getString('auth_token');
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) async {
          if (error.response?.statusCode == 401) {
            try {
              await _secureStorage.delete(key: 'auth_token');
            } catch (_) {}
            await _prefs?.remove('auth_token');
            await _prefs?.remove('auth_session_active');
            await _prefs?.remove('cached_user_profile');
            _onUnauthorized?.call();
          }
          return handler.next(error);
        },
      ),
    );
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
