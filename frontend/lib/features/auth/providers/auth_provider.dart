import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../../core/network/session_providers.dart';

import '../models/auth_state.dart';
import '../models/current_user.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../repositories/auth_repository.dart';
import '../repositories/network_auth_repository.dart';

export '../../../core/network/session_providers.dart' show sharedPreferencesProvider;

part 'auth_provider.g.dart';

// Code generated AuthRepository provider
@riverpod
AuthRepository authRepository(Ref ref) {
  return NetworkAuthRepository(apiClient: ref.watch(apiClientProvider));
}

// Code generated AuthNotifier provider using Riverpod Generator annotations
@riverpod
class AuthNotifier extends _$AuthNotifier {
  @override
  AuthState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final cachedUserJson = prefs.getString('cached_user_profile');
    final sessionActive =
        prefs.getBool('auth_session_active') ??
        (prefs.getString('auth_token')?.isNotEmpty == true ||
            prefs.getString('auth_token_fallback')?.isNotEmpty == true);
    if (sessionActive && cachedUserJson != null) {
      try {
        final Map<String, dynamic> userMap = jsonDecode(cachedUserJson);
        final user = CurrentUser.fromJson(userMap);
        return Authenticated(user);
      } catch (e) {
        // Clear corrupt data
        prefs.remove('cached_user_profile');
      }
    }
    return const Unauthenticated();
  }

  Future<void> login(String email, String password) async {
    state = const Authenticating();
    try {
      final repository = ref.read(authRepositoryProvider);
      final user = await repository.login(email, password);

      // Cache user session in SharedPreferences
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString('cached_user_profile', jsonEncode(user.toJson()));

      state = Authenticated(user);
    } catch (e) {
      state = AuthenticationFailed(e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> logout() async {
    final apiClient = ref.read(apiClientProvider);
    state = const Unauthenticated();
    await apiClient.clearSession();
  }

  void handleSessionExpired() {
    state = const Unauthenticated();
  }

  Future<void> updateProfile({
    required String name,
    required String? email,
    required String phone,
    String? currentPassword,
  }) async {
    final currentState = state;
    if (currentState is Authenticated) {
      final apiClient = ref.read(apiClientProvider);
      // Omit an untouched email so a stale local profile cannot overwrite it.
      final response = await apiClient.put<Map<String, dynamic>>(
        '/auth/profile',
        data: {
          'name': name,
          'phone': phone,
          if (email != null) 'email': email,
          if (email != null && currentPassword != null)
            'currentPassword': currentPassword,
        },
      );
      if (!identical(state, currentState)) return;
      final savedProfile = response.data?['user'] as Map<String, dynamic>;
      final updatedUser = currentState.user.copyWith(
        name: savedProfile['name'] as String,
        email: savedProfile['email'] as String,
        phone: savedProfile['phone'] as String,
      );
      await apiClient.cacheProfileIfCurrent(
        jsonEncode(updatedUser.toJson()),
        () => identical(state, currentState),
      );
      if (identical(state, currentState)) state = Authenticated(updatedUser);
    }
  }

  Future<String?> uploadAvatar(XFile imageFile) async {
    final currentState = state;

    if (currentState is! Authenticated) return null;

    try {
      final apiClient = ref.read(apiClientProvider);
      final user = currentState.user;

      // Read image bytes - compatible with Web, Android and iOS.
      final bytes = await imageFile.readAsBytes();

      final formData = FormData.fromMap({
        'avatar': MultipartFile.fromBytes(bytes, filename: imageFile.name),
        'userId': user.id ?? '',
        'email': user.email,
        'role': user.role.name,
      });

      final response = await apiClient.post(
        ApiEndpoints.uploadAvatar,
        data: formData,
      );

      if (!identical(state, currentState)) return null;
      final data = response.data;

      if (data is! Map || data['success'] != true) {
        throw Exception(
          data is Map
              ? data['message'] ?? 'Avatar upload failed'
              : 'Invalid server response',
        );
      }

      // Support both backend response formats.
      final responseUser = data['user'];

      final String? avatarUrl =
          (responseUser is Map ? responseUser['avatar'] : null)?.toString() ??
          data['avatarUrl']?.toString() ??
          data['avatar']?.toString();

      if (avatarUrl == null || avatarUrl.isEmpty) {
        throw Exception('Avatar URL missing from server response');
      }

      // Cloudinary already returns an absolute URL.
      final fullAvatarUrl = ApiEndpoints.resolveUrl(avatarUrl);

      final updatedUser = user.copyWith(imageUrl: fullAvatarUrl);

      await apiClient.cacheProfileIfCurrent(
        jsonEncode(updatedUser.toJson()),
        () => identical(state, currentState),
      );
      if (identical(state, currentState)) state = Authenticated(updatedUser);

      return fullAvatarUrl;
    } on DioException catch (error) {
      final data = error.response?.data;
      throw Exception(data is Map && data['message'] != null
          ? data['message'].toString()
          : 'Profile photo upload failed.');
    } catch (error) {
      final message = error.toString().replaceFirst('Exception: ', '');
      throw Exception('Profile photo upload failed: $message');
    }
  }
}

// Keep a backward-compatible authProvider so existing files don't break
final authProvider = StateProvider<AuthState>((ref) {
  // Watch the modern code-generated AuthNotifier
  final state = ref.watch(authNotifierProvider);
  return state;
});
