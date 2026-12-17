import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'engine_config.dart';
import 'engine_locator.dart';
import 'llm_engine.dart';

/// Menjalankan `llama-server` sebagai proses anak dan berbicara dengannya
/// lewat HTTP OpenAI-compatible + SSE streaming.
///
/// Ini adalah port langsung dari `cli-agent/server_manager.py` + bagian
/// proxy `/v1/chat/completions` pada `app.py`.
class LlamaServerEngine implements LlmEngine {
  LlamaServerEngine({
    required EngineConfig Function() configProvider,
    void Function(String line)? onLog,
  })  : _configProvider = configProvider,
        _onLog = onLog;

  final EngineConfig Function() _configProvider;
  final void Function(String line)? _onLog;

  final StreamController<EngineStatus> _statusCtrl =
      StreamController<EngineStatus>.broadcast();
  final StreamController<String> _logCtrl = StreamController<String>.broadcast();
  final List<String> _logTail = <String>[];

  EngineStatus _status = const EngineStatus(EngineState.stopped);
  Process? _process;
  int? _port;
  Future<void>? _starting;
  http.Client? _activeClient;
  bool _cancelRequested = false;

  @override
  EngineStatus get status => _status;

  @override
  Stream<EngineStatus> get statusStream => _statusCtrl.stream;

  Stream<String> get logStream => _logCtrl.stream;
  List<String> get logTail => List.unmodifiable(_logTail);

  // ---------------------------------------------------------------- statuses

  void _setStatus(EngineStatus next) {
    _status = next;
    if (!_statusCtrl.isClosed) _statusCtrl.add(next);
  }

  void _log(String line) {
    final clean = line.replaceAll('\r', '').trimRight();
    if (clean.isEmpty) return;
    _logTail.add(clean);
    if (_logTail.length > 200) _logTail.removeAt(0);
    _onLog?.call(clean);
    if (!_logCtrl.isClosed) _logCtrl.add(clean);
  }

  // ---------------------------------------------------------------- lifecycle

  @override
  Future<void> ensureStarted() async {
    if (_status.state == EngineState.ready && _process != null) return;
    final pending = _starting;
    if (pending != null) return pending;
    final future = _start();
    _starting = future;
    try {
      await future;
    } finally {
      _starting = null;
    }
  }

  @override
  Future<void> restart() async {
    await stop();
    await ensureStarted();
  }

