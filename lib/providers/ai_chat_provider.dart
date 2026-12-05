import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../core/ai/ai_credentials.dart';
import '../core/ai/ai_models.dart';
import '../core/ai/chatgpt_auth.dart';
import '../core/ai/finance_tools.dart';
import '../core/ai/llm_client.dart';
import '../core/ai/statement_import.dart';
import '../data/local/db_helper.dart';
import 'app_provider.dart';

/// One bubble in the chat.
class ChatEntry {
  final String id;
  final String role; // 'user' | 'assistant'
  String text;
  final DateTime time;
  final List<String> files;
  final List<Proposal> proposals;
  final List<String> charts;
  StatementResult? statement; // not persisted
  bool statementImported;
  bool isError;
  bool streaming;

  ChatEntry({
    required this.id,
    required this.role,
    this.text = '',
    DateTime? time,
    List<String>? files,
    List<Proposal>? proposals,
    List<String>? charts,
    this.statement,
    this.statementImported = false,
    this.isError = false,
    this.streaming = false,
  })  : time = time ?? DateTime.now(),
        files = files ?? [],
        proposals = proposals ?? [],
        charts = charts ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'text': text,
        'time': time.toIso8601String(),
        'files': files,
        'proposals': proposals.map((p) => p.toJson()).toList(),
        'charts': charts,
        'imported': statementImported,
        'error': isError,
      };

  factory ChatEntry.fromJson(Map<String, dynamic> j) => ChatEntry(
        id: j['id'] as String,
        role: j['role'] as String,
        text: j['text'] as String? ?? '',
        time: DateTime.tryParse(j['time'] as String? ?? ''),
        files: List<String>.from(j['files'] as List? ?? const []),
        proposals: [for (final p in (j['proposals'] as List? ?? const [])) Proposal.fromJson(Map<String, dynamic>.from(p as Map))],
        charts: List<String>.from(j['charts'] as List? ?? const []),
        statementImported: j['imported'] == true,
        isError: j['error'] == true,
      );
}

class AiChatProvider extends ChangeNotifier {
  static const _historyKey = 'ai_chat_v2';
  static const _maxSaved = 80;

  AppProvider? _app;
  void attach(AppProvider app) => _app = app;

  AiProviderId _provider = AiProviderId.gemini;
  final Map<AiProviderId, String> _models = {};
  final Map<AiProviderId, bool> _connected = {for (final p in AiProviderId.values) p: false};
  final Map<AiProviderId, List<String>> _modelLists = {};
  String? _chatgptEmail;

  final List<ChatEntry> _entries = [];
  bool _busy = false;
  String? _status;
  bool _ready = false;

  AiProviderId get provider => _provider;
  String get model => _models[_provider] ?? _provider.defaultModel;
  String modelFor(AiProviderId p) => _models[p] ?? p.defaultModel;
  bool isConnected(AiProviderId p) => _connected[p] ?? false;
  bool get hasAnyConnection => _connected.values.any((v) => v);
  List<String> modelsFor(AiProviderId p) => _modelLists[p] ?? [modelFor(p)];
  String? get chatgptEmail => _chatgptEmail;
  List<ChatEntry> get entries => _entries;
  bool get busy => _busy;
  String? get status => _status;
  bool get ready => _ready;

