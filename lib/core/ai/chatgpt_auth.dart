import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'ai_credentials.dart';
import 'ai_models.dart';

/// "Continue with ChatGPT": OpenAI's sign-in for open-source apps
/// (dynamic client registration + PKCE, loopback redirect). The resulting
/// token spends the user's ChatGPT plan on api.openai.com/v1/responses.
class ChatGptAuth {
  static const _issuer = 'https://auth.openai.com';
  static const _authorizeUrl = '$_issuer/api/accounts/authorize';
  static const _tokenUrl = '$_issuer/api/accounts/oauth/token';
  static const _revokeUrl = '$_issuer/api/accounts/oauth/revoke';
  static const _registrationClientId = 'dynamic_agent_client';
  static const _agentName = 'Actual Track';
  static const resource = 'https://api.openai.com/v1';
  static const _planScope = 'chatgpt.tokens.use.direct';
  static const _scopes = 'openid profile email offline_access resource.invoke $_planScope';
  static const _callbackPath = '/auth/callback';
  static const _preferredPort = 1455;

  static final _rng = Random.secure();

  static String _b64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  static String _randomHex(int n) => List.generate(n, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  static Future<String> _hostId() async {
    final store = AiCredentials.instance;
    final existing = await store.read(store.hostIdKey);
    if (existing != null && existing.startsWith('urn:uuid:')) return existing;
    final b = List<int>.generate(16, (_) => _rng.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    final id = 'urn:uuid:${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
    await store.write(store.hostIdKey, id);
    return id;
  }

  /// Runs the browser sign-in. [onStatus] gets progress text; [pastedUrl]
  /// lets the UI hand over the callback URL if the redirect can't reach the app.
  static Future<ChatGptSession> signIn({
    required void Function(String) onStatus,
    Completer<String>? pastedUrl,
  }) async {
    final store = AiCredentials.instance;
    final hostId = await _hostId();
    Map<String, dynamic>? registration;
    try {
      final raw = await store.read(store.registrationKey);
      if (raw != null) registration = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    final knownClientId = registration?['clientId'] as String?;

    final verifierBytes = List<int>.generate(32, (_) => _rng.nextInt(256));
    final verifier = _b64url(verifierBytes);
    final challenge = _b64url(sha256.convert(ascii.encode(verifier)).bytes);
    final state = _randomHex(16);
    final nonce = _randomHex(16);

    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, _preferredPort);
    } catch (_) {
      if (knownClientId == null) {
        throw AiException('Port $_preferredPort is busy. Close other apps signing in to ChatGPT and try again.');
      }
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }

    final redirectUri = 'http://127.0.0.1:${server.port}$_callbackPath';
    final callback = Completer<Map<String, String>>();

    server.listen((req) async {
      if (req.uri.path != _callbackPath) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final q = req.uri.queryParameters;
      if (q['state'] != state) {
        req.response.statusCode = 400;
        req.response.write('State mismatch');
        await req.response.close();
        return;
      }
      req.response.headers.contentType = ContentType.html;
      req.response.write('<html><body style="font-family:sans-serif;text-align:center;padding-top:40px">'
          '<h2>You\'re signed in to Actual Track.</h2><p>Go back to the app.</p></body></html>');
      await req.response.close();
      if (!callback.isCompleted) callback.complete(q);
    });

    pastedUrl?.future.then((text) {
      final uri = Uri.tryParse(text.trim());
      final q = uri?.queryParameters ?? const <String, String>{};
      if (callback.isCompleted) return;
      if (q['state'] != state) {
        callback.completeError(AiException('That link is from a different sign-in. Start again.'));
      } else {
        callback.complete(q);
      }
    });

    final params = <String, String>{
      'client_id': knownClientId ?? _registrationClientId,
      if (knownClientId == null) 'agent_name_hint': _agentName,
      'ext_agent_host_id': hostId,
      'response_type': 'code',
      'redirect_uri': redirectUri,
      'scope': _scopes,
      'resource': resource,
      'state': state,
      'nonce': nonce,
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
    };
    final url = Uri.parse(_authorizeUrl).replace(queryParameters: params);

    try {
      onStatus('Opening ChatGPT sign-in in your browser...');
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!opened) throw AiException('Could not open the browser.');
      onStatus('Waiting for you to finish signing in...');

      final q = await callback.future.timeout(const Duration(minutes: 5),
          onTimeout: () => throw AiException('Sign-in timed out. Try again.'));

      if (q['error'] != null) {
        if (q['error'] == 'access_denied') {
          throw AiException('ChatGPT plan use was not allowed. Allow "Use your ChatGPT plan" when signing in.');
        }
        throw AiException('ChatGPT sign-in failed: ${q['error_description'] ?? q['error']}');
      }
      final code = q['code'];
      if (code == null) throw AiException('ChatGPT sign-in returned no code.');
      final issued = q['client_id'];
      if (knownClientId != null && issued != null && issued != knownClientId) {
        throw AiException('ChatGPT returned a different app registration. Start the sign-in again.');
      }
      final clientId = knownClientId ?? issued;
      if (clientId == null || clientId == _registrationClientId) {
        throw AiException("ChatGPT didn't finish registering the app. Start the sign-in again.");
      }

      onStatus('Finishing sign-in...');
      final res = await http.post(Uri.parse(_tokenUrl), body: {
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirectUri,
        'resource': resource,
      }).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw AiException('ChatGPT sign-in failed (${res.statusCode}). Try again.');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final scopes = (data['scope'] as String? ?? '').split(RegExp(r'\s+'));
      final claims = _jwtClaims(data['id_token'] as String? ?? '');
      if (claims['nonce'] != null && claims['nonce'] != nonce) {
        throw AiException('ChatGPT sign-in check failed. Try again.');
      }
      final subject = claims['sub']?.toString() ?? '';
      if (subject.isEmpty) throw AiException('ChatGPT sign-in returned no account.');

      final session = ChatGptSession(
        accessToken: data['access_token'] as String,
        refreshToken: data['refresh_token'] as String,
        expiresAt: DateTime.now().add(Duration(seconds: (data['expires_in'] as num?)?.toInt() ?? 3600)),
        clientId: clientId,
        accountId: subject,
        email: claims['email']?.toString(),
      );

      if (!scopes.contains(_planScope)) {
        await revoke(session);
        throw AiException('ChatGPT plan use was not allowed. Allow "Use your ChatGPT plan" when signing in.');
      }
      if (registration != null && registration['subject'] != subject) {
        await store.delete(store.registrationKey);
        await revoke(session);
        throw AiException('That was a different ChatGPT account. Sign in again to connect it.');
      }
      if (registration == null) {
        await store.write(store.registrationKey, jsonEncode({'clientId': clientId, 'subject': subject}));
      }
      await store.setChatGpt(session);
      return session;
    } finally {
      await server.close(force: true);
    }
  }

