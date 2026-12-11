import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiClient {
  ApiClient() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await _secureStorage.read(key: 'access_token');
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio dio = Dio(
    BaseOptions(
      baseUrl: _baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _configuredBaseUrl = String.fromEnvironment(
    'MADABANK_API_URL',
  );
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (kIsWeb) return Uri.base.origin;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'http://10.0.2.2:8000',
      _ => 'http://127.0.0.1:8000',
    };
  }

  Future<String> login(String username, String password) async {
    final response = await dio.post(
      '/api/auth/token/',
      data: {'username': username, 'password': password},
    );
    final data = response.data;
    if (data is! Map ||
        data['access'] is! String ||
        data['refresh'] is! String) {
      throw const FormatException(
        'La réponse de connexion ne contient pas les jetons attendus.',
      );
    }
    await _secureStorage.write(key: 'access_token', value: data['access']);
    await _secureStorage.write(key: 'refresh_token', value: data['refresh']);
    try {
      return await currentRole();
    } on DioException {
      await clearLocalSession();
      rethrow;
    } on FormatException {
      await clearLocalSession();
      rethrow;
    }
  }

  Future<String> currentRole() async {
    final response = await get('/api/auth/me/');
    final data = response.data;
    if (data is! Map || data['role'] is! String) {
      throw const FormatException(
        'Le profil serveur ne contient pas de rôle valide.',
      );
    }
    final role = data['role'] as String;
    if (role != 'client' && role != 'admin') {
      throw const FormatException(
        'Le rôle du compte ne donne accès à aucun espace MadaBank.',
      );
    }
    return role;
  }

  Future<Response> register(Map<String, dynamic> data) =>
      dio.post('/api/auth/register/', data: data);

  Future<Response> requestPasswordReset({
    required String method,
    String? email,
    String? phone,
  }) => dio.post(
    '/api/auth/password-reset/request/',
    data: {'method': method, 'email': ?email, 'phone': ?phone},
  );

  Future<Response> confirmPasswordReset({
    required String uid,
    required String token,
    required String newPassword,
    required String confirmPassword,
  }) => dio.post(
    '/api/auth/password-reset/confirm/',
    data: {
      'uid': uid,
      'token': token,
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    },
  );

  Future<Response> changePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) => dio.post(
    '/api/auth/password/',
    data: {
      'old_password': oldPassword,
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    },
  );

  Future<bool> hasSession() async =>
      (await _secureStorage.read(key: 'access_token'))?.isNotEmpty ?? false;

  Future<void> clearLocalSession() async {
    await _secureStorage.delete(key: 'access_token');
    await _secureStorage.delete(key: 'refresh_token');
  }

  Future<Response> get(String path, {Map<String, dynamic>? query}) =>
      dio.get(path, queryParameters: query);

  Future<Response> post(String path, Map<String, dynamic> data) =>
      dio.post(path, data: data);

  Future<Response> postLongRunning(String path, Map<String, dynamic> data) =>
      dio.post(
        path,
        data: data,
        options: Options(receiveTimeout: const Duration(seconds: 50)),
      );

  Future<Response> patch(String path, Map<String, dynamic> data) =>
      dio.patch(path, data: data);

  Future<Response> patchLongRunning(String path, Map<String, dynamic> data) =>
      dio.patch(
        path,
        data: data,
        options: Options(receiveTimeout: const Duration(seconds: 50)),
      );

  Future<Response> delete(String path) => dio.delete(path);

  Future<void> logout() async {
    final refresh = await _secureStorage.read(key: 'refresh_token');
    try {
      if (refresh != null && refresh.isNotEmpty) {
        await dio.post('/api/auth/logout/', data: {'refresh': refresh});
      }
    } finally {
      await clearLocalSession();
    }
  }
}
