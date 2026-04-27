import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const brandName = 'FixFo';
const brandApiBaseUrl = 'https://user.fixfo.shop';
const brandProfileLabel = '$brandName Cloud';

const _sessionEmailKey = 'brand.session.email';
const _sessionNameKey = 'brand.session.name';
const _sessionSubscribeUrlKey = 'brand.session.subscribeUrl';

class BrandSession {
  final String email;
  final String name;
  final String subscribeUrl;

  const BrandSession({
    required this.email,
    required this.name,
    required this.subscribeUrl,
  });

  bool get hasSubscription => subscribeUrl.isNotEmpty;
}

class BrandAuthException implements Exception {
  final String message;

  const BrandAuthException(this.message);

  @override
  String toString() => message;
}

class BrandAuthClient {
  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: brandApiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  Future<BrandSession?> getSavedSession() async {
    final prefs = await SharedPreferences.getInstance();
    final email = prefs.getString(_sessionEmailKey);
    final name = prefs.getString(_sessionNameKey);
    final subscribeUrl = prefs.getString(_sessionSubscribeUrlKey);
    if (email == null || name == null || subscribeUrl == null) return null;
    return BrandSession(email: email, name: name, subscribeUrl: subscribeUrl);
  }

  Future<BrandSession> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/mobile/login',
        data: {'email': email, 'password': password},
      );
      final data = response.data ?? {};
      final user = data['user'] as Map<String, dynamic>?;
      final subscription = data['subscription'] as Map<String, dynamic>?;
      final subscribeUrl = subscription?['subscribeUrl'] as String?;

      if (user == null) {
        throw const BrandAuthException('登录返回数据异常');
      }
      if (subscribeUrl == null || subscribeUrl.isEmpty) {
        throw const BrandAuthException('账号暂无有效订阅，请先在网站购买或领取试用');
      }

      final session = BrandSession(
        email: (user['email'] as String?) ?? email,
        name: (user['name'] as String?) ?? brandName,
        subscribeUrl: subscribeUrl,
      );
      await saveSession(session);
      return session;
    } on DioException catch (error) {
      final data = error.response?.data;
      if (data is Map && data['error'] is String) {
        throw BrandAuthException(data['error'] as String);
      }
      throw const BrandAuthException('网络异常，请检查连接后重试');
    }
  }

  Future<void> saveSession(BrandSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionEmailKey, session.email);
    await prefs.setString(_sessionNameKey, session.name);
    await prefs.setString(_sessionSubscribeUrlKey, session.subscribeUrl);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionEmailKey);
    await prefs.remove(_sessionNameKey);
    await prefs.remove(_sessionSubscribeUrlKey);
  }
}
