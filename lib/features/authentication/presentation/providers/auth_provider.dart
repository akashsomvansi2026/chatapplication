import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/storage/secure_session_storage.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/socket/socket_manager.dart';
import '../../domain/auth_session.dart';

final secureStorageProvider = Provider<SecureSessionStorage>((ref) => SecureSessionStorage());
final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(secureStorageProvider)));
final databaseProvider = Provider<AppDatabase>((ref) => AppDatabase());
final socketManagerProvider = Provider<SocketManager>((ref) => SocketManager(ref.watch(secureStorageProvider)));

final authProvider = NotifierProvider<AuthNotifier, AuthSession?>(
  AuthNotifier.new,
);

class AuthNotifier extends Notifier<AuthSession?> {
  @override
  AuthSession? build() => null;

  SecureSessionStorage get _storage => ref.read(secureStorageProvider);
  ApiClient get _api => ref.read(apiClientProvider);

  Future<void> restoreSession() async {
    final access = await _storage.getAccessToken();
    final refresh = await _storage.getRefreshToken();
    final user = await _storage.getUser();
    if (access != null && refresh != null && user != null && user.isNotEmpty) {
      state = AuthSession(accessToken: access, refreshToken: refresh, user: user);
      await ref.read(socketManagerProvider).connect();
    }
  }

  Future<void> login(String email, String password) async {
    final body = await _api.postJson('/api/v1/auth/login', data: {
      'email': email.trim().toLowerCase(),
      'password': password,
    });
    await _saveAuthBody(body);
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    await _api.postJson('/api/v1/auth/register', data: {
      'name': name.trim(),
      'email': email.trim().toLowerCase(),
      'phone': phone?.trim().isEmpty == true ? null : phone?.trim(),
      'password': password,
    });
  }

  Future<void> _saveAuthBody(Map<String, dynamic> body) async {
    final data = Map<String, dynamic>.from(body['data'] as Map);
    final user = Map<String, dynamic>.from(data['user'] as Map);
    final access = data['accessToken'] as String;
    final refresh = data['refreshToken'] as String;
    await _storage.saveSession(
      accessToken: access,
      refreshToken: refresh,
      user: user,
    );
    state = AuthSession(accessToken: access, refreshToken: refresh, user: user);
    await ref.read(socketManagerProvider).connect();
  }

  Future<void> refreshProfile() async {
    final body = await _api.getJson('/api/v1/auth/me');
    final user = Map<String, dynamic>.from(body['data'] as Map);
    final access = await _storage.getAccessToken();
    final refresh = await _storage.getRefreshToken();
    if (access != null && refresh != null) {
      await _storage.saveSession(accessToken: access, refreshToken: refresh, user: user);
      state = AuthSession(accessToken: access, refreshToken: refresh, user: user);
    }
  }

  Future<void> logout() async {
    final refresh = await _storage.getRefreshToken();
    try {
      if (refresh != null) {
        await _api.postJson('/api/v1/auth/logout', data: {'refreshToken': refresh});
      }
    } on DioException {
      // Local logout is still required if the server is unavailable.
    }
    await ref.read(socketManagerProvider).disconnect();
    final accountId = state?.userId.toString();
    await _storage.clear();
    if (accountId != null) await ref.read(databaseProvider).clearAccount(accountId);
    state = null;
  }
}
