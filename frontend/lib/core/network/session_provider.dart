import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Set to `true` by [ApiClient] when the server rejects the stored token.
/// The auth notifier listens to it and drops the session.
final sessionExpiredProvider = StateProvider<bool>((ref) => false);
