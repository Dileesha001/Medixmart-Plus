import '../models/staff_user_model.dart';
import 'api_client.dart';

/// Typed REST service for Admin user management endpoints (`/api/admin/users`).
///
/// Every create, update, role change, activation, and disable action hits the
/// audited `/api/admin/users` endpoints so all administrative mutations are
/// recorded in `admin_audit_logs` and protected by `AUTH_LAST_ADMIN_PROTECTED`.
class StaffUserService {
  final ApiClient _apiClient;

  const StaffUserService(this._apiClient);

  /// `GET /api/admin/users` (Admin only) — returns all staff users ordered by ID.
  Future<List<StaffUserModel>> fetchUsers() async {
    final envelope = await _apiClient.get('/admin/users');
    final data = envelope['data'];
    final List<dynamic> rawUsers;
    if (data is Map<String, dynamic> && data['users'] is List) {
      rawUsers = data['users'] as List<dynamic>;
    } else if (data is List) {
      rawUsers = data;
    } else {
      rawUsers = const [];
    }

    return rawUsers
        .whereType<Map<String, dynamic>>()
        .map(StaffUserModel.fromJson)
        .toList(growable: false);
  }

  /// `POST /api/admin/users` (Admin only) — creates a new staff account.
  Future<StaffUserUpdateResult> createUser({
    required String username,
    required String password,
    required String role,
    bool isActive = true,
  }) async {
    final envelope = await _apiClient.post(
      '/admin/users',
      body: {
        'username': username.trim(),
        'password': password,
        'role': role,
        'is_active': isActive,
      },
    );
    return StaffUserUpdateResult.fromJson(
      (envelope['data'] as Map<String, dynamic>?) ?? const {},
    );
  }

  /// `PUT /api/admin/users/:id` (Admin only) — updates username, role, active
  /// status, and/or resets password with server-side last-admin protection.
  Future<StaffUserUpdateResult> updateUser(
    int userId, {
    String? username,
    String? role,
    bool? isActive,
    String? password,
  }) async {
    final payload = <String, dynamic>{};
    if (username != null) payload['username'] = username.trim();
    if (role != null) payload['role'] = role;
    if (isActive != null) payload['is_active'] = isActive;
    if (password != null && password.isNotEmpty) {
      payload['password'] = password;
    }

    final envelope = await _apiClient.put(
      '/admin/users/$userId',
      body: payload,
    );
    return StaffUserUpdateResult.fromJson(
      (envelope['data'] as Map<String, dynamic>?) ?? const {},
    );
  }

  /// `PATCH /api/admin/users/:id/disable` (Admin only) — disables a staff
  /// account immediately, revoking active JWT sessions and recording
  /// `USER_DISABLED` in the audit trail.
  Future<StaffUserUpdateResult> disableUser(int userId) async {
    final envelope = await _apiClient.patch('/admin/users/$userId/disable');
    return StaffUserUpdateResult.fromJson(
      (envelope['data'] as Map<String, dynamic>?) ?? const {},
    );
  }

  /// Activates or disables a staff account using the audited `/api/admin/users`
  /// routes (`PATCH /disable` for deactivation, `PUT /:id` for reactivation).
  Future<StaffUserUpdateResult> updateUserStatus(
    int userId, {
    required bool isActive,
  }) {
    if (!isActive) {
      return disableUser(userId);
    }
    return updateUser(userId, isActive: true);
  }

  /// Switches a staff account's role between `'admin'` and `'pharmacist'` via
  /// `PUT /api/admin/users/:id` with last-admin lockout protection.
  Future<StaffUserUpdateResult> updateUserRole(
    int userId, {
    required String role,
  }) {
    return updateUser(userId, role: role);
  }
}
