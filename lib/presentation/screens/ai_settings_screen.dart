import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/ai/ai_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/ai_chat_provider.dart';
import '../../providers/app_provider.dart';

/// Connect AI providers and pick the model. Opened from Settings and from the chat.
class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiSettingsScreen()));

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  final _keyCtrls = {
    AiProviderId.gemini: TextEditingController(),
    AiProviderId.openrouter: TextEditingController(),
  };
  final Map<AiProviderId, bool> _working = {};
  bool _loadingModels = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadModels());
  }

  @override
  void dispose() {
    for (final c in _keyCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppColors.coral : AppColors.emerald,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _loadModels() async {
    final ai = context.read<AiChatProvider>();
    if (!ai.isConnected(ai.provider)) return;
    setState(() => _loadingModels = true);
    try {
      await ai.loadModels(ai.provider);
    } catch (e) {
      _snack('$e', error: true);
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  Future<void> _saveKey(AiProviderId p) async {
    final key = _keyCtrls[p]!.text.trim();
    if (key.isEmpty) return;
    setState(() => _working[p] = true);
    try {
      await context.read<AiChatProvider>().connectKey(p, key);
      _keyCtrls[p]!.clear();
      _snack('${p.label} connected.');
    } catch (e) {
      _snack('Key not accepted: $e', error: true);
    } finally {
      if (mounted) setState(() => _working[p] = false);
    }
  }

  Future<void> _signInChatGpt() async {
    final ai = context.read<AiChatProvider>();
    final status = ValueNotifier<String>('Starting...');
    final pasted = Completer<String>();
    final pasteCtrl = TextEditingController();
    var dialogOpen = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Continue with ChatGPT'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<String>(
                valueListenable: status,
                builder: (_, s, __) => Row(children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s)),
                ]),
              ),
              const SizedBox(height: 16),
              Text(
                'Sign in in the browser and allow "Use your ChatGPT plan". If the browser doesn\'t come back to the app, copy the page address and paste it here:',
                style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: pasteCtrl,
                decoration: const InputDecoration(hintText: 'http://127.0.0.1:1455/auth/callback?...', isDense: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (!pasted.isCompleted) pasted.complete('cancel');
              dialogOpen = false;
              Navigator.pop(ctx);
            },
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (pasteCtrl.text.trim().isNotEmpty && !pasted.isCompleted) pasted.complete(pasteCtrl.text.trim());
            },
            child: const Text('Use pasted link'),
          ),
        ],
      ),
    );

    try {
      await ai.signInChatGpt(onStatus: (s) => status.value = s, pastedUrl: pasted);
      _snack('Signed in with ChatGPT.');
    } catch (e) {
      if (dialogOpen) _snack('$e', error: true);
    } finally {
      if (dialogOpen && mounted) Navigator.of(context, rootNavigator: true).pop();
      status.dispose();
    }
  }

  Future<void> _pickModel(AiChatProvider ai) async {
    final models = ai.modelsFor(ai.provider);
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => _ModelPicker(models: models, current: ai.model),
    );
    if (picked != null) await ai.setModel(ai.provider, picked);
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.watch<AiChatProvider>();
    final app = context.watch<AppProvider>();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('AI Assistant'),
        backgroundColor: AppColors.surface,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Connect', style: AppTypography.heading3),
          const SizedBox(height: 4),
          Text('Your keys and sign-ins stay on this phone (encrypted). Your money data is only sent to the AI you pick, when you chat.',
              style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: 12),

          // ChatGPT
          _card(
            icon: Icons.chat_bubble_outline,
            title: 'ChatGPT',
            subtitle: ai.isConnected(AiProviderId.chatgpt)
                ? 'Signed in${ai.chatgptEmail != null ? ' as ${ai.chatgptEmail}' : ''}'
                : AiProviderId.chatgpt.connectHint,
            connected: ai.isConnected(AiProviderId.chatgpt),
            child: ai.isConnected(AiProviderId.chatgpt)
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: () => ai.disconnect(AiProviderId.chatgpt), child: const Text('Sign out')),
                  )
                : SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _signInChatGpt,
                      icon: const Icon(Icons.login, size: 18),
                      label: const Text('Continue with ChatGPT'),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.black, foregroundColor: Colors.white),
                    ),
                  ),
          ),

          for (final p in [AiProviderId.gemini, AiProviderId.openrouter])
            _card(
              icon: p == AiProviderId.gemini ? Icons.auto_awesome_outlined : Icons.hub_outlined,
              title: p.label,
              subtitle: ai.isConnected(p) ? 'Connected' : p.connectHint,
              connected: ai.isConnected(p),
              child: ai.isConnected(p)
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(onPressed: () => ai.disconnect(p), child: const Text('Remove key')),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _keyCtrls[p],
                          obscureText: true,
                          decoration: InputDecoration(
                            hintText: 'Paste ${p.label} API key',
                            isDense: true,
                            filled: true,
                            fillColor: AppColors.surfaceSecondary,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(children: [
                          Flexible(
                            child: TextButton.icon(
                              onPressed: () => launchUrl(Uri.parse(p.keyUrl!), mode: LaunchMode.externalApplication),
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: Text(p == AiProviderId.gemini ? 'Get a free key' : 'Get a key', overflow: TextOverflow.ellipsis),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _working[p] == true ? null : () => _saveKey(p),
                            child: _working[p] == true
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Connect'),
                          ),
                        ]),
                      ],
                    ),
            ),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.cobaltLight, borderRadius: BorderRadius.circular(12)),
            child: Text(
              'Want Claude? Connect OpenRouter and pick an "anthropic/claude-…" model. Signing in with a Claude account isn\'t available on phones.',
              style: AppTypography.caption.copyWith(color: AppColors.cobalt),
            ),
          ),

          const SizedBox(height: 24),
          Text('Use for chat', style: AppTypography.heading3),
          const SizedBox(height: 8),
          if (!ai.hasAnyConnection)
            Text('Connect one of the above first.', style: AppTypography.caption.copyWith(color: AppColors.textMuted))
          else ...[
            Wrap(
              spacing: 8,
              children: [
                for (final p in AiProviderId.values.where(ai.isConnected))
                  ChoiceChip(
                    label: Text(p.label),
                    selected: ai.provider == p,
                    onSelected: (_) async {
                      await ai.setProvider(p);
                      _loadModels();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Model'),
              subtitle: Text(ai.model, style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: _loadingModels
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.chevron_right),
              onTap: _loadingModels ? null : () => _pickModel(ai),
            ),
          ],

          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Read replies aloud'),
            value: app.aiVoiceEnabled,
            onChanged: app.setAiVoiceEnabled,
          ),
        ],
      ),
    );
  }

  Widget _card({required IconData icon, required String title, required String subtitle, required bool connected, required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: connected ? AppColors.emerald : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 20, color: connected ? AppColors.emerald : AppColors.textSecondary),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: AppTypography.bodyBold)),
            if (connected) const Icon(Icons.check_circle, size: 18, color: AppColors.emerald),
          ]),
          const SizedBox(height: 4),
          Text(subtitle, style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _ModelPicker extends StatefulWidget {
  final List<String> models;
  final String current;
  const _ModelPicker({required this.models, required this.current});

  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.models.where((m) => m.toLowerCase().contains(_q.toLowerCase())).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: widget.models.length > 15,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search models', isDense: true),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(
                  dense: true,
                  title: Text(list[i]),
                  trailing: list[i] == widget.current ? const Icon(Icons.check, color: AppColors.emerald) : null,
                  onTap: () => Navigator.pop(context, list[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