  Future<void> _start() async {
    await _stopInternal(updateStatus: false);

    final config = _configProvider();
    final modelFile = File(config.modelPath);
    if (config.modelPath.isEmpty || !modelFile.existsSync()) {
      const message = 'Model GGUF belum dipilih atau tidak ditemukan. Buka tab Models.';
      _setStatus(const EngineStatus(EngineState.error, message: message));
      throw const LlmException(message);
    }

    final binaryPath = config.binaryPath.trim().isNotEmpty
        ? config.binaryPath.trim()
        : EngineLocator.findBinary();
    if (binaryPath == null || !File(binaryPath).existsSync()) {
      const message =
          'Binary llama-server tidak ditemukan. Set path-nya di tab Models '
          '(atau letakkan di ./bin / ~/.lensetek-agent/bin).';
      _setStatus(const EngineStatus(EngineState.error, message: message));
      throw const LlmException(message);
    }

    final port = await _findFreePort(config.port);
    _port = port;

    _setStatus(EngineStatus(
      EngineState.starting,
      message: 'Menjalankan llama-server…',
      port: port,
      modelName: config.modelName,
    ));

    final args = <String>[
      '--model', modelFile.path,
      '--host', '127.0.0.1',
      '--port', '$port',
      '--ctx-size', '${config.ctxSize}',
      '--threads', '${config.threads}',
      '--flash-attn', 'auto',
      '--alias', 'lensetek-local',
    ];
    _log('> "$binaryPath" ${args.join(' ')}');

    Process process;
    try {
      process = await Process.start(
        binaryPath,
        args,
        workingDirectory: p.dirname(binaryPath),
      );
    } catch (error) {
      final message = 'Gagal menjalankan llama-server: $error';
      _setStatus(EngineStatus(EngineState.error, message: message));
      throw LlmException(message);
    }

    _process = process;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_log, onError: (_) {});
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_log, onError: (_) {});

    var exited = false;
    unawaited(process.exitCode.then((code) {
      exited = true;
      if (_process == process) {
        _log('[engine] proses berhenti dengan kode $code');
        if (_status.state != EngineState.stopping) {
          _setStatus(EngineStatus(
            EngineState.error,
            message: 'llama-server berhenti (exit $code). Lihat log engine.',
            port: port,
            modelName: config.modelName,
          ));
        }
      }
    }));

    final deadline = DateTime.now().add(const Duration(seconds: 180));
    while (DateTime.now().isBefore(deadline)) {
      if (exited) {
        _setStatus(const EngineStatus(
          EngineState.error,
          message: 'llama-server berhenti saat start. Periksa log engine.',
        ));
        throw const LlmException('llama-server berhenti saat start.');
      }
      if (await _healthy(port)) {
        _setStatus(EngineStatus(
          EngineState.ready,
          message: 'Siap',
          port: port,
          modelName: config.modelName,
        ));
        _log('[engine] siap di http://127.0.0.1:$port');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }

    await _stopInternal(updateStatus: false);
    const message = 'Timeout 180 detik menunggu llama-server siap.';
    _setStatus(const EngineStatus(EngineState.error, message: message));
    throw const LlmException(message);
  }

  @override
  Future<void> stop() => _stopInternal(updateStatus: true);

  Future<void> _stopInternal({bool updateStatus = true}) async {
    final process = _process;
    final port = _port;
    _process = null;
    _port = null;

    if (updateStatus && process != null) {
      _setStatus(EngineStatus(
        EngineState.stopping,
        message: 'Menghentikan engine…',
        port: port,
        modelName: _status.modelName,
      ));
    }

    if (process != null) {
      try {
        if (Platform.isWindows) {
          // taskkill /T memastikan tidak ada proses yatim yang menahan port.
          await Process.run('taskkill', ['/PID', '${process.pid}', '/T', '/F']);
        } else {
          process.kill(ProcessSignal.sigterm);
          await process.exitCode.timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              process.kill(ProcessSignal.sigkill);
              return -1;
            },
          );
        }
      } catch (_) {
        // Proses mungkin sudah mati.
      }
    }

    if (updateStatus) _setStatus(const EngineStatus(EngineState.stopped));
  }

  Future<bool> _healthy(int port) async {
    final client = http.Client();
    try {
      final response = await client
          .get(Uri.parse('http://127.0.0.1:$port/health'))
          .timeout(const Duration(seconds: 1));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  Future<int> _findFreePort(int preferred) async {
    for (var candidate = preferred; candidate < preferred + 10; candidate++) {
      try {
        final socket = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          candidate,
        );
        await socket.close();
        return candidate;
      } catch (_) {
        // Terpakai, coba berikutnya.
      }
    }
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  // ------------------------------------------------------------------- chat

  @override
  Stream<ChatChunk> streamChat(
    List<Map<String, dynamic>> messages, {
    double temperature = EngineConfig.defaultTemperature,
    int maxTokens = 512,
    List<String> stop = const <String>[],
    List<Map<String, dynamic>> tools = const <Map<String, dynamic>>[],
  }) async* {
    await ensureStarted();
    final port = _port;
    if (port == null) throw const LlmException('Engine belum siap.');

    _cancelRequested = false;
    final client = http.Client();
    _activeClient = client;

    try {
      final payload = <String, dynamic>{
        'model': 'lensetek-local',
        'messages': messages,
        'stream': true,
        'temperature': temperature,
        'max_tokens': maxTokens,
        'cache_prompt': true,
        if (stop.isNotEmpty) 'stop': stop,
        if (tools.isNotEmpty) 'tools': tools,
      };

      final request = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:$port/v1/chat/completions'),
      )
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(payload);

      final response = await client.send(request);
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        throw LlmException('HTTP ${response.statusCode}: ${_clip(body)}');
      }

      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      try {
        await for (final line in lines) {
          if (_cancelRequested) break;
          if (line.isEmpty || !line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data.isEmpty || data == '[DONE]') continue;
          try {
            final decoded = jsonDecode(data);
            if (decoded is! Map<String, dynamic>) continue;
            final choices = decoded['choices'];
            if (choices is! List || choices.isEmpty) continue;
            final first = choices.first;
            if (first is! Map) continue;
            final delta = first['delta'];
            if (delta is! Map) continue;

            final toolCalls = delta['tool_calls'];
            if (toolCalls is List) {
              for (final rawCall in toolCalls) {
                if (rawCall is! Map) continue;
                final index = rawCall['index'] is int ? rawCall['index'] as int : 0;
                final function = rawCall['function'];
                yield ChatChunk(
                  toolCall: ToolCallDelta(
                    index: index,
                    id: rawCall['id']?.toString(),
                    name: function is Map ? function['name']?.toString() : null,
                    arguments:
                        function is Map ? function['arguments']?.toString() : null,
                  ),
                );
              }
            }

            final content = delta['content'];
            if (content is String && content.isNotEmpty) {
              yield ChatChunk(text: content);
            }
          } catch (_) {
            // Potongan SSE tidak lengkap (keep-alive) -> lewati.
          }
        }
      } catch (error) {
        // Penutupan client saat user menekan Stop bukan kegagalan nyata —
        // diteruskan hanya bila bukan pembatalan.
        if (!_cancelRequested) rethrow;
      }
    } finally {
      _activeClient = null;
      client.close();
    }
  }

  @override
  void cancelActive() {
    _cancelRequested = true;
    _activeClient?.close();
    _activeClient = null;
  }

  Future<void> dispose() async {
    await _stopInternal(updateStatus: false);
    await _statusCtrl.close();
    await _logCtrl.close();
  }

  static String _clip(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= 500 ? clean : '${clean.substring(0, 500)}…';
  }
}
