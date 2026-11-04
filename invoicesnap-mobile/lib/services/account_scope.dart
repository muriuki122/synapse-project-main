import 'package:invoicesnap/services/auth_service.dart';

/// Resolves the local storage scope for the signed-in business account.
///
/// Offline queues, send history and share counters must never leak between
/// accounts that use the same device.
class AccountScope {
  static Future<String?> currentUserId() async {
    final id = await AuthService().getUserId();
    final cleaned = (id ?? '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }
}