  Future<void> init() async {
    // Secure storage can fail on some phones (e.g. after a backup restore);
    // the chat must still open, just without saved logins.
    try {
      await _load();
    } catch (e) {
      debugPrint('AI setup failed: $e');
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> _load() async {
    try {
      await AiCredentials.instance.migrateLegacyGeminiKey();
    } catch (e) {
      debugPrint('Key migration failed: $e');
    }
    final db = DbHelper.instance;
    for (final p in AiProviderId.values) {
      final m = await db.getSetting('ai_model_${p.name}');
      if (m != null && m.isNotEmpty) _models[p] = m;
    }
    // Carry over the model picked in the old Gemini-only screen.
    final legacyModel = await db.getSetting('gemini_model');
    if (_models[AiProviderId.gemini] == null && legacyModel != null && legacyModel.isNotEmpty) {
      _models[AiProviderId.gemini] = legacyModel;
    }
    try {
      await refreshConnections();
    } catch (e) {
      debugPrint('Reading saved logins failed: $e');
    }
    final saved = await db.getSetting('ai_provider');
    final savedId = AiProviderId.values.where((p) => p.name == saved).firstOrNull;
    _provider = savedId ?? AiProviderId.values.firstWhere(isConnected, orElse: () => AiProviderId.gemini);

    try {
      final raw = await db.getSetting(_historyKey);
      if (raw != null && raw.isNotEmpty) {
        _entries.addAll([for (final e in jsonDecode(raw) as List) ChatEntry.fromJson(Map<String, dynamic>.from(e as Map))]);
      }
    } catch (_) {}
  }

  Future<void> refreshConnections() async {
    final c = AiCredentials.instance;
    final s = await c.getChatGpt();
    _connected[AiProviderId.chatgpt] = s != null;
    _chatgptEmail = s?.email;
    _connected[AiProviderId.gemini] = ((await c.getApiKey(AiProviderId.gemini)) ?? '').isNotEmpty;
    _connected[AiProviderId.openrouter] = ((await c.getApiKey(AiProviderId.openrouter)) ?? '').isNotEmpty;
    notifyListeners();
  }

  Future<void> setProvider(AiProviderId p) async {
    _provider = p;
    await DbHelper.instance.setSetting('ai_provider', p.name);
    notifyListeners();
  }

  Future<void> setModel(AiProviderId p, String m) async {
    _models[p] = m;
    await DbHelper.instance.setSetting('ai_model_${p.name}', m);
    notifyListeners();
  }

  /// Loads the live model list (also checks the key / sign-in works).
  Future<List<String>> loadModels(AiProviderId p) async {
    final list = await LlmClient.forProvider(p).listModels();
    if (list.isNotEmpty) {
      _modelLists[p] = list;
      if (!list.contains(modelFor(p))) {
        // Saved model no longer offered: use the provider's fast default if present, else the first.
        await setModel(p, list.contains(p.defaultModel) ? p.defaultModel : list.first);
      }
    }
    notifyListeners();
    return list;
  }

  /// Saves an API key after checking it with a real request.
  Future<void> connectKey(AiProviderId p, String key) async {
    final old = await AiCredentials.instance.getApiKey(p);
    await AiCredentials.instance.setApiKey(p, key);
    try {
      await loadModels(p);
    } catch (e) {
      await AiCredentials.instance.setApiKey(p, old); // keep the previous working key
      rethrow;
    }
    await refreshConnections();
    if (!isConnected(_provider)) await setProvider(p);
  }

  Future<void> signInChatGpt({required void Function(String) onStatus, Completer<String>? pastedUrl}) async {
    await ChatGptAuth.signIn(onStatus: onStatus, pastedUrl: pastedUrl);
    await refreshConnections();
    try {
      await loadModels(AiProviderId.chatgpt);
    } catch (_) {}
    if (!isConnected(_provider) || _provider != AiProviderId.chatgpt) await setProvider(AiProviderId.chatgpt);
  }

  Future<void> disconnect(AiProviderId p) async {
    if (p == AiProviderId.chatgpt) {
      await ChatGptAuth.signOut();
    } else {
      await AiCredentials.instance.setApiKey(p, null);
    }
    _modelLists.remove(p);
    await refreshConnections();
  }

  // ---------------------------------------------------------------- chat

  Future<void> _save() async {
    final keep = _entries.length > _maxSaved ? _entries.sublist(_entries.length - _maxSaved) : _entries;
    await DbHelper.instance.setSetting(_historyKey, jsonEncode(keep.where((e) => !e.streaming).map((e) => e.toJson()).toList()));
  }

  Future<void> clearChat() async {
    _entries.clear();
    await _save();
    notifyListeners();
  }

  String _id() => DateTime.now().microsecondsSinceEpoch.toString();

  String _systemPrompt(AppProvider p) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return '''
You are Actual AI inside Actual Track, a zero-based envelope budgeting app. Currency: ${p.currencySymbol}. Today is $today.
Accounts: ${p.accounts.map((a) => a.name).join(', ')}.
Envelopes: ${p.categories.map((c) => c.name).join(', ')}.

How to work:
- For any question about balances, spending or envelopes, call get_overview / search_transactions / spending_breakdown first. Never invent numbers.
- To add, edit or delete anything, call the matching tool. The app shows the user a card with Confirm / Cancel; nothing is saved until they confirm. Never say something is saved or done.
- Use existing account and envelope names when they fit. Only use a new name if nothing fits; the card tells the user it will be created.
- To edit or delete, find the transaction id with search_transactions first. If several match, ask which one.
- Use show_chart when a picture helps (cash flow, spending split, envelopes, investments).
- Replies: short, friendly, Markdown, bold key amounts. Answer in the user's language.
''';
  }

  /// Earlier conversation as plain turns (proposal outcomes included as notes).
  List<AiTurn> _history() {
    final turns = <AiTurn>[];
    final recent = _entries.length > 20 ? _entries.sublist(_entries.length - 20) : _entries;
    for (final e in recent) {
      if (e.streaming || e.isError) continue;
      if (e.role == 'user') {
        turns.add(AiTurn.user(e.text.isEmpty && e.files.isNotEmpty ? '[Uploaded ${e.files.join(', ')}]' : e.text));
      } else {
        final notes = [
          for (final pr in e.proposals) '[${pr.title}: ${pr.status.name}${pr.resultNote != null ? ' — ${pr.resultNote}' : ''}]',
          if (e.statement != null || e.statementImported) '[Statement review ${e.statementImported ? 'imported' : 'shown to user'}]',
        ];
        final text = [e.text, ...notes].where((s) => s.isNotEmpty).join('\n');
        if (text.isNotEmpty) turns.add(AiTurn.assistant(text));
      }
    }
    return turns;
  }

  Future<void> send(String text, {List<AiAttachment> attachments = const []}) async {
    final app = _app;
    if (app == null || _busy) return;
    if (text.trim().isEmpty && attachments.isEmpty) return;

    final history = _history();
    _entries.add(ChatEntry(id: _id(), role: 'user', text: text.trim(), files: attachments.map((a) => a.name).toList()));
    final reply = ChatEntry(id: _id(), role: 'assistant', streaming: true);
    _entries.add(reply);
    _busy = true;
    notifyListeners();

    try {
      if (!isConnected(_provider)) {
        throw AiException('Connect an AI first: Settings → AI Assistant (ChatGPT sign-in, Gemini or OpenRouter).', needsReconnect: true);
      }
      final client = LlmClient.forProvider(_provider);
      Future<void> run(String m) => attachments.isNotEmpty
          ? _readStatements(client, app, attachments, text.trim(), reply, m)
          : _runAgent(client, app, history, text.trim(), reply, m);
      final fallback = _provider.defaultModel;
      try {
        await run(model);
      } on AiException catch (e) {
        // Picked model overloaded or silent: answer with the default model instead of failing.
        if (!e.busy || model == fallback || reply.proposals.isNotEmpty) rethrow;
        reply.text = '';
        reply.charts.clear();
        _status = '$model is busy, trying $fallback...';
        notifyListeners();
        await run(fallback);
        reply.text += '\n\n_$model was busy, so $fallback answered._';
      }
    } on AiException catch (e) {
      reply.text = '${reply.text.isEmpty ? '' : '${reply.text}\n\n'}⚠️ ${e.message}';
      reply.isError = reply.proposals.isEmpty && reply.charts.isEmpty;
    } catch (e) {
      reply.text = '⚠️ Something went wrong: $e';
      reply.isError = true;
    } finally {
      reply.streaming = false;
      _busy = false;
      _status = null;
      notifyListeners();
      await _save();
    }
  }

  Timer? _flush;
  void _scheduleNotify() {
    // Coalesce streamed tokens into ~20 UI updates per second.
    _flush ??= Timer(const Duration(milliseconds: 50), () {
      _flush = null;
      notifyListeners();
    });
  }

  Future<void> _runAgent(LlmClient client, AppProvider app, List<AiTurn> history, String text, ChatEntry reply, String model) async {
    final turns = [...history, AiTurn.user(text)];
    final system = _systemPrompt(app);
    for (var round = 0; round < 6; round++) {
      _status = round == 0 ? 'Thinking...' : 'Checking your data...';
      notifyListeners();
      if (reply.text.isNotEmpty && !reply.text.endsWith('\n')) reply.text += '\n\n';
      final res = await client.send(
        model: model,
        system: system,
        turns: turns,
        tools: financeTools,
        onText: (d) {
          _status = null;
          reply.text += d;
          _scheduleNotify();
        },
      );
      if (res.toolCalls.isEmpty) return;

      turns.add(AiTurn.assistant(res.text, toolCalls: res.toolCalls));
      var needsModel = false;
      for (final call in res.toolCalls) {
        String result;
        if (call.name == 'show_chart') {
          final kind = (call.args['kind'] as String?) ?? 'cashflow';
          if (!reply.charts.contains(kind)) reply.charts.add(kind);
          result = 'Chart shown.';
        } else if (isWriteTool(call.name)) {
          final err = validateProposal(app, call.name, call.args);
          if (err != null) {
            result = 'Not shown: $err';
            needsModel = true;
          } else {
            reply.proposals.add(Proposal(id: '${reply.id}_${reply.proposals.length}', type: call.name, args: call.args));
            result = 'Shown to the user as a card with Confirm/Cancel. Not saved yet. Do not call it again.';
          }
        } else {
          result = runReadTool(app, call.name, call.args);
          needsModel = true;
        }
        turns.add(AiTurn.tool(callId: call.id, name: call.name, result: result));
      }
      notifyListeners();
      // Only changes/charts requested: the cards speak for themselves, skip another round trip.
      if (!needsModel) {
        if (reply.text.trim().isEmpty && reply.proposals.isNotEmpty) {
          reply.text = 'Here\'s what I\'ll do. Check it and tap **Confirm** to save.';
        }
        return;
      }
    }
  }

  Future<void> _readStatements(LlmClient client, AppProvider app, List<AiAttachment> files, String note, ChatEntry reply, String model) async {
    final all = <ImportRow>[];
    String? hint;
    for (final f in files) {
      final r = await extractStatement(
        client: client,
        model: model,
        provider: app,
        file: f,
        userNote: note,
        onProgress: (s) {
          _status = s;
          notifyListeners();
        },
      );
      hint ??= r.accountHint;
      all.addAll(r.rows);
    }
    final result = StatementResult(files.map((f) => f.name).join(', '), hint, all);
    reply.statement = result;

    final newCount = all.where((r) => r.dup == DupStatus.newItem).length;
    final dupCount = all.where((r) => r.dup == DupStatus.duplicate).length;
    final possible = all.where((r) => r.dup == DupStatus.possible).length;
    final newCats = all.where((r) => !r.isIncome && r.category != null && findCategory(app, r.category) == null).map((r) => r.category!).toSet();
    final newAccs = all.where((r) => r.account != null && findAccount(app, r.account) == null).map((r) => r.account!).toSet();
    final spend = all.where((r) => !r.isIncome).fold(0.0, (s, r) => s + r.amount);
    final income = all.where((r) => r.isIncome).fold(0.0, (s, r) => s + r.amount);
    final sym = app.currencySymbol;

    reply.text = [
      'I found **${all.length} transactions** in *${result.fileName}*.',
      '• **$newCount new**${dupCount > 0 ? ' · $dupCount already in your ledger' : ''}${possible > 0 ? ' · $possible possible duplicates' : ''}',
      '• Spending **$sym${spend.toStringAsFixed(2)}** · Income **$sym${income.toStringAsFixed(2)}**',
      if (newAccs.isNotEmpty) '• New account to create: ${newAccs.map((a) => '**$a**').join(', ')}',
      if (newCats.isNotEmpty) '• New envelopes to create: ${newCats.map((c) => '**$c**').join(', ')}',
      '',
      'Nothing is saved yet. Tap **Review & import** to check each row, change categories, and choose what to add.',
    ].join('\n');
  }

  // ---------------------------------------------------------------- confirmations

  Future<String> confirmProposal(Proposal pr) async {
    final app = _app!;
    try {
      final note = await applyProposal(app, pr);
      pr.status = ProposalStatus.confirmed;
      pr.resultNote = note;
      return note;
    } catch (e) {
      pr.status = ProposalStatus.failed;
      pr.resultNote = 'Failed: $e';
      rethrow;
    } finally {
      notifyListeners();
      await _save();
    }
  }

  Future<void> cancelProposal(Proposal pr) async {
    pr.status = ProposalStatus.cancelled;
    notifyListeners();
    await _save();
  }

  Future<void> markStatementImported(ChatEntry e, String summary) async {
    e.statementImported = true;
    e.statement = null;
    e.text += '\n\n✅ $summary';
    notifyListeners();
    await _save();
  }

  @override
  void dispose() {
    _flush?.cancel();
    super.dispose();
  }
}
