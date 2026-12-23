import 'dart:async';

import 'package:dio/dio.dart';

import '../config/environment.dart';
import '../storage/secure_session_storage.dart';

class ApiClient {
  ApiClient(this.storage) : dio = Dio(BaseOptions(
          baseUrl: Environment.baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          headers: {'Accept': 'application/json'},
        )) {
    dio.interceptors.add(_AuthInterceptor(storage, dio));
  }

  final SecureSessionStorage storage;
  final Dio dio;

  Future<Map<String, dynamic>> getJson(String path, {Map<String, dynamic>? query}) async {
    final response = await dio.get(path, queryParameters: query);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> postJson(String path, {Object? data}) async {
    final response = await dio.post(path, data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> patchJson(String path, {Object? data}) async {
    final response = await dio.patch(path, data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> deleteJson(String path, {Object? data}) async {
    final response = await dio.delete(path, data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }
}

class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this.storage, this.dio);

  final SecureSessionStorage storage;
  final Dio dio;
  Completer<String?>? _refreshCompleter;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final token = await storage.getAccessToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final status = err.response?.statusCode;
    if (status != 401 || err.requestOptions.extra['_retried'] == true) {
      return handler.next(err);
    }

    try {
      final newToken = await _refreshToken();
      if (newToken == null) return handler.next(err);
      final request = err.requestOptions;
      request.extra['_retried'] = true;
      request.headers['Authorization'] = 'Bearer $newToken';
      final response = await dio.fetch<Map<String, dynamic>>(request);
      return handler.resolve(response);
    } on DioException {
      return handler.next(err);
    }
  }

  Future<String?> _refreshToken() async {
    if (_refreshCompleter != null) return _refreshCompleter!.future;
    final completer = Completer<String?>();
    _refreshCompleter = completer;
    try {
      final refreshToken = await storage.getRefreshToken();
      if (refreshToken == null) {
        completer.complete(null);
        return null;
      }
      final response = await dio.post(
        '/api/v1/auth/refresh',
        data: {'refreshToken': refreshToken},
        options: Options(headers: {'Authorization': null}),
      );
      final data = Map<String, dynamic>.from(response.data['data'] as Map);
      final accessToken = data['accessToken'] as String;
      final nextRefresh = data['refreshToken'] as String;
      final user = await storage.getUser();
      await storage.saveSession(
        accessToken: accessToken,
        refreshToken: nextRefresh,
        user: user ?? const {},
      );
      completer.complete(accessToken);
      return accessToken;
    } catch (_) {
      await storage.clear();
      completer.complete(null);
      return null;
    } finally {
      _refreshCompleter = null;
    }
  }
}
