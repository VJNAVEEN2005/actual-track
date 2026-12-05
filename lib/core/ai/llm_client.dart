import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'ai_credentials.dart';
import 'ai_models.dart';
import 'chatgpt_auth.dart';

/// One kept-alive HTTP client for every AI request (no new TLS handshake each time).
final http.Client _http = http.Client();

abstract class LlmClient {
  /// Sends the conversation and streams text through [onText].
  Future<AiReply> send({
    required String model,
    required String system,
    required List<AiTurn> turns,
    List<AiToolSpec> tools = const [],
    void Function(String delta)? onText,
    bool jsonOutput = false,
    int maxTokens = 2048,
  });

  Future<List<String>> listModels();

  static LlmClient forProvider(AiProviderId p) => switch (p) {
        AiProviderId.chatgpt => ChatGptClient(),
        AiProviderId.gemini => GeminiClient(),
        AiProviderId.openrouter => OpenRouterClient(),
      };
}

/// Reads a server-sent-events stream and yields each `data:` payload.
Stream<String> _sse(http.StreamedResponse res) async* {
  final buffer = StringBuffer();
  await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.startsWith('data:')) {
      buffer.write(line.substring(5).trimLeft());
    } else if (line.isEmpty && buffer.isNotEmpty) {
      final data = buffer.toString();
      buffer.clear();
      if (data != '[DONE]') yield data;
    }
  }
  if (buffer.isNotEmpty && buffer.toString() != '[DONE]') yield buffer.toString();
}

Future<http.StreamedResponse> _post(Uri url, Map<String, String> headers, Object body) async {
  final req = http.Request('POST', url)
    ..headers.addAll({'Content-Type': 'application/json', ...headers})
    ..body = jsonEncode(body);
  try {
    return await _http.send(req).timeout(const Duration(seconds: 60));
  } on TimeoutException {
    throw AiException('The AI took too long to answer. Try again, or pick another model.', busy: true);
  } catch (e) {
    throw AiException('Could not reach the AI service. Check your internet connection.');
  }
}

Future<Never> _fail(String who, http.StreamedResponse res) async {
  final body = await res.stream.bytesToString().catchError((_) => '');
  String msg = body;
  String code = '';
  try {
    final j = jsonDecode(body);
    final e = j is List ? j.first['error'] : j['error'];
    if (e is Map) {
      msg = (e['message'] ?? msg).toString();
      code = (e['code'] ?? e['status'] ?? '').toString();
    } else if (e is String) {
      msg = (j['error_description'] ?? e).toString();
    }
  } catch (_) {}
  if (msg.length > 300) msg = '${msg.substring(0, 300)}...';
  if (code.contains('subscription_sharing_usage_limit')) {
    throw AiException("You've reached your ChatGPT plan's limit for this app. Raise it at chatgpt.com/settings/usage or switch provider.");
  }
  if (code.contains('subscription_sharing_user_not_eligible')) {
    throw AiException("Your ChatGPT plan can't be used in other apps. Use Gemini or OpenRouter instead.");
  }
  switch (res.statusCode) {
    case 401:
    case 403:
      throw AiException('$who rejected the sign-in/key. Reconnect it in Settings → AI Assistant.', needsReconnect: true);
    case 404:
      throw AiException('$who: this model isn\'t available. Pick another model. ($msg)');
    case 429:
      throw AiException('$who: rate limit or quota reached. Wait a bit or pick another model.', busy: true);
    case 500:
    case 502:
    case 503:
    case 504:
      throw AiException('$who is busy right now. Try again in a moment, or pick another model.', busy: true);
    default:
      throw AiException('$who error ${res.statusCode}: $msg');
  }
}

Map<String, dynamic> _safeArgs(String raw) {
  if (raw.trim().isEmpty) return {};
  try {
    final v = jsonDecode(raw);
    return v is Map<String, dynamic> ? v : {};
  } catch (_) {
    return {};
  }
}

// ---------------------------------------------------------------- Gemini

class GeminiClient implements LlmClient {
  static const _base = 'https://generativelanguage.googleapis.com/v1beta';

  Future<String> _key() async {
    final k = await AiCredentials.instance.getApiKey(AiProviderId.gemini);
    if (k == null || k.isEmpty) throw AiException('Add your Gemini API key in Settings → AI Assistant.', needsReconnect: true);
    return k;
  }

  /// Gemini wants OpenAPI-style upper-case type names.
  static dynamic _schema(dynamic s) {
    if (s is Map) {
      return s.map((k, v) => MapEntry(k, k == 'type' && v is String ? v.toUpperCase() : _schema(v)));
    }
    if (s is List) return s.map(_schema).toList();
    return s;
  }

