import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../data/local/db_helper.dart';
import 'ai_models.dart';

/// Saved ChatGPT sign-in (OAuth tokens).
class ChatGptSession {
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String clientId;
  final String accountId;
  final String? email;

  ChatGptSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.clientId,
    required this.accountId,
    this.email,
  });

  bool get isExpiring => DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 2)));

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt.toIso8601String(),
        'clientId': clientId,
        'accountId': accountId,
        'email': email,
      };

  factory ChatGptSession.fromJson(Map<String, dynamic> j) => ChatGptSession(
        accessToken: j['accessToken'] as String,
        refreshToken: j['refreshToken'] as String,
        expiresAt: DateTime.parse(j['expiresAt'] as String),
        clientId: j['clientId'] as String,
        accountId: j['accountId'] as String,
        email: j['email'] as String?,
      );
}

/// Keys and tokens live in the phone's secure storage (Android Keystore),
/// never in the SQLite database or backups.
class AiCredentials {
  static final AiCredentials instance = AiCredentials._();
  AiCredentials._();

  final _store = const FlutterSecureStorage();

  static String _keyName(AiProviderId p) => 'ai_key_${p.name}';
  static const _chatgptKey = 'ai_chatgpt_session';
  static const _hostIdKey = 'ai_chatgpt_host_id';
  static const _registrationKey = 'ai_chatgpt_registration';

  /// One-time move of the old Gemini key out of the plain settings table.
  /// The old value is only cleared after it's safely in secure storage.
  Future<void> migrateLegacyGeminiKey() async {
    final legacy = (await DbHelper.instance.getSetting('gemini_api_key'))?.trim() ?? '';
    if (legacy.isEmpty) return;
    final existing = await getApiKey(AiProviderId.gemini);
    if (existing == null || existing.isEmpty) {
      await setApiKey(AiProviderId.gemini, legacy);
    }
    final saved = await getApiKey(AiProviderId.gemini);
    if (saved != null && saved.isNotEmpty) {
      await DbHelper.instance.setSetting('gemini_api_key', '');
    }
  }

  Future<String?> getApiKey(AiProviderId p) async {
    try {
      return await _store.read(key: _keyName(p));
    } catch (_) {
      return null;
    }
  }

  Future<void> setApiKey(AiProviderId p, String? key) async {
    final v = key?.trim() ?? '';
    if (v.isEmpty) {
      await _store.delete(key: _keyName(p));
    } else {
      await _store.write(key: _keyName(p), value: v);
    }
  }

  Future<ChatGptSession?> getChatGpt() async {
    try {
      final raw = await _store.read(key: _chatgptKey);
      return raw == null ? null : ChatGptSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> setChatGpt(ChatGptSession? s) async {
    if (s == null) {
      await _store.delete(key: _chatgptKey);
    } else {
      await _store.write(key: _chatgptKey, value: jsonEncode(s.toJson()));
    }
  }

  Future<String?> read(String key) => _store.read(key: key);
  Future<void> write(String key, String value) => _store.write(key: key, value: value);
  Future<void> delete(String key) => _store.delete(key: key);

  String get hostIdKey => _hostIdKey;
  String get registrationKey => _registrationKey;
}
