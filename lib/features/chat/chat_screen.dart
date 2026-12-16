import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:path/path.dart' as p;

import '../../core/app_core.dart';
import '../../core/engine/llm_engine.dart';
import '../../ui/theme.dart';
import 'chat_controller.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.core});

  final AppCore core;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _lastEntryCount = 0;

  @override
  void initState() {
    super.initState();
    widget.core.chat.approvalHandler = _askApproval;
  }

  @override
  void dispose() {
    widget.core.chat.approvalHandler = null;
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    await widget.core.chat.send(text);
  }

  Future<bool> _askApproval(String description) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.shield_outlined),
            SizedBox(width: 10),
            Text('Persetujuan diperlukan'),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: SingleChildScrollView(
            child: SelectableText(description, style: monoStyle(context, size: 12.5)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tolak'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Setuju'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.core,
      builder: (context, _) {
        final chat = widget.core.chat;
        _scheduleAutoScroll(chat.entries.length, chat.busy);

        return Column(
          children: [
            _Header(core: widget.core),
            Expanded(
              child: chat.entries.isEmpty
                  ? _EmptyState(
                      modelName: p.basename(widget.core.settings.modelPath),
                      onSuggestion: (text) {
                        _input.text = text;
                        _send();
                      },
                    )
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1000),
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                          itemCount: chat.entries.length,
                          itemBuilder: (context, index) =>
                              _entry(context, chat.entries[index]),
                        ),
                      ),
                    ),
            ),
            _Composer(
              controller: _input,
              chat: chat,
              onSend: _send,
            ),
          ],
        );
      },
    );
  }

  void _scheduleAutoScroll(int count, bool busy) {
    final countChanged = count != _lastEntryCount;
    _lastEntryCount = count;
    if (!countChanged && !busy) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final nearBottom = position.maxScrollExtent - position.pixels < 260;
      if (nearBottom) {
        _scroll.jumpTo(position.maxScrollExtent);
      }
    });
  }

  Widget _entry(BuildContext context, ChatEntry entry) {
    switch (entry.role) {
      case ChatRole.user:
        return _userBubble(context, entry);
      case ChatRole.assistant:
        return _assistantBubble(context, entry);
      case ChatRole.tool:
        return _toolCard(context, entry);
      case ChatRole.error:
        return _errorCard(context, entry);
    }
  }

  Widget _userBubble(BuildContext context, ChatEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 10, left: 80),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.16),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomLeft: Radius.circular(14),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: SelectableText(entry.content, style: const TextStyle(height: 1.45)),
      ),
    );
  }

  Widget _assistantBubble(BuildContext context, ChatEntry entry) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            margin: const EdgeInsets.only(top: 2, right: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [kBrand, Color(0xFF2F80ED)]),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.bolt, size: 18, color: Colors.black),
          ),
          Expanded(
            child: entry.content.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Text('berpikir…', style: TextStyle(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  )
                : MarkdownBody(
                    data: entry.content,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                      p: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
                      code: monoStyle(context).copyWith(
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                      codeblockDecoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      blockquoteDecoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: scheme.primary, width: 3),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _toolCard(BuildContext context, ChatEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final args = entry.args ?? const <String, dynamic>{};
    final argsText = args.isEmpty
        ? ''
        : args.entries
            .map((e) => '${e.key}: ${_preview(e.value)}')
            .join('\n');

    return Container(
      margin: const EdgeInsets.only(left: 42, top: 6, bottom: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.terminal, size: 16, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entry.tool ?? 'tool',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontFamily: 'Consolas'),
                ),
              ),
              if (entry.result == null)
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(Icons.check_circle_outline, size: 16, color: scheme.primary),
            ],
          ),
          if (argsText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _clip(argsText, 400),
                style: monoStyle(context, size: 12).copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (entry.result != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(10),
                    child: SelectableText(
                      _clip(entry.result!, 6000),
                      style: monoStyle(context, size: 12),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context, ChatEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 42, top: 6, bottom: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              entry.content,
              style: TextStyle(color: scheme.onErrorContainer, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  static String _preview(Object? value) {
    final text = value is String ? value : value.toString();
    final single = text.replaceAll('\n', ' ↵ ');
    return single.length <= 120 ? single : '${single.substring(0, 120)}…';
  }

  static String _clip(String text, int max) {
    if (text.length <= max) return text;
    return '${text.substring(0, max)}\n… (${text.length - max} karakter lagi)';
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.core});

  final AppCore core;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = core.engineStatus;
    final chat = core.chat;
    final model = core.settings.modelPath;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3))),
      ),
      child: Row(
        children: [
          _StatusPill(status: status),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  model.isEmpty ? 'Belum ada model dipilih' : p.basename(model),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  status.isReady
                      ? 'llama-server :${status.port} · workspace ${shortPath(core.settings.workspacePath, max: 48)}'
                      : (status.message.isEmpty ? 'Engine belum berjalan' : status.message),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (chat.lastFirstToken != null) ...[
            _MetricChip(
              icon: Icons.speed,
              label: 'TTFT ${chat.lastFirstToken!.inMilliseconds} ms',
              value: chat.lastTurn == null
                  ? null
                  : 'total ${(chat.lastTurn!.inMilliseconds / 1000).toStringAsFixed(1)} s',
            ),
            const SizedBox(width: 10),
          ],
          if (status.isBusy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          IconButton(
            tooltip: 'Percakapan baru',
            onPressed: chat.busy ? null : chat.clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          if (status.isReady) ...[
            IconButton(
              tooltip: 'Restart engine',
              onPressed: () => core.restartEngine(),
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Hentikan engine',
              onPressed: () => core.stopEngine(),
              icon: const Icon(Icons.power_settings_new),
            ),
          ] else
            FilledButton.tonalIcon(
              onPressed: status.isBusy ? null : () => core.startEngine(),
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('Start engine'),
            ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final EngineStatus status;

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (status.state) {
      EngineState.ready => (kBrand, 'READY'),
      EngineState.starting => (const Color(0xFFF2C94C), 'STARTING'),
      EngineState.stopping => (const Color(0xFFF2C94C), 'STOPPING'),
      EngineState.error => (const Color(0xFFEB5757), 'ERROR'),
      EngineState.stopped => (const Color(0xFF8A949C), 'STOPPED'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.icon, required this.label, this.value});

  final IconData icon;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.primary),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 11.5, fontFamily: 'Consolas')),
          if (value != null) ...[
            const SizedBox(width: 8),
            Text(
              value!,
              style: TextStyle(fontSize: 11.5, fontFamily: 'Consolas', color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.chat, required this.onSend});

  final TextEditingController controller;
  final ChatController chat;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = chat.canSend;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3))),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      enabled: !chat.busy,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      decoration: InputDecoration(
                        hintText: chat.busy
                            ? 'Agent sedang bekerja…'
                            : 'Tanya apa saja, atau minta agent mengubah file di workspace',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (chat.busy)
                    FilledButton.icon(
                      onPressed: chat.stop,
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      ),
                      icon: const Icon(Icons.stop, size: 18),
                      label: const Text('Stop'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: enabled ? onSend : null,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      ),
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('Kirim'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.keyboard, size: 13, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      enabled
                          ? 'Enter untuk kirim · aksi tulis/hapus/command meminta persetujuan'
                          : (chat.busy ? 'Streaming…' : 'Pilih model GGUF di tab Models untuk mulai'),
                      style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (chat.busy)
                    Text(
                      'membatalkan…',
                      style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.modelName, required this.onSuggestion});

  final String modelName;
  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const suggestions = <String>[
      'Halo! Perkenalkan dirimu dalam 2 kalimat.',
      'List isi workspace saat ini.',
      'Buat file catatan.md berisi ringkasan 3 poin tentang edge AI.',
      '1 + 15 = ?',
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [kBrand, Color(0xFF2F80ED)]),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.bolt, size: 34, color: Colors.black),
              ),
              const SizedBox(height: 18),
              Text(
                'Lensetek Edge AI Studio',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '100% lokal · model 3B · tanpa cloud',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                modelName.isEmpty ? 'Belum ada model — buka tab Models' : 'Model aktif: $modelName',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  for (final text in suggestions)
                    ActionChip(
                      label: Text(text),
                      onPressed: () => onSuggestion(text),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
