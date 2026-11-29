import '../models/current_user.dart';

abstract class AuthRepository {
  Future<CurrentUser> login(String email, String password);
  Future<void> forgotPassword(String email);
  Future<void> resetPassword(String token, String newPassword);
}