  /// A valid session, refreshed if it's about to expire.
  static Future<ChatGptSession> validSession() async {
    final s = await AiCredentials.instance.getChatGpt();
    if (s == null) throw AiException('Sign in with ChatGPT first.', needsReconnect: true);
    if (!s.isExpiring) return s;
    final res = await http.post(Uri.parse(_tokenUrl), body: {
      'grant_type': 'refresh_token',
      'client_id': s.clientId,
      'refresh_token': s.refreshToken,
      'resource': resource,
    }).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw AiException('Your ChatGPT sign-in expired. Sign in again.', needsReconnect: true);
    }
    final d = jsonDecode(res.body) as Map<String, dynamic>;
    final fresh = ChatGptSession(
      accessToken: d['access_token'] as String,
      refreshToken: (d['refresh_token'] as String?) ?? s.refreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: (d['expires_in'] as num?)?.toInt() ?? 3600)),
      clientId: s.clientId,
      accountId: s.accountId,
      email: s.email,
    );
    await AiCredentials.instance.setChatGpt(fresh);
    return fresh;
  }

  static Future<void> revoke(ChatGptSession s) async {
    try {
      await http.post(Uri.parse(_revokeUrl), body: {
        'token': s.refreshToken,
        'token_type_hint': 'refresh_token',
        'client_id': s.clientId,
      }).timeout(const Duration(seconds: 15));
    } catch (_) {}
  }

  static Future<void> signOut() async {
    final s = await AiCredentials.instance.getChatGpt();
    if (s != null) await revoke(s);
    await AiCredentials.instance.setChatGpt(null);
  }

  static Map<String, dynamic> _jwtClaims(String jwt) {
    final parts = jwt.split('.');
    if (parts.length < 2) return {};
    try {
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      return jsonDecode(payload) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }
}
