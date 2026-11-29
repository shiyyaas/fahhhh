import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_state.dart';
import '../models/current_user.dart';
import '../models/user_role.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/session_provider.dart';
import '../repositories/auth_repository.dart';
import '../repositories/network_auth_repository.dart';

part 'auth_provider.g.dart';

// Maintain the existing global SharedPreferences provider
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError("sharedPreferencesProvider must be overridden in main.dart");
});

// Code generated AuthRepository provider
@riverpod
AuthRepository authRepository(Ref ref) {
  return NetworkAuthRepository(
    apiClient: ref.watch(apiClientProvider),
    tokenStore: ref.watch(authTokenStoreProvider),
  );
}

// Code generated AuthNotifier provider using Riverpod Generator annotations
@riverpod
class AuthNotifier extends _$AuthNotifier {
  @override
  AuthState build() {
    ref.listen<bool>(sessionExpiredProvider, (previous, next) {
      if (next) _dropSession();
    });

    final prefs = ref.watch(sharedPreferencesProvider);
    final tokenStore = ref.watch(authTokenStoreProvider);

    // A cached profile is not a session: without a token every request fails.
    if (!tokenStore.hasToken) {
      prefs.remove('cached_user_profile');
      return const Unauthenticated();
    }

    final cachedUserJson = prefs.getString('cached_user_profile');
    if (cachedUserJson != null) {
      try {
        final Map<String, dynamic> userMap = jsonDecode(cachedUserJson);
        return Authenticated(CurrentUser.fromJson(userMap));
      } catch (e) {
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

      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString('cached_user_profile', jsonEncode(user.toJson()));

      state = Authenticated(user);
    } catch (e) {
      state = AuthenticationFailed(e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> logout() async {
    await _clearSession();
    state = const Unauthenticated();
  }

  void _dropSession() {
    state = const Unauthenticated();
    ref.read(sessionExpiredProvider.notifier).state = false;
    _clearSession();
  }

  Future<void> _clearSession() async {
    await ref.read(authTokenStoreProvider).clear();
    await ref.read(sharedPreferencesProvider).remove('cached_user_profile');
  }

  Future<void> updateProfile({
    required String name,
    required String email,
    required String phone,
  }) async {
    final currentState = state;
    if (currentState is! Authenticated) return;

    final user = currentState.user;
    final profileId = user.profileId;
    if (profileId == null || profileId.isEmpty) {
      throw Exception(
        'This account is not linked to a student or teacher profile, so changes cannot be saved.',
      );
    }

    final apiClient = ref.read(apiClientProvider);
    final path = user.role == UserRole.student
        ? ApiEndpoints.student(profileId)
        : ApiEndpoints.teacher(profileId);
    final payload = user.role == UserRole.student
        ? {'studentName': name, 'email': email, 'phoneNo': phone}
        : {'teacherName': name, 'email': email, 'phoneNo': phone};

    final Response<dynamic> response;
    try {
      response = await apiClient.put(path, data: payload);
    } on DioException catch (e) {
      throw Exception(_messageFrom(e, 'Unable to save profile changes'));
    }

    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(
        data is Map ? data['message'] ?? 'Unable to save profile changes' : 'Invalid server response',
      );
    }

    final updatedUser = user.copyWith(name: name, email: email, phone: phone);
    await ref
        .read(sharedPreferencesProvider)
        .setString('cached_user_profile', jsonEncode(updatedUser.toJson()));

    state = Authenticated(updatedUser);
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
        'avatar': MultipartFile.fromBytes(
          bytes,
          filename: imageFile.name,
        ),
        'userId': user.id ?? '',
        'email': user.email,
        'role': user.role.name,
      });

      final response = await apiClient.post(
        ApiEndpoints.uploadAvatar,
        data: formData,
      );

      final data = response.data;

      if (data is! Map || data['success'] != true) {
        throw Exception(data is Map
            ? data['message'] ?? 'Avatar upload failed'
            : 'Invalid server response');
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

      final updatedUser = user.copyWith(
        imageUrl: fullAvatarUrl,
      );

      await ref
          .read(sharedPreferencesProvider)
          .setString('cached_user_profile', jsonEncode(updatedUser.toJson()));

      state = Authenticated(updatedUser);

      return fullAvatarUrl;
    } on DioException catch (e) {
      throw Exception('Profile photo upload failed: ${_messageFrom(e, 'server error')}');
    } catch (e) {
      throw Exception('Profile photo upload failed: ${e.toString().replaceAll('Exception: ', '')}');
    }
  }

  String _messageFrom(DioException error, String fallback) {
    final data = error.response?.data;
    if (data is Map && data['message'] != null) {
      return data['message'].toString();
    }
    return fallback;
  }
}

// Keep a backward-compatible authProvider so existing files don't break
final authProvider = StateProvider<AuthState>((ref) {
  // Watch the modern code-generated AuthNotifier
  final state = ref.watch(authNotifierProvider);
  return state;
});
