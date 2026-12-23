import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureSessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;
  static const _accessToken = 'access_token';
  static const _refreshToken = 'refresh_token';
  static const _user = 'current_user';

  Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    required Map<String, dynamic> user,
  }) async {
    await _storage.write(key: _accessToken, value: accessToken);
    await _storage.write(key: _refreshToken, value: refreshToken);
    await _storage.write(
      key: _user,
      value: Uri(queryParameters: user.map((k, v) => MapEntry(k, '$v'))).query,
    );
  }

  Future<String?> getAccessToken() => _storage.read(key: _accessToken);
  Future<String?> getRefreshToken() => _storage.read(key: _refreshToken);
  Future<Map<String, dynamic>?> getUser() async {
    final value = await _storage.read(key: _user);
    if (value == null) return null;
    final parts = Uri.splitQueryString(value);
    return parts.map((key, value) => MapEntry(key, value));
  }

  Future<void> clear() async {
    await _storage.delete(key: _accessToken);
    await _storage.delete(key: _refreshToken);
    await _storage.delete(key: _user);
  }
}
