import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:politicsstatements/redesign/resources/rest_client.dart';
import 'package:flutter/foundation.dart';

class ApiKeyService {
  static final ApiKeyService _instance = ApiKeyService._internal();
  factory ApiKeyService() => _instance;
  ApiKeyService._internal();

  String? _apiKey;
  bool _isInitialized = false;

  String? get apiKey => _apiKey;
  bool get isInitialized => _isInitialized;

  /// The admin API key is never stored in the app or in Firestore. A signed-in
  /// admin exchanges their Firebase ID token for it at /admin/api-key; everyone
  /// else simply has no key (public features don't need one).
  Future<void> initialize() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _apiKey = null;
      _isInitialized = false;
      return;
    }
    try {
      final idToken = await user.getIdToken();
      final r = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 20)))
          .post('$baseUrl/admin/api-key', data: {'idToken': idToken});
      _apiKey = r.data['apiKey'] as String?;
      _isInitialized = _apiKey != null;
      if (kDebugMode) print('API key received for admin: $_isInitialized');
    } catch (e) {
      // 403 = signed in but not an admin
      _apiKey = null;
      _isInitialized = false;
      if (kDebugMode) print('No admin API key: $e');
    }
  }

  void clear() {
    _apiKey = null;
    _isInitialized = false;
  }

  Future<void> waitForInitialization() async {
    if (_isInitialized) return;
    
    int attempts = 0;
    const maxAttempts = 30;
    const delayDuration = Duration(milliseconds: 100);
    
    while (!_isInitialized && attempts < maxAttempts) {
      await Future.delayed(delayDuration);
      attempts++;
    }
    
    if (!_isInitialized) {
      throw Exception('API key service not initialized after waiting');
    }
  }
} 