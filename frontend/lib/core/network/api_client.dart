import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api_endpoints.dart';
import 'auth_token_store.dart';
import 'session_provider.dart';

class ApiClient {
  final Dio dio;
  final AuthTokenStore? _tokenStore;

  ApiClient({
    AuthTokenStore? tokenStore,
    Dio? customDio,
    VoidCallback? onUnauthorized,
  })  : _tokenStore = tokenStore,
        dio = customDio ??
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
        onRequest: (options, handler) {
          final token = _tokenStore?.token;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) {
          final isLoginCall = error.requestOptions.path == ApiEndpoints.login;
          if (error.response?.statusCode == 401 && !isLoginCall) {
            onUnauthorized?.call();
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

  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.post<T>(path, data: data, queryParameters: queryParameters, options: options);
  }

  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.put<T>(path, data: data, queryParameters: queryParameters, options: options);
  }

  Future<Response<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return dio.delete<T>(path, data: data, queryParameters: queryParameters, options: options);
  }
}

/// Overridden in `main.dart` with the instance loaded at startup.
final authTokenStoreProvider = Provider<AuthTokenStore>((ref) {
  throw UnimplementedError('authTokenStoreProvider must be overridden in main.dart');
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final tokenStore = ref.watch(authTokenStoreProvider);
  return ApiClient(
    tokenStore: tokenStore,
    onUnauthorized: () {
      if (!ref.read(sessionExpiredProvider)) {
        ref.read(sessionExpiredProvider.notifier).state = true;
      }
    },
  );
});
