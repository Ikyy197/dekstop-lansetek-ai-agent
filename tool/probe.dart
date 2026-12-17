// Smoke test headless untuk lapisan engine + agent (tanpa Flutter/VS build).
//
// Jalankan:
//   dart run tool/probe.dart
//   dart run tool/probe.dart "C:\path\model.gguf"
//   dart run tool/probe.dart --math
//   dart run tool/probe.dart --agent
//
// Tujuan: membuktikan gate spike "3B jalan di Windows" — engine spawn,
// streaming token, TTFT, dan (opsional) native tool-calling agent loop.

import 'dart:io';

import 'package:lensetek_desktop/core/agent/agent_loop.dart';
import 'package:lensetek_desktop/core/agent/workspace_tools.dart';
import 'package:lensetek_desktop/core/engine/engine_config.dart';
import 'package:lensetek_desktop/core/engine/engine_locator.dart';
import 'package:lensetek_desktop/core/engine/llama_server.dart';

Future<void> main(List<String> args) async {
  final flags = args.where((a) => a.startsWith('--')).toSet();
  final positional = args.where((a) => !a.startsWith('--')).toList();

  final modelPath = positional.isNotEmpty ? positional.first : _autoModel();
  if (modelPath == null || !File(modelPath).existsSync()) {
    _fail('Model GGUF tidak ditemukan. Berikan path sebagai argumen pertama.');
  }

  final binary = EngineLocator.findBinary();
  if (binary == null) {
    _fail('Binary llama-server tidak ditemukan '
        '(env LENSETEK_LLAMA_SERVER / PATH / ~/.lensetek-agent/bin).');
  }

  final config = EngineConfig(
    modelPath: modelPath,
    binaryPath: binary,
    port: 8081,
    ctxSize: 8192,
    threads: EngineConfig.recommendedThreads(),
  );

  stdout.writeln('[probe] model  : ${config.modelName}');
  stdout.writeln('[probe] binary : $binary');
  stdout.writeln('[probe] thread : ${config.threads}');
  stdout.writeln('');

  final engine = LlamaServerEngine(
    configProvider: () => config,
    onLog: (line) => stdout.writeln('  | $line'),
  );

  var failed = false;
  try {
    final bootWatch = Stopwatch()..start();
    await engine.ensureStarted();
    bootWatch.stop();
    stdout.writeln('');
    stdout.writeln('[probe] engine siap dalam '
        '${(bootWatch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s '
        '(port ${engine.status.port})');

    failed = await _runCompletion(engine, flags) || failed;
    if (flags.contains('--agent')) {
      failed = await _runAgent(engine) || failed;
    }
  } catch (error) {
    failed = true;
    stdout.writeln('[probe] ERROR: $error');
  } finally {
    stdout.writeln('[probe] menghentikan engine…');
    await engine.stop();
    await engine.dispose();
  }

  exit(failed ? 1 : 0);
}

Future<bool> _runCompletion(LlamaServerEngine engine, Set<String> flags) async {
  final prompt = flags.contains('--math')
      ? 'Berapa hasil 1 + 15? Jawab singkat.'
      : 'Halo! Perkenalkan dirimu dalam 2 kalimat singkat.';

  final messages = <Map<String, dynamic>>[
    <String, dynamic>{'role': 'system', 'content': 'Anda asisten yang ringkas dan akurat.'},
    <String, dynamic>{'role': 'user', 'content': prompt},
  ];

  stdout.writeln('[probe] prompt : $prompt');
  final reply = StringBuffer();
  Duration? ttft;
  final chatWatch = Stopwatch()..start();
  var chunks = 0;

  await for (final chunk in engine.streamChat(
    messages,
    temperature: EngineConfig.defaultTemperature,
    maxTokens: 160,
    stop: const <String>['<|im_end|>'],
  )) {
    if (chunk.text.isEmpty) continue;
    ttft ??= chatWatch.elapsed;
    if (chunks == 0) stdout.writeln('[probe] --- streaming ---');
    chunks++;
    reply.write(chunk.text);
    stdout.write(chunk.text);
  }
  chatWatch.stop();
  stdout.writeln('');
  stdout.writeln('[probe] --- selesai ---');

  final ttftMs = ttft?.inMilliseconds ?? -1;
  stdout.writeln('[probe] TTFT      : $ttftMs ms');
  stdout.writeln('[probe] total     : ${chatWatch.elapsedMilliseconds} ms');
  stdout.writeln('[probe] chunk     : $chunks');
  stdout.writeln('[probe] karakter  : ${reply.length}');

  if (ttftMs < 0) {
    stdout.writeln('[probe] GAGAL: tidak ada token yang diterima.');
    return true;
  }
  if (ttftMs > 3000) {
    stdout.writeln('[probe] PERINGATAN: TTFT > 3000 ms (gate spike: < 3 s).');
  } else {
    stdout.writeln('[probe] OK: gate TTFT < 3 s terpenuhi.');
  }
  return false;
}

Future<bool> _runAgent(LlamaServerEngine engine) async {
  stdout.writeln('');
  stdout.writeln('[probe] menjalankan agent loop (native tool calling)…');

  final workspace = Directory.systemTemp.createTempSync('lensetek_probe_');
  final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);
  final agent = AgentLoop(
    engine: engine,
    tools: tools,
    config: const AgentConfig(maxSteps: 4, maxTokens: 384, language: AgentLanguage.id),
  );

  final assistantBuffer = StringBuffer();
  await for (final event in agent.run(
    'Buat file hello.md berisi tepat: Halo dari Lensetek. '
    'Setelah itu konfirmasi singkat.',
  )) {
    switch (event.type) {
      case 'assistant':
        assistantBuffer.write(event.content ?? '');
      case 'tool_call':
        final thinking = assistantBuffer.toString().trim();
        if (thinking.isNotEmpty) stdout.writeln('  " ${_oneLine(thinking)}');
        assistantBuffer.clear();
        stdout.writeln('  → tool ${event.tool} ${_short(event.args)}');
      case 'tool_result':
        stdout.writeln('  ← ${_oneLine((event.content ?? '').split('\n').first)}');
      case 'error':
        stdout.writeln('  ! ${event.content}');
    }
  }

  final finalText = assistantBuffer.toString().trim();
  if (finalText.isNotEmpty) stdout.writeln('  " ${_oneLine(finalText)}');

  final created = File('${workspace.path}/hello.md');
  if (created.existsSync()) {
    stdout.writeln('[probe] OK: agent membuat ${created.path}');
    stdout.writeln('        isi: ${created.readAsStringSync().trim()}');
    return false;
  }

  stdout.writeln('[probe] GAGAL: agent tidak membuat hello.md');
  stdout.writeln('        isi workspace: '
      '${workspace.listSync().map((e) => e.path.split(Platform.pathSeparator).last).join(', ')}');
  return true;
}

String? _autoModel() {
  final models = EngineLocator.findModels();
  if (models.isEmpty) return null;
  for (final model in models) {
    final name = model.name.toLowerCase();
    if (name.contains('lensetek') || name.contains('edge-loop')) return model.path;
  }
  return models.first.path;
}

String _oneLine(String text) {
  final single = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return single.length <= 220 ? single : '${single.substring(0, 220)}…';
}

String _short(Map<String, dynamic>? args) {
  if (args == null || args.isEmpty) return '';
  return _oneLine(args.toString());
}

Never _fail(String message) {
  stderr.writeln('[probe] $message');
  exit(2);
}
