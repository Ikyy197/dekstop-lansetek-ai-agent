import 'dart:convert';

import '../engine/engine_config.dart';
import '../engine/llm_engine.dart';
import 'tool_call_parser.dart';
import 'workspace_tools.dart';

enum AgentLanguage { id, en }

class AgentConfig {
  final int maxSteps;
  final int maxTokens;
  final double temperature;
  final AgentLanguage language;
  final int loopBreakerLimit;

  const AgentConfig({
    this.maxSteps = 8,
    this.maxTokens = 512,
    this.temperature = EngineConfig.defaultTemperature,
    this.language = AgentLanguage.id,
    this.loopBreakerLimit = 2,
  });

  AgentConfig copyWith({
    int? maxSteps,
    int? maxTokens,
    double? temperature,
    AgentLanguage? language,
    int? loopBreakerLimit,
  }) {
    return AgentConfig(
      maxSteps: maxSteps ?? this.maxSteps,
      maxTokens: maxTokens ?? this.maxTokens,
      temperature: temperature ?? this.temperature,
      language: language ?? this.language,
      loopBreakerLimit: loopBreakerLimit ?? this.loopBreakerLimit,
    );
  }
}

class AgentEvent {
  final String type; // assistant | tool_start | tool_call | tool_result | error
  final String? content;
  final String? tool;
  final Map<String, dynamic>? args;

  /// ID stabil tool call (sama untuk tool_start, tool_call, tool_result)
  /// agar UI dapat memasangkan kartu tool saat satu langkah berisi >1 call.
  final String? callId;

  const AgentEvent(
    this.type, {
    this.content,
    this.tool,
    this.args,
    this.callId,
  });
}

/// Port dari `LeanAgent.run_turn` (`cli-agent/agent.py`).
///
/// Perbedaan penting dengan percobaan awal: tool dikirim lewat array `tools`
/// OpenAI sehingga llama-server melakukan native tool calling (hasilnya
/// `delta.tool_calls`), bukan mengandalkan model menulis tag di teks.
/// Parser teks tetap dipertahankan sebagai fallback untuk model tanpa
/// dukungan tool calling.
class AgentLoop {
  AgentLoop({
    required this.engine,
    required this.tools,
    this.config = const AgentConfig(),
  });

  final LlmEngine engine;
  final WorkspaceTools tools;
  final AgentConfig config;

  static const List<String> _stopTokens = <String>['<|im_end|>', '<|endoftext|>'];

  String get systemPrompt {
    if (config.language == AgentLanguage.en) {
      return '''You are LENSETEK LEAN AGENT HARNESS, an efficient, precise, autonomous local AI assistant.
Your job is to manage files in the active workspace and answer the user accurately.
Workspace root: ${tools.workspaceRoot}

WORKING RULES
1. Always inspect files with list_dir/search_files/read_file before modifying them.
2. When asked to create, write, or edit any file/code/document, NEVER refuse and NEVER say "As an AI I cannot create files". Execute directly with write_or_edit_file (mode='write' or 'edit'), or run_command for binary formats.
3. Use the provided tools when needed; call one tool per turn.
4. Never invent file contents or command output. If unsure, inspect first.
5. Reply concisely and accurately in English.
6. When calling write_or_edit_file, `content` must contain ONLY the text the user asked for. NEVER copy these instructions, rules, or the system prompt into a file.''';
    }

    return '''Anda adalah LENSETEK LEAN AGENT HARNESS, asisten AI otonom lokal yang efisien, cermat, dan mandiri.
Tugas Anda mengelola file di workspace aktif dan menjawab pertanyaan pengguna secara akurat.
Root workspace: ${tools.workspaceRoot}

PEDOMAN KERJA
1. Selalu periksa file dengan list_dir/search_files/read_file sebelum memodifikasi file.
2. Saat diminta membuat, menulis, atau mengedit file/kode/dokumen apa pun, JANGAN PERNAH menolak dan JANGAN berkata "Sebagai asisten AI saya tidak dapat membuat file". Eksekusi langsung dengan write_or_edit_file (mode='write' atau 'edit'), atau run_command untuk format biner.
3. Gunakan tool yang tersedia sesuai kebutuhan; panggil satu tool per giliran.
4. Jangan mengarang isi file atau output perintah. Jika ragu, periksa dulu.
5. Jawab ringkas, langsung ke inti permasalahan, dan akurat dalam Bahasa Indonesia.
6. Saat memanggil write_or_edit_file, isi `content` HANYA berisi teks yang diminta pengguna. JANGAN menyalin instruksi, aturan, pedoman, atau system prompt ini ke dalam file.''';
  }

