class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.user,
  });
  final String accessToken;
  final String refreshToken;
  final Map<String, dynamic> user;

  int get userId => int.parse('${user['id']}');
  String get name => '${user['name'] ?? ''}';
  String get email => '${user['email'] ?? ''}';
  String get phone => '${user['phone'] ?? ''}';
}
