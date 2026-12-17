import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lensetek_desktop/core/engine/engine_config.dart';
import 'package:lensetek_desktop/core/engine/llm_engine.dart';
import 'package:lensetek_desktop/core/settings/settings_store.dart';
import 'package:lensetek_desktop/features/chat/chat_controller.dart';
import 'package:path/path.dart' as p;

class ScriptedEngine implements LlmEngine {
  ScriptedEngine(this.turns);

  final List<List<ChatChunk>> turns;
  final List<List<Map<String, dynamic>>> requests = <List<Map<String, dynamic>>>[];
  int _call = 0;

  @override
  EngineStatus get status => const EngineStatus(EngineState.ready, port: 1);

  @override
  Stream<EngineStatus> get statusStream => const Stream<EngineStatus>.empty();

  @override
  Future<void> ensureStarted() async {}

  @override
  Future<void> restart() async {}

  @override
  Future<void> stop() async {}

  @override
  void cancelActive() {}

  @override
  Stream<ChatChunk> streamChat(
    List<Map<String, dynamic>> messages, {
    double temperature = EngineConfig.defaultTemperature,
    int maxTokens = 512,
    List<String> stop = const <String>[],
    List<Map<String, dynamic>> tools = const <Map<String, dynamic>>[],
  }) async* {
    requests.add(<Map<String, dynamic>>[
      for (final message in messages) Map<String, dynamic>.of(message),
    ]);
    if (_call >= turns.length) return;
    for (final chunk in turns[_call++]) {
      yield chunk;
    }
  }
}

void main() {
  late Directory workspace;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('lensetek_chat_test_');
  });

  tearDown(() {
    try {
      workspace.deleteSync(recursive: true);
    } catch (_) {
      // Diabaikan.
    }
  });

  AppSettings settingsFor({int maxSteps = 4}) => AppSettings(
        modelPath: p.join(workspace.path, 'model.gguf'),
        workspacePath: workspace.path,
        maxSteps: maxSteps,
      );

  test('giliran tanpa teks asisten tidak meminjam jawaban giliran sebelumnya', () async {
    final engine = ScriptedEngine(<List<ChatChunk>>[
      <ChatChunk>[const ChatChunk(text: 'Jawaban pertama')],
      // Giliran tanpa teks asisten: model hanya memanggil tool lalu kena
      // batas langkah (maxSteps: 1) sehingga tidak ada assistant entry.
      <ChatChunk>[
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, id: 'call_dir', name: 'list_dir'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, arguments: '{"path":"."}'),
        ),
      ],
      <ChatChunk>[const ChatChunk(text: 'Jawaban ketiga')],
    ]);
    final chat = ChatController(engine: engine, settings: settingsFor(maxSteps: 1));

    await chat.send('pertanyaan pertama');
    await chat.send('kedua');
    await chat.send('ketiga');

    expect(engine.requests, hasLength(3));
    expect(
      chat.entries.where((e) => e.role == ChatRole.assistant).map((e) => e.content).toList(),
      <String>['Jawaban pertama', 'Jawaban ketiga'],
    );

    final thirdMessages = engine.requests[2];
    final historyAssistants =
        thirdMessages.where((m) => m['role'] == 'assistant').toList();
    expect(historyAssistants, hasLength(1));
    expect(historyAssistants.single['content'], 'Jawaban pertama');
    expect(
      thirdMessages
          .where((m) => m['role'] == 'user')
          .map((m) => m['content'])
          .toList(),
      <String>['pertanyaan pertama', 'ketiga'],
    );
    // Pesan user kedua tidak boleh dipasangkan dengan jawaban lama.
    expect(thirdMessages.any((m) => m['content'] == 'kedua'), isFalse);
  });

  test('dua tool_call satu langkah menjadi dua kartu selesai tanpa duplikat', () async {
    Directory(p.join(workspace.path, 'sub')).createSync();
    final engine = ScriptedEngine(<List<ChatChunk>>[
      <ChatChunk>[
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, id: 'call_0', name: 'list_dir'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, arguments: '{"path":"."}'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 1, id: 'call_1', name: 'list_dir'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 1, arguments: '{"path":"sub"}'),
        ),
      ],
      <ChatChunk>[const ChatChunk(text: 'Selesai.')],
    ]);
    final chat = ChatController(engine: engine, settings: settingsFor());

    await chat.send('cek dua folder');

    final toolEntries =
        chat.entries.where((e) => e.role == ChatRole.tool).toList();
    expect(toolEntries, hasLength(2));
    expect(toolEntries.map((e) => e.tool).toList(), <String>['list_dir', 'list_dir']);
    expect(
      toolEntries.map((e) => e.args?['path']).toList(),
      <String>['.', 'sub'],
    );
    expect(toolEntries[0].result, contains('[DIR ] sub/'));
    expect(toolEntries[1].result, '(folder kosong)');
    expect(toolEntries.every((e) => e.result != null), isTrue);
    expect(chat.entries.where((e) => e.role == ChatRole.error), isEmpty);

    final assistantEntries =
        chat.entries.where((e) => e.role == ChatRole.assistant).toList();
    expect(assistantEntries, hasLength(1));
    expect(assistantEntries.single.content, 'Selesai.');

    final secondRequest = engine.requests[1];
    final assistantMessage =
        secondRequest.firstWhere((m) => m['role'] == 'assistant');
    expect(assistantMessage['tool_calls'] as List, hasLength(2));
    final toolMessages =
        secondRequest.where((m) => m['role'] == 'tool').toList();
    expect(
      toolMessages.map((m) => m['tool_call_id']).toList(),
      <String>['call_0', 'call_1'],
    );
  });

  test('error di tengah langkah menghentikan spinner kartu tool yang tertunda', () async {
    final engine = ScriptedEngine(<List<ChatChunk>>[
      // Tiga panggilan identik dalam satu giliran: yang ketiga melewati
      // loopBreakerLimit (2) sebelum tool_call/result-nya dikirim.
      <ChatChunk>[
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, id: 'c0', name: 'list_dir'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, arguments: '{"path":"."}'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 1, id: 'c1', name: 'list_dir'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 1, arguments: '{"path":"."}'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 2, id: 'c2', name: 'list_dir'),
        ),
        const ChatChunk(
          toolCall: ToolCallDelta(index: 2, arguments: '{"path":"."}'),
        ),
      ],
    ]);
    final chat = ChatController(engine: engine, settings: settingsFor());

    await chat.send('ulangi terus');

    final toolEntries =
        chat.entries.where((e) => e.role == ChatRole.tool).toList();
    expect(toolEntries, hasLength(3));
    expect(toolEntries.every((e) => e.result != null), isTrue);
    expect(toolEntries.last.result, contains('Circuit breaker'));
    expect(chat.entries.any((e) => e.role == ChatRole.error), isTrue);
  });
}