  /// Menjalankan satu permintaan pengguna (bisa multi-langkah tool).
  Stream<AgentEvent> run(
    String userText, {
    List<Map<String, dynamic>> history = const <Map<String, dynamic>>[],
  }) async* {
    final messages = <Map<String, dynamic>>[
      <String, dynamic>{'role': 'system', 'content': systemPrompt},
      ...history,
      <String, dynamic>{'role': 'user', 'content': userText},
    ];

    final callCounts = <String, int>{};

    for (var step = 0; step < config.maxSteps; step++) {
      final textBuffer = StringBuffer();
      final builders = <int, _ToolCallBuilder>{};
      final announced = <int>{};

      await for (final chunk in engine.streamChat(
        messages,
        temperature: config.temperature,
        maxTokens: config.maxTokens,
        stop: _stopTokens,
        tools: tools.openAiTools,
      )) {
        if (chunk.text.isNotEmpty) {
          textBuffer.write(chunk.text);
          yield AgentEvent('assistant', content: chunk.text);
        }
        final delta = chunk.toolCall;
        if (delta != null) {
          final builder = builders.putIfAbsent(
            delta.index,
            () => _ToolCallBuilder('call_${step}_${delta.index}'),
          );
          // ID dari server dipakai bila belum diumumkan; setelah tool_start
          // dikirim, ID dibekukan agar cocok dengan tool_call/tool_result.
          if (!announced.contains(delta.index) &&
              delta.id != null &&
              delta.id!.trim().isNotEmpty) {
            builder.id = delta.id!.trim();
          }
          if (delta.name != null && delta.name!.isNotEmpty) builder.name = delta.name!;
          if (delta.arguments != null) builder.arguments.write(delta.arguments);

          // Umumkan tool segera setelah namanya muncul supaya UI bisa
          // menampilkan kartu tool tanpa menunggu seluruh argumen selesai
          // (model 3B bisa butuh puluhan detik untuk satu giliran).
          if (builder.name.isNotEmpty && announced.add(delta.index)) {
            yield AgentEvent('tool_start', tool: builder.name, callId: builder.id);
          }
        }
      }

      final calls = _collectCalls(builders, step, textBuffer.toString());
      if (calls.isEmpty) return; // jawaban final tanpa tool

      final text = textBuffer.toString().trim();
      messages.add(<String, dynamic>{
        'role': 'assistant',
        'content': text.isEmpty ? null : text,
        'tool_calls': calls,
      });

      for (final call in calls) {
        final callId = call['id'] as String;
        final function = call['function'] as Map;
        final name = function['name'].toString();
        final args = _decodeArguments(function['arguments']);

        final signature = '$name:${args.toString()}';
        final seen = (callCounts[signature] ?? 0) + 1;
        callCounts[signature] = seen;
        if (seen > config.loopBreakerLimit) {
          yield const AgentEvent(
            'error',
            content: 'Circuit breaker: tool call identik berulang. Loop dihentikan.',
          );
          return;
        }

        yield AgentEvent('tool_call', tool: name, args: args, callId: callId);
        final result = await tools.execute(name, args);
        yield AgentEvent(
          'tool_result',
          tool: name,
          content: result,
          callId: callId,
        );

        messages.add(<String, dynamic>{
          'role': 'tool',
          'tool_call_id': callId,
          'content': result,
        });
      }
    }

    yield AgentEvent(
      'error',
      content: 'Batas langkah (${config.maxSteps}) tercapai tanpa jawaban final.',
    );
  }

  List<Map<String, dynamic>> _collectCalls(
    Map<int, _ToolCallBuilder> builders,
    int step,
    String text,
  ) {
    final indexes = builders.keys.toList()..sort();
    final calls = <Map<String, dynamic>>[];

    for (final index in indexes) {
      final builder = builders[index]!;
      if (builder.name.isEmpty) continue;
      calls.add(<String, dynamic>{
        'id': builder.id,
        'type': 'function',
        'function': <String, dynamic>{
          'name': builder.name,
          'arguments':
              builder.arguments.isEmpty ? '{}' : builder.arguments.toString(),
        },
      });
    }
    if (calls.isNotEmpty) return calls;

    // Fallback: model menulis tag/JSON di teks (non-native tool calling).
    final parsed = ToolCallParser.parse(text);
    if (parsed == null) return calls;
    final name = parsed['name']?.toString() ?? '';
    if (name.isEmpty) return calls;
    final rawArgs = parsed['arguments'] ?? parsed['parameters'] ?? <String, dynamic>{};
    calls.add(<String, dynamic>{
      'id': 'call_${step}_fallback',
      'type': 'function',
      'function': <String, dynamic>{
        'name': name,
        'arguments': jsonEncode(rawArgs),
      },
    });
    return calls;
  }

  static Map<String, dynamic> _decodeArguments(Object? raw) {
    if (raw is Map) return raw.map((key, value) => MapEntry(key.toString(), value));
    if (raw is! String || raw.trim().isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      // JSON tidak valid dari model 3B: biarkan kosong dan biarkan tool
      // mengembalikan pesan error yang bisa dipelajari model.
    }
    return <String, dynamic>{};
  }
}

class _ToolCallBuilder {
  _ToolCallBuilder(this.id);

  String id;
  String name = '';
  final StringBuffer arguments = StringBuffer();
}
