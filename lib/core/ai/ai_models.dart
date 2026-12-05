import 'dart:convert';
import 'dart:typed_data';

/// The three ways to reach a model.
enum AiProviderId { chatgpt, gemini, openrouter }

extension AiProviderInfo on AiProviderId {
  String get label => switch (this) {
        AiProviderId.chatgpt => 'ChatGPT',
        AiProviderId.gemini => 'Gemini',
        AiProviderId.openrouter => 'OpenRouter',
      };

  /// How the user connects.
  String get connectHint => switch (this) {
        AiProviderId.chatgpt => 'Sign in with your ChatGPT account. Uses your ChatGPT plan.',
        AiProviderId.gemini => 'Free API key from Google AI Studio.',
        AiProviderId.openrouter => 'One key for Claude, GPT, Gemini and more.',
      };

  String? get keyUrl => switch (this) {
        AiProviderId.chatgpt => null,
        AiProviderId.gemini => 'https://aistudio.google.com/apikey',
        AiProviderId.openrouter => 'https://openrouter.ai/settings/keys',
      };

  /// Fast default, used until the live model list loads.
  String get defaultModel => switch (this) {
        AiProviderId.chatgpt => 'gpt-6-luna',
        AiProviderId.gemini => 'gemini-3.5-flash',
        AiProviderId.openrouter => 'anthropic/claude-haiku-5.5',
      };
}

/// A file the user attached (statement photo, PDF, Excel, CSV...).
class AiAttachment {
  final String name;
  final String mimeType;
  final Uint8List bytes;

  /// For spreadsheets/CSV: the rows converted to text on the device.
  final String? extractedText;

  AiAttachment({required this.name, required this.mimeType, required this.bytes, this.extractedText});

  bool get isImage => mimeType.startsWith('image/');
  bool get isPdf => mimeType == 'application/pdf';
  bool get isText => extractedText != null;
  String get base64Data => base64Encode(bytes);
  String get dataUrl => 'data:$mimeType;base64,$base64Data';
}

/// A tool call the model asked for.
class AiToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> args;

  /// Provider-specific raw item, echoed back so the follow-up request matches.
  final Map<String, dynamic>? raw;

  AiToolCall({required this.id, required this.name, required this.args, this.raw});
}

/// One message in the provider-neutral conversation sent to the model.
class AiTurn {
  final String role; // 'user' | 'assistant' | 'tool'
  final String text;
  final List<AiAttachment> attachments;
  final List<AiToolCall> toolCalls; // assistant only
  final String? toolCallId; // tool only
  final String? toolName; // tool only

  AiTurn.user(this.text, {this.attachments = const []})
      : role = 'user',
        toolCalls = const [],
        toolCallId = null,
        toolName = null;

  AiTurn.assistant(this.text, {this.toolCalls = const []})
      : role = 'assistant',
        attachments = const [],
        toolCallId = null,
        toolName = null;

  AiTurn.tool({required String callId, required String name, required String result})
      : role = 'tool',
        text = result,
        attachments = const [],
        toolCalls = const [],
        toolCallId = callId,
        toolName = name;
}

/// What one model request returned.
class AiReply {
  final String text;
  final List<AiToolCall> toolCalls;
  AiReply(this.text, this.toolCalls);
}

/// A tool the model can call. [parameters] is a JSON schema object.
class AiToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;
  const AiToolSpec(this.name, this.description, this.parameters);
}

class AiException implements Exception {
  final String message;
  final bool needsReconnect;

  /// The service was overloaded or didn't answer: another model may work.
  final bool busy;
  AiException(this.message, {this.needsReconnect = false, this.busy = false});
  @override
  String toString() => message;
}
