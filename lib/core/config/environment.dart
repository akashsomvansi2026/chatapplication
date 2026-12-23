abstract final class Environment {
  static const flavor = String.fromEnvironment('ENV', defaultValue: 'development');

  static String get baseUrl {
    if (flavor == 'production') {
      return const String.fromEnvironment('API_BASE_URL', defaultValue: 'https://api.example.com');
    }
    if (flavor == 'staging') {
      return const String.fromEnvironment('API_BASE_URL', defaultValue: 'https://staging.example.com');
    }
    return const String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:5000');
  }

  static String get socketUrl => baseUrl;
}
