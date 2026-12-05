import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/ai/ai_models.dart';
import '../../core/ai/finance_tools.dart';
import '../../core/ai/statement_import.dart';
import '../../core/openui/openui_models.dart';
import '../../core/openui/openui_renderer.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';
import '../../providers/ai_chat_provider.dart';
import '../../providers/app_provider.dart';
import 'ai_settings_screen.dart';
import 'statement_review_screen.dart';

class AiAdvisorScreen extends StatefulWidget {
  const AiAdvisorScreen({super.key});

  @override
  State<AiAdvisorScreen> createState() => _AiAdvisorScreenState();
}

class _AiAdvisorScreenState extends State<AiAdvisorScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<AiAttachment> _pending = [];
  bool _listening = false;
  String? _speakingId;
  int _lastCount = 0;
  bool _wasBusy = false;

  static const _suggestions = [
    'How much did I spend this month?',
    'Show my spending breakdown',
    'I spent ₹450 on lunch with cash',
    'Which envelopes are over budget?',
    'Move ₹5,000 from checking to savings',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    VoiceService.instance.stopSpeaking();
    super.dispose();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send([String? text]) async {
    final ai = context.read<AiChatProvider>();
    final msg = (text ?? _input.text).trim();
    if ((msg.isEmpty && _pending.isEmpty) || ai.busy) return;
    final files = List<AiAttachment>.from(_pending);
    _input.clear();
    setState(_pending.clear);
    FocusScope.of(context).unfocus();
    await ai.send(msg, attachments: files);
  }

  Future<void> _attach() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Add a statement or receipt', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, 'camera')),
            ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Photo from gallery'), onTap: () => Navigator.pop(ctx, 'gallery')),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('File (PDF, Excel, CSV)'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    try {
      if (choice == 'file') {
        final res = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf', 'xlsx', 'xls', 'csv', 'txt', 'jpg', 'jpeg', 'png', 'webp'],
          allowMultiple: true,
          withData: true,
        );
        for (final f in res?.files ?? const <PlatformFile>[]) {
          if (f.bytes == null) continue;
          if (f.size > 20 * 1024 * 1024) throw AiException('${f.name} is larger than 20 MB.');
          final a = attachmentFromFile(f.name, f.bytes!);
          setState(() => _pending.add(a));
        }
      } else {
        final img = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2200,
          imageQuality: 85,
        );
        if (img == null) return;
        final bytes = await img.readAsBytes();
        final name = img.name.contains('.') ? img.name : '${img.name}.jpg';
        setState(() => _pending.add(attachmentFromFile(name, bytes)));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.coral));
    }
  }

  void _toggleMic() {
    if (_listening) {
      VoiceService.instance.stopListening();
      setState(() => _listening = false);
      return;
    }
    VoiceService.instance.startListening(
      onResult: (t) => setState(() => _input.text = t),
      onDone: () {
        if (mounted) setState(() => _listening = false);
      },
    );
    setState(() => _listening = true);
  }

  void _speak(ChatEntry e) {
    if (_speakingId == e.id) {
      VoiceService.instance.stopSpeaking();
      setState(() => _speakingId = null);
    } else {
      VoiceService.instance.speak(e.text.replaceAll(RegExp(r'[*_#`>]'), ''));
      setState(() => _speakingId = e.id);
    }
  }

  Future<void> _confirm(Proposal pr) async {
    final ai = context.read<AiChatProvider>();
    try {
      final note = await ai.confirmProposal(pr);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✔ $note'), backgroundColor: AppColors.emerald, behavior: SnackBarBehavior.floating));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e'), backgroundColor: AppColors.coral));
    }
  }

  Future<void> _review(ChatEntry e) async {
    final result = e.statement;
    if (result == null) return;
    final summary = await StatementReviewScreen.open(context, result);
    if (summary != null && mounted) await context.read<AiChatProvider>().markStatementImported(e, summary);
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.watch<AiChatProvider>();
    final app = context.read<AppProvider>();

    // Auto-scroll while a reply streams in, and speak it when it finishes.
    if (ai.entries.length != _lastCount || ai.busy) {
      _lastCount = ai.entries.length;
      _toBottom();
    }
    if (_wasBusy && !ai.busy && ai.entries.isNotEmpty) {
      final last = ai.entries.last;
      if (app.aiVoiceEnabled && last.role == 'assistant' && !last.isError && last.text.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _speak(last));
      }
    }
    _wasBusy = ai.busy;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        top: MediaQuery.of(context).size.width >= 800,
        child: Column(
          children: [
            _topBar(ai),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: !ai.ready
                  ? const Center(child: CircularProgressIndicator())
                  : ai.entries.isEmpty
                      ? _emptyState(ai)
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                          itemCount: ai.entries.length,
                          itemBuilder: (_, i) => _bubble(ai, ai.entries[i]),
                        ),
            ),
            _composer(ai),
          ],
        ),
      ),
    );
  }

  Widget _topBar(AiChatProvider ai) {
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, color: AppColors.emerald, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => AiSettingsScreen.open(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Actual AI', style: AppTypography.heading3.copyWith(fontSize: 15)),
                  Row(children: [
                    Flexible(
                      child: Text(
                        ai.isConnected(ai.provider) ? '${ai.provider.label} · ${ai.model}' : 'Not connected · tap to set up',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 14, color: AppColors.textMuted),
                  ]),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'New chat',
            icon: const Icon(Icons.edit_note_rounded, color: AppColors.textSecondary),
            onPressed: ai.busy || ai.entries.isEmpty
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Start a new chat?'),
                        content: const Text('This clears the conversation only. Your transactions are not affected.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('New chat')),
                        ],
                      ),
                    );
                    if (ok == true) ai.clearChat();
                  },
          ),
          IconButton(
            tooltip: 'AI settings',
            icon: const Icon(Icons.tune_rounded, color: AppColors.textSecondary),
            onPressed: () => AiSettingsScreen.open(context),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(AiChatProvider ai) {
    final app = context.watch<AppProvider>();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 12),
        const Icon(Icons.auto_awesome, size: 40, color: AppColors.emerald),
        const SizedBox(height: 12),
        Text('Ask, add, or upload', textAlign: TextAlign.center, style: AppTypography.heading2.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text(
          'Spendable cash: ${Formatters.currency(app.liquidNetWorth)}\n'
          'Chat to add or edit anything, ask about your spending, or upload a bank statement (photo, PDF, Excel). '
          'I always show you what I\'ll change first. Nothing is saved until you confirm.',
          textAlign: TextAlign.center,
          style: AppTypography.caption.copyWith(color: AppColors.textSecondary, height: 1.5),
        ),
        const SizedBox(height: 20),
        if (!ai.hasAnyConnection)
          Center(
            child: ElevatedButton.icon(
              onPressed: () => AiSettingsScreen.open(context),
              icon: const Icon(Icons.link),
              label: const Text('Connect an AI'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.white),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final s in _suggestions)
                ActionChip(
                  label: Text(s.replaceAll('₹', Formatters.symbol), style: const TextStyle(fontSize: 12)),
                  backgroundColor: AppColors.surface,
                  side: const BorderSide(color: AppColors.border),
                  onPressed: () => _send(s.replaceAll('₹', Formatters.symbol)),
                ),
            ],
          ),
      ],
    );
  }

  Widget _bubble(AiChatProvider ai, ChatEntry e) {
    if (e.role == 'user') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.emerald,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final f in e.files)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.attach_file, size: 14, color: Colors.white70),
                  Flexible(child: Text(f, style: const TextStyle(color: Colors.white70, fontSize: 12), overflow: TextOverflow.ellipsis)),
                ]),
              if (e.text.isNotEmpty) Text(e.text, style: const TextStyle(color: Colors.white, fontSize: 14)),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12, right: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: e.isError ? AppColors.coralLight : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e.text.isNotEmpty)
            MarkdownBody(
              data: e.text,
              selectable: !e.streaming,
              styleSheet: MarkdownStyleSheet(
                p: AppTypography.body.copyWith(height: 1.45, fontSize: 14),
                strong: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                listBullet: const TextStyle(color: AppColors.emerald),
                tableBorder: TableBorder.all(color: AppColors.border),
              ),
            ),
          if (e.streaming)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.emerald)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(ai.status ?? 'Writing...',
                      style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontStyle: FontStyle.italic)),
                ),
              ]),
            ),
          for (final kind in e.charts) Padding(padding: const EdgeInsets.only(top: 8), child: OpenUiRenderer(node: _chartNode(kind, e.id))),
          for (final pr in e.proposals) _ProposalCard(proposal: pr, onConfirm: () => _confirm(pr), onCancel: () => ai.cancelProposal(pr)),
          if (e.statement != null && !e.statementImported)
            Padding(
              padding: const EdgeInsets.only(top: 10, right: 6),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _review(e),
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: const Text('Review & import'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.white),
                ),
              ),
            ),
          if (!e.streaming && !e.isError && e.text.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(Formatters.shortTime(e.time), style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  tooltip: _speakingId == e.id ? 'Stop' : 'Read aloud',
                  icon: Icon(_speakingId == e.id ? Icons.stop_circle_outlined : Icons.volume_up_outlined, color: AppColors.textMuted),
                  onPressed: () => _speak(e),
                ),
              ],
            ),
        ],
      ),
    );
  }

  OpenUiNode _chartNode(String kind, String id) => switch (kind) {
        'spending' => OpenUiDonutChartNode(id: '${id}_s', title: 'Spending by envelope'),
        'envelopes' => OpenUiEnvelopeGridNode(id: '${id}_e', title: 'Envelopes'),
        'investments' => OpenUiInvestmentCardNode(id: '${id}_i', title: 'Investments'),
        _ => OpenUiLineChartNode(id: '${id}_c', title: 'Cash flow this month', type: 'cashflow'),
      };

  Widget _composer(AiChatProvider ai) {
    final canSend = !ai.busy && ai.hasAnyConnection;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 8),
      decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_pending.isNotEmpty)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  children: [
                    for (final a in _pending)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InputChip(
                          avatar: Icon(a.isImage ? Icons.image_outlined : a.isPdf ? Icons.picture_as_pdf_outlined : Icons.table_chart_outlined, size: 16),
                          label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(a.name, overflow: TextOverflow.ellipsis)),
                          onDeleted: () => setState(() => _pending.remove(a)),
                        ),
                      ),
                  ],
                ),
              ),
            if (_listening)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text('Listening... tap the mic to stop', style: TextStyle(color: AppColors.coral, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Upload statement or receipt',
                  icon: const Icon(Icons.add_circle_outline, color: AppColors.emerald),
                  onPressed: canSend ? _attach : null,
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: _pending.isNotEmpty ? 'Add a note (optional)' : 'Ask or add a spend…',
                      hintMaxLines: 1,
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surfaceSecondary,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Voice',
                  icon: Icon(_listening ? Icons.mic : Icons.mic_none_rounded, color: _listening ? AppColors.coral : AppColors.textSecondary),
                  onPressed: _toggleMic,
                ),
                IconButton.filled(
                  tooltip: 'Send',
                  style: IconButton.styleFrom(backgroundColor: AppColors.emerald),
                  icon: ai.busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
                  onPressed: canSend ? () => _send() : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProposalCard extends StatefulWidget {
  final Proposal proposal;
  final Future<void> Function() onConfirm;
  final VoidCallback onCancel;
  const _ProposalCard({required this.proposal, required this.onConfirm, required this.onCancel});

  @override
  State<_ProposalCard> createState() => _ProposalCardState();
}

class _ProposalCardState extends State<_ProposalCard> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final pr = widget.proposal;
    final app = context.watch<AppProvider>();
    final lines = pr.status == ProposalStatus.pending ? describeProposal(app, pr) : const <String>[];
    final (statusText, statusColor) = switch (pr.status) {
      ProposalStatus.confirmed => ('✔ ${pr.resultNote ?? 'Saved'}', AppColors.emerald),
      ProposalStatus.cancelled => ('Cancelled. Nothing changed.', AppColors.textMuted),
      ProposalStatus.failed => (pr.resultNote ?? 'Failed', AppColors.coral),
      ProposalStatus.pending => ('', AppColors.textMuted),
    };
    final destructive = pr.type == 'delete_transaction';

    return Container(
      margin: const EdgeInsets.only(top: 10, right: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pr.status == ProposalStatus.pending ? (destructive ? AppColors.coral : AppColors.emerald) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(pr.title, style: AppTypography.bodyBold.copyWith(fontSize: 14)),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: l.contains('⚠') ? const Color(0xFFD97706) : l.startsWith('➕') ? AppColors.cobalt : AppColors.textPrimary,
                  )),
            ),
          const SizedBox(height: 8),
          if (pr.status == ProposalStatus.pending)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: _saving ? null : widget.onCancel, child: const Text('Cancel')),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: _saving
                      ? null
                      : () async {
                          setState(() => _saving = true);
                          await widget.onConfirm();
                          if (mounted) setState(() => _saving = false);
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: destructive ? AppColors.coral : AppColors.emerald,
                    foregroundColor: Colors.white,
                  ),
                  child: _saving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(destructive ? 'Delete' : 'Confirm'),
                ),
              ],
            )
          else
            Text(statusText, style: TextStyle(fontSize: 12, color: statusColor, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