  List<Map<String, dynamic>> _contents(List<AiTurn> turns) {
    final out = <Map<String, dynamic>>[];
    for (final t in turns) {
      if (t.role == 'user') {
        out.add({
          'role': 'user',
          'parts': [
            for (final a in t.attachments)
              if (a.isText)
                {'text': 'File "${a.name}":\n${a.extractedText}'}
              else
                {'inline_data': {'mime_type': a.mimeType, 'data': a.base64Data}},
            if (t.text.isNotEmpty) {'text': t.text},
          ],
        });
      } else if (t.role == 'assistant') {
        out.add({
          'role': 'model',
          'parts': [
            if (t.text.isNotEmpty) {'text': t.text},
            for (final c in t.toolCalls) c.raw ?? {'functionCall': {'name': c.name, 'args': c.args}},
          ],
        });
      } else {
        // Tool results go back as functionResponse parts; merge consecutive ones.
        final part = {
          'functionResponse': {'name': t.toolName, 'response': {'result': t.text}},
        };
        if (out.isNotEmpty && out.last['role'] == 'user' && (out.last['parts'] as List).every((p) => p is Map && p.containsKey('functionResponse'))) {
          (out.last['parts'] as List).add(part);
        } else {
          out.add({'role': 'user', 'parts': [part]});
        }
      }
    }
    return out;
  }

  @override
  Future<AiReply> send({
    required String model,
    required String system,
    required List<AiTurn> turns,
    List<AiToolSpec> tools = const [],
    void Function(String delta)? onText,
    bool jsonOutput = false,
    int maxTokens = 2048,
  }) async {
    final key = await _key();
    final body = {
      'systemInstruction': {'parts': [{'text': system}]},
      'contents': _contents(turns),
      if (tools.isNotEmpty)
        'tools': [
          {
            'functionDeclarations': [
              for (final t in tools) {'name': t.name, 'description': t.description, 'parameters': _schema(t.parameters)},
            ],
          },
        ],
      'generationConfig': {
        'temperature': 0.2,
        'maxOutputTokens': maxTokens,
        if (jsonOutput) 'responseMimeType': 'application/json',
      },
    };
    final res = await _post(Uri.parse('$_base/models/$model:streamGenerateContent?alt=sse'), {'x-goog-api-key': key}, body);
    if (res.statusCode != 200) await _fail('Gemini', res);

    final text = StringBuffer();
    final calls = <AiToolCall>[];
    await for (final data in _sse(res)) {
      final j = jsonDecode(data) as Map<String, dynamic>;
      final parts = (j['candidates']?[0]?['content']?['parts'] as List?) ?? const [];
      for (final p in parts) {
        if (p is! Map) continue;
        if (p['text'] != null && p['thought'] != true) {
          final d = p['text'] as String;
          text.write(d);
          onText?.call(d);
        }
        if (p['functionCall'] != null) {
          final fc = p['functionCall'] as Map;
          calls.add(AiToolCall(
            id: 'g${calls.length}_${DateTime.now().microsecondsSinceEpoch}',
            name: fc['name'] as String,
            args: Map<String, dynamic>.from((fc['args'] as Map?) ?? {}),
            raw: Map<String, dynamic>.from(p), // keeps thoughtSignature for Gemini 3
          ));
        }
      }
    }
    return AiReply(text.toString(), calls);
  }

  @override
  Future<List<String>> listModels() async {
    final key = await _key();
    final res = await _http.get(Uri.parse('$_base/models?pageSize=200'), headers: {'x-goog-api-key': key}).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw AiException('Gemini key check failed (${res.statusCode}).', needsReconnect: res.statusCode == 400 || res.statusCode == 403);
    final models = (jsonDecode(res.body)['models'] as List?) ?? [];
    return models
        .where((m) => ((m['supportedGenerationMethods'] as List?) ?? []).contains('generateContent'))
        .map((m) => (m['name'] as String).replaceFirst('models/', ''))
        .where((id) => id.startsWith('gemini') && !id.contains('embedding') && !id.contains('tts') && !id.contains('image'))
        .toList()
      ..sort((a, b) => b.compareTo(a));
  }
}

// ---------------------------------------------------------------- OpenRouter

class OpenRouterClient implements LlmClient {
  static const _base = 'https://openrouter.ai/api/v1';

  Future<String> _key() async {
    final k = await AiCredentials.instance.getApiKey(AiProviderId.openrouter);
    if (k == null || k.isEmpty) throw AiException('Add your OpenRouter API key in Settings → AI Assistant.', needsReconnect: true);
    return k;
  }

