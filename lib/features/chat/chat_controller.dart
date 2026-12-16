import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/agent/agent_loop.dart';
import '../../core/agent/tool_call_parser.dart';
import '../../core/agent/workspace_tools.dart';
import '../../core/engine/llm_engine.dart';
import '../../core/settings/settings_store.dart';

enum ChatRole { user, assistant, tool, error }

class ChatEntry {
  ChatEntry({
    required this.role,
    this.content = '',
    this.tool,
    this.args,
    this.streaming = false,
  });

  final ChatRole role;
  String content;
  final String? tool;
  Map<String, dynamic>? args;
  String? result;
  bool streaming;

  ChatEntry.user(String text)
      : this(role: ChatRole.user, content: text);

  ChatEntry.assistant(String text)
      : this(role: ChatRole.assistant, content: text, streaming: true);

  ChatEntry.toolCall(String tool, Map<String, dynamic> args)
      : this(role: ChatRole.tool, tool: tool, args: args);

  ChatEntry.error(String message)
      : this(role: ChatRole.error, content: message);

  bool get isTool => role == ChatRole.tool;
  bool get isError => role == ChatRole.error;
}

/// Mengorkestrasi percakapan + agent loop, terpisah dari widget agar mudah
/// dites dan dipakai ulang (mis. CLI/headless nanti).
class ChatController extends ChangeNotifier {
  ChatController({
    required this.engine,
    required this.settings,
  });

  final LlmEngine engine;
  final AppSettings settings;

  final List<ChatEntry> entries = <ChatEntry>[];
  final List<Map<String, dynamic>> _history = <Map<String, dynamic>>[];

  /// Dipasang oleh UI untuk dialog persetujuan aksi destruktif.
  Future<bool> Function(String description)? approvalHandler;

  bool _busy = false;
  bool _cancelled = false;
  Duration? _lastFirstToken;
  Duration? _lastTurn;
  String? _lastError;

  bool get busy => _busy;
  Duration? get lastFirstToken => _lastFirstToken;
  Duration? get lastTurn => _lastTurn;
  String? get lastError => _lastError;
  bool get canSend => !_busy && settings.modelPath.isNotEmpty;

  Future<void> send(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _busy || settings.modelPath.isEmpty) return;

    _busy = true;
    _cancelled = false;
    _lastError = null;
    _lastFirstToken = null;
    _lastTurn = null;

    entries.add(ChatEntry.user(text));
    notifyListeners();

    final tools = WorkspaceTools(
      workspaceRoot: settings.workspacePath,
      autoApprove: settings.autoApprove,
      confirm: approvalHandler,
    );

    final agent = AgentLoop(
      engine: engine,
      tools: tools,
      config: AgentConfig(
        maxSteps: settings.maxSteps,
        maxTokens: settings.maxTokens,
        temperature: settings.temperature,
        language: settings.language == 'en' ? AgentLanguage.en : AgentLanguage.id,
      ),
    );

    final stopwatch = Stopwatch()..start();
    ChatEntry? current;
    ChatEntry? lastTool;

    try {
      await for (final event
          in agent.run(text, history: List<Map<String, dynamic>>.of(_history))) {
        if (_cancelled) break;

        // TTFT dihitung dari potongan pertama apa pun: teks maupun fragmen
        // tool call. Model 3B sering memanggil tool tanpa mengeluarkan teks,
        // sehingga mengukur hanya teks membuat TTFT tampak puluhan detik.
        _lastFirstToken ??= stopwatch.elapsed;

        switch (event.type) {
          case 'assistant':
            final delta = event.content ?? '';
            if (delta.isEmpty) break;
            if (current == null) {
              current = ChatEntry.assistant('');
              entries.add(current);
            }
            current.content += delta;

          case 'tool_start':
            // Kartu tool muncul segera, argumen menyusul saat giliran selesai.
            if (current != null) {
              final cleaned = ToolCallParser.strip(current.content);
              current.content = cleaned;
              current.streaming = false;
              if (cleaned.isEmpty) entries.remove(current);
            }
            current = null;
            lastTool = ChatEntry.toolCall(event.tool ?? 'tool', const <String, dynamic>{});
            entries.add(lastTool);

          case 'tool_call':
            final callArgs = event.args ?? const <String, dynamic>{};
            final target = lastTool;
            if (target != null && target.tool == event.tool) {
              target.args = callArgs;
            } else {
              if (current != null) {
                final cleaned = ToolCallParser.strip(current.content);
                current.content = cleaned;
                current.streaming = false;
                if (cleaned.isEmpty) entries.remove(current);
              }
              current = null;
              lastTool = ChatEntry.toolCall(event.tool ?? 'tool', callArgs);
              entries.add(lastTool);
            }

          case 'tool_result':
            final target = lastTool;
            if (target != null) target.result = event.content ?? '';
            lastTool = null;

          case 'error':
            if (current != null) current.streaming = false;
            current = null;
            _lastError = event.content;
            entries.add(ChatEntry.error(event.content ?? 'Terjadi kesalahan.'));
        }
        notifyListeners();
      }
    } catch (error) {
      final message = error.toString();
      if (current != null) current.streaming = false;
      if (!_cancelled) {
        _lastError = message;
        entries.add(ChatEntry.error(message));
      }
    } finally {
      stopwatch.stop();
      _lastTurn = stopwatch.elapsed;
      if (current != null) current.streaming = false;

      if (!_cancelled) {
        final finalText = _lastAssistantText();
        if (finalText.isNotEmpty) {
          _history.add(<String, dynamic>{'role': 'user', 'content': text});
          _history.add(<String, dynamic>{
            'role': 'assistant',
            'content': finalText.length > 4000 ? finalText.substring(0, 4000) : finalText,
          });
          while (_history.length > 12) {
            _history.removeRange(0, 2);
          }
        }
      }

      _busy = false;
      notifyListeners();
    }
  }

  void stop() {
    if (!_busy) return;
    _cancelled = true;
    engine.cancelActive();
    notifyListeners();
  }

  void clear() {
    if (_busy) return;
    entries.clear();
    _history.clear();
    _lastError = null;
    _lastFirstToken = null;
    _lastTurn = null;
    notifyListeners();
  }

  String _lastAssistantText() {
    for (var i = entries.length - 1; i >= 0; i--) {
      final entry = entries[i];
      if (entry.role == ChatRole.assistant && entry.content.trim().isNotEmpty) {
        return entry.content.trim();
      }
    }
    return '';
  }
}
