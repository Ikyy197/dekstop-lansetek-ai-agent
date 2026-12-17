import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lensetek_desktop/core/agent/agent_loop.dart';
import 'package:lensetek_desktop/core/agent/workspace_tools.dart';
import 'package:lensetek_desktop/core/engine/engine_config.dart';
import 'package:lensetek_desktop/core/engine/llm_engine.dart';

/// Engine palsu: mengembalikan skrip chunk per giliran sehingga agent loop
/// bisa diuji tanpa llama-server.
class FakeEngine implements LlmEngine {
  FakeEngine(this.turns);

  final List<List<ChatChunk>> turns;
  int calls = 0;
  final List<List<Map<String, dynamic>>> requests = <List<Map<String, dynamic>>>[];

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
    requests.add(List<Map<String, dynamic>>.of(messages));
    if (calls >= turns.length) return;
    final chunks = turns[calls++];
    for (final chunk in chunks) {
      yield chunk;
    }
  }
}

void main() {
  late Directory workspace;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('lensetek_test_');
  });

  tearDown(() {
    try {
      workspace.deleteSync(recursive: true);
    } catch (_) {
      // Diabaikan.
    }
  });

  test('merakit delta tool_calls bertahap lalu menjalankan tool', () async {
    final engine = FakeEngine(<List<ChatChunk>>[
      // Giliran 1: nama muncul sekali, argumen terpecah-pecah seperti SSE asli.
      <ChatChunk>[
        const ChatChunk(
          toolCall: ToolCallDelta(index: 0, id: 'call_1', name: 'write_or_edit_file'),
        ),
        const ChatChunk(toolCall: ToolCallDelta(index: 0, arguments: '{"path"')),
        const ChatChunk(toolCall: ToolCallDelta(index: 0, arguments: ':"catatan.md",')),
        const ChatChunk(toolCall: ToolCallDelta(index: 0, arguments: '"mode":"write",')),
        const ChatChunk(toolCall: ToolCallDelta(index: 0, arguments: '"content":"isi uji"}')),
      ],
      // Giliran 2: jawaban final tanpa tool.
      <ChatChunk>[const ChatChunk(text: 'Sudah dibuat.')],
    ]);

    final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);
    final agent = AgentLoop(
      engine: engine,
      tools: tools,
      config: const AgentConfig(maxSteps: 4, language: AgentLanguage.id),
    );

    final events = <AgentEvent>[];
    await for (final event in agent.run('Buat catatan.md')) {
      events.add(event);
    }

    final toolCall = events.firstWhere((e) => e.type == 'tool_call');
    expect(toolCall.tool, 'write_or_edit_file');
    expect(toolCall.args!['path'], 'catatan.md');
    expect(toolCall.args!['mode'], 'write');
    expect(toolCall.args!['content'], 'isi uji');

    // tool_start harus muncul lebih dulu agar UI bisa menampilkan kartu tool
    // tanpa menunggu argumen lengkap.
    final startIndex = events.indexWhere((e) => e.type == 'tool_start');
    final callIndex = events.indexWhere((e) => e.type == 'tool_call');
    expect(startIndex, isNonNegative);
    expect(startIndex, lessThan(callIndex));
    expect(events[startIndex].tool, 'write_or_edit_file');

    final result = events.firstWhere((e) => e.type == 'tool_result');
    expect(result.content, contains('OK:'));

    final created = File('${workspace.path}/catatan.md');
    expect(created.existsSync(), isTrue);
    expect(created.readAsStringSync(), 'isi uji');

    // Giliran kedua harus memuat pesan role=tool dengan tool_call_id yang sama.
    expect(engine.requests.length, 2);
    final second = engine.requests[1];
    expect(second.any((m) => m['role'] == 'tool'), isTrue);
    final toolMessage = second.firstWhere((m) => m['role'] == 'tool');
    expect(toolMessage['tool_call_id'], 'call_1');
    expect(engine.requests.first.first['role'], 'system');
  });

  test('mendukung beberapa tool_call dalam satu langkah dengan callId stabil', () async {
    Directory('${workspace.path}/sub').createSync();
    final engine = FakeEngine(<List<ChatChunk>>[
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

    final agent = AgentLoop(
      engine: engine,
      tools: WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true),
      config: const AgentConfig(maxSteps: 3),
    );

    final starts = <String?>[];
    final calls = <AgentEvent>[];
    final results = <AgentEvent>[];
    await for (final event in agent.run('Cek folder')) {
      if (event.type == 'tool_start') starts.add(event.callId);
      if (event.type == 'tool_call') calls.add(event);
      if (event.type == 'tool_result') results.add(event);
    }

    expect(starts, <String>['call_0', 'call_1']);
    expect(calls.map((e) => e.callId).toList(), <String>['call_0', 'call_1']);
    expect(results.map((e) => e.callId).toList(), <String>['call_0', 'call_1']);
    expect(calls.map((e) => e.args?['path']).toList(), <String>['.', 'sub']);

    final second = engine.requests[1];
    final assistant = second.firstWhere((m) => m['role'] == 'assistant');
    expect(assistant['tool_calls'] as List, hasLength(2));
    final toolMessages = second.where((m) => m['role'] == 'tool').toList();
    expect(
      toolMessages.map((m) => m['tool_call_id']).toList(),
      <String>['call_0', 'call_1'],
    );
  });

  test('berhenti tanpa tool saat model menjawab langsung', () async {
    final engine = FakeEngine(<List<ChatChunk>>[
      <ChatChunk>[
        const ChatChunk(text: 'Halo, '),
        const ChatChunk(text: 'saya siap membantu.'),
      ],
    ]);

    final agent = AgentLoop(
      engine: engine,
      tools: WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true),
    );

    final text = StringBuffer();
    var toolCalls = 0;
    await for (final event in agent.run('Halo')) {
      if (event.type == 'assistant') text.write(event.content);
      if (event.type == 'tool_call') toolCalls++;
    }

    expect(text.toString(), 'Halo, saya siap membantu.');
    expect(toolCalls, 0);
    expect(engine.calls, 1);
  });

  test('fallback parser teks saat model tidak memakai native tool calling', () async {
    final engine = FakeEngine(<List<ChatChunk>>[
      <ChatChunk>[
        const ChatChunk(
          text: '<tool_call>{"name": "list_dir", "arguments": {"path": "."}}</tool_call>',
        ),
      ],
      <ChatChunk>[const ChatChunk(text: 'Selesai.')],
    ]);

    final agent = AgentLoop(
      engine: engine,
      tools: WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true),
      config: const AgentConfig(maxSteps: 3),
    );

    final names = <String>[];
    await for (final event in agent.run('Lihat folder')) {
      if (event.type == 'tool_call') names.add(event.tool ?? '');
    }
    expect(names, <String>['list_dir']);
  });

  test('circuit breaker menghentikan tool identik berulang', () async {
    List<ChatChunk> repeatCall() => <ChatChunk>[
          const ChatChunk(
            toolCall: ToolCallDelta(index: 0, id: 'c', name: 'list_dir'),
          ),
          const ChatChunk(toolCall: ToolCallDelta(index: 0, arguments: '{"path":"."}')),
        ];

    final engine = FakeEngine(<List<ChatChunk>>[
      repeatCall(),
      repeatCall(),
      repeatCall(),
      repeatCall(),
    ]);

    final agent = AgentLoop(
      engine: engine,
      tools: WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true),
      config: const AgentConfig(maxSteps: 6, loopBreakerLimit: 2),
    );

    var error = '';
    await for (final event in agent.run('Ulangi terus')) {
      if (event.type == 'error') error = event.content ?? '';
    }
    expect(error, contains('Circuit breaker'));
  });

  test('workspace tools menolak path di luar root', () async {
    final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);
    final result = await tools.execute('read_file', <String, dynamic>{
      'path': '../rahasia.txt',
    });
    expect(result, contains('di luar workspace'));
  });

  test('safety guard memblokir perintah berbahaya', () async {
    final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);
    final result = await tools.execute('run_command', <String, dynamic>{
      'command': 'format C: /y',
    });
    expect(result, contains('DITOLAK'));
  });
}