  List<Map<String, dynamic>> _messages(String system, List<AiTurn> turns) => [
        {'role': 'system', 'content': system},
        for (final t in turns)
          if (t.role == 'user')
            {
              'role': 'user',
              'content': [
                for (final a in t.attachments)
                  if (a.isText)
                    {'type': 'text', 'text': 'File "${a.name}":\n${a.extractedText}'}
                  else if (a.isImage)
                    {'type': 'image_url', 'image_url': {'url': a.dataUrl}}
                  else
                    {'type': 'file', 'file': {'filename': a.name, 'file_data': a.dataUrl}},
                if (t.text.isNotEmpty) {'type': 'text', 'text': t.text},
              ],
            }
          else if (t.role == 'assistant')
            {
              'role': 'assistant',
              'content': t.text,
              if (t.toolCalls.isNotEmpty)
                'tool_calls': [
                  for (final c in t.toolCalls)
                    {'id': c.id, 'type': 'function', 'function': {'name': c.name, 'arguments': jsonEncode(c.args)}},
                ],
            }
          else
            {'role': 'tool', 'tool_call_id': t.toolCallId, 'content': t.text},
      ];

  @override
  Future<AiReply> send({
    required String model,
    required String system,
    required List<AiTurn> turns,
    List<AiToolSpec> tools = const [],
    void Function(String delta)? onText,
    bool jsonOutput = false,
    int maxTokens = 2048,
  }) async {
    final key = await _key();
    final body = {
      'model': model,
      'stream': true,
      'max_tokens': maxTokens,
      'temperature': 0.2,
      'messages': _messages(system, turns),
      if (tools.isNotEmpty)
        'tools': [
          for (final t in tools)
            {'type': 'function', 'function': {'name': t.name, 'description': t.description, 'parameters': t.parameters}},
        ],
      if (jsonOutput) 'response_format': {'type': 'json_object'},
    };
    final res = await _post(Uri.parse('$_base/chat/completions'), {
      'Authorization': 'Bearer $key',
      'X-Title': 'Actual Track',
    }, body);
    if (res.statusCode != 200) await _fail('OpenRouter', res);

    final text = StringBuffer();
    final pending = <int, Map<String, dynamic>>{};
    await for (final data in _sse(res)) {
      final j = jsonDecode(data) as Map<String, dynamic>;
      if (j['error'] != null) throw AiException('OpenRouter: ${j['error']['message'] ?? j['error']}');
      final delta = j['choices']?[0]?['delta'] as Map<String, dynamic>?;
      if (delta == null) continue;
      final c = delta['content'];
      if (c is String && c.isNotEmpty) {
        text.write(c);
        onText?.call(c);
      }
      for (final tc in (delta['tool_calls'] as List?) ?? const []) {
        final i = (tc['index'] as num?)?.toInt() ?? 0;
        final p = pending.putIfAbsent(i, () => {'id': '', 'name': '', 'args': StringBuffer()});
        if (tc['id'] != null) p['id'] = tc['id'];
        final f = tc['function'] as Map?;
        if (f?['name'] != null) p['name'] = (p['name'] as String) + (f!['name'] as String);
        if (f?['arguments'] != null) (p['args'] as StringBuffer).write(f!['arguments']);
      }
    }
    final calls = [
      for (final p in pending.values)
        AiToolCall(
          id: (p['id'] as String).isEmpty ? 'call_${DateTime.now().microsecondsSinceEpoch}' : p['id'] as String,
          name: p['name'] as String,
          args: _safeArgs((p['args'] as StringBuffer).toString()),
        ),
    ];
    return AiReply(text.toString(), calls);
  }

  @override
  Future<List<String>> listModels() async {
    final key = await _key();
    // Validates the key as a side effect.
    final check = await _http.get(Uri.parse('$_base/key'), headers: {'Authorization': 'Bearer $key'}).timeout(const Duration(seconds: 20));
    if (check.statusCode == 401) throw AiException('OpenRouter rejected this key.', needsReconnect: true);
    final res = await _http.get(Uri.parse('$_base/models')).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw AiException('Could not load OpenRouter models (${res.statusCode}).');
    final models = (jsonDecode(res.body)['data'] as List?) ?? [];
    final ids = models
        .where((m) => ((m['supported_parameters'] as List?) ?? []).contains('tools') && !(m['id'] as String).endsWith(':batch'))
        .map((m) => m['id'] as String)
        .toList();
    // Claude, GPT and Gemini first, newest-looking names first.
    int rank(String id) => id.startsWith('anthropic/') ? 0 : id.startsWith('openai/') ? 1 : id.startsWith('google/') ? 2 : 3;
    ids.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : b.compareTo(a);
    });
    return ids;
  }
}

// ---------------------------------------------------------------- ChatGPT plan (Responses API)

class ChatGptClient implements LlmClient {
  static const _base = ChatGptAuth.resource;
  static const _namespace = 'actualtrack';

  List<Map<String, dynamic>> _input(List<AiTurn> turns) {
    final out = <Map<String, dynamic>>[];
    for (final t in turns) {
      if (t.role == 'user') {
        out.add({
          'role': 'user',
          'content': [
            for (final a in t.attachments)
              if (a.isText)
                {'type': 'input_text', 'text': 'File "${a.name}":\n${a.extractedText}'}
              else if (a.isImage)
                {'type': 'input_image', 'image_url': a.dataUrl}
              else
                {'type': 'input_file', 'filename': a.name, 'file_data': a.dataUrl},
            if (t.text.isNotEmpty) {'type': 'input_text', 'text': t.text},
          ],
        });
      } else if (t.role == 'assistant') {
        if (t.text.isNotEmpty) {
          out.add({
            'role': 'assistant',
            'content': [{'type': 'output_text', 'text': t.text}],
          });
        }
        for (final c in t.toolCalls) {
          out.add(c.raw ??
              {'type': 'function_call', 'call_id': c.id, 'name': c.name, 'arguments': jsonEncode(c.args)});
        }
      } else {
        out.add({'type': 'function_call_output', 'call_id': t.toolCallId, 'output': t.text});
      }
    }
    return out;
  }

  @override
  Future<AiReply> send({
    required String model,
    required String system,
    required List<AiTurn> turns,
    List<AiToolSpec> tools = const [],
    void Function(String delta)? onText,
    bool jsonOutput = false,
    int maxTokens = 2048,
  }) async {
    final s = await ChatGptAuth.validSession();
    final body = {
      'model': model,
      'store': false,
      'stream': true,
      'instructions': system,
      'input': _input(turns),
      if (tools.isNotEmpty) ...{
        'tool_choice': 'auto',
        'parallel_tool_calls': true,
        'tools': [
          {
            'type': 'namespace',
            'name': _namespace,
            'description': "Actual Track's tools for the user's budget and transactions.",
            'tools': [
              for (final t in tools)
                {'type': 'function', 'name': t.name, 'description': t.description, 'parameters': t.parameters, 'strict': false},
            ],
          },
        ],
      },
      'reasoning': {'effort': 'low'},
      'prompt_cache_key': 'actualtrack',
    };
    final res = await _post(Uri.parse('$_base/responses'), {
      'Authorization': 'Bearer ${s.accessToken}',
      'Accept': 'text/event-stream',
    }, body);
    if (res.statusCode != 200) await _fail('ChatGPT', res);

    final text = StringBuffer();
    final calls = <AiToolCall>[];
    await for (final data in _sse(res)) {
      final j = jsonDecode(data) as Map<String, dynamic>;
      switch (j['type']) {
        case 'response.output_text.delta':
          final d = j['delta'] as String? ?? '';
          text.write(d);
          onText?.call(d);
        case 'response.output_item.done':
          final item = j['item'] as Map<String, dynamic>?;
          if (item?['type'] == 'function_call') {
            var name = item!['name'] as String;
            if (name.startsWith('$_namespace.')) name = name.substring(_namespace.length + 1);
            final raw = Map<String, dynamic>.from(item)
              ..remove('id')
              ..remove('status');
            calls.add(AiToolCall(
              id: item['call_id'] as String,
              name: name,
              args: _safeArgs(item['arguments'] as String? ?? ''),
              raw: raw,
            ));
          }
        case 'response.failed':
        case 'error':
          final e = j['response']?['error'] ?? j['error'] ?? j;
          final code = (e is Map ? e['code'] : '')?.toString() ?? '';
          if (code.contains('usage_limit')) {
            throw AiException("You've reached your ChatGPT plan's limit for this app. Raise it at chatgpt.com/settings/usage or switch provider.");
          }
          throw AiException('ChatGPT: ${e is Map ? e['message'] ?? code : e}');
      }
    }
    return AiReply(text.toString(), calls);
  }

  @override
  Future<List<String>> listModels() async {
    final s = await ChatGptAuth.validSession();
    final res = await _http.get(Uri.parse('$_base/models'), headers: {'Authorization': 'Bearer ${s.accessToken}'}).timeout(const Duration(seconds: 20));
    if (res.statusCode == 401) throw AiException('Your ChatGPT sign-in expired. Sign in again.', needsReconnect: true);
    if (res.statusCode != 200) throw AiException('Could not load ChatGPT models (${res.statusCode}).');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (j['models'] as List?) ?? (j['data'] as List?) ?? [];
    return list
        .where((m) => (m['visibility'] ?? 'list') == 'list')
        .map((m) => (m['slug'] ?? m['id']) as String)
        .toList();
  }
}
