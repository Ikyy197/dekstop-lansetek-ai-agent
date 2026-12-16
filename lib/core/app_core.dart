import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../features/chat/chat_controller.dart';
import 'engine/engine_locator.dart';
import 'engine/llama_server.dart';
import 'engine/llm_engine.dart';
import 'models/model_info.dart';
import 'settings/settings_store.dart';

/// Composition root: engine, chat controller, model list, dan settings.
class AppCore extends ChangeNotifier {
  AppCore(this.store) : settings = store.settings {
    engine = LlamaServerEngine(
      configProvider: () => settings.toEngineConfig(),
      onLog: _appendLog,
    );
    _statusSub = engine.statusStream.listen((status) {
      engineStatus = status;
      notifyListeners();
    });
    chat = ChatController(engine: engine, settings: settings)..addListener(notifyListeners);
  }

  final SettingsStore store;
  final AppSettings settings;

  late final LlamaServerEngine engine;
  late final ChatController chat;

  EngineStatus engineStatus = const EngineStatus(EngineState.stopped);
  List<ModelInfo> models = <ModelInfo>[];
  final List<String> logs = <String>[];

  StreamSubscription<EngineStatus>? _statusSub;

  Future<void> init() async {
    try {
      Directory(settings.workspacePath).createSync(recursive: true);
    } catch (_) {
      // Workspace akan dibuat saat tool pertama menulis.
    }
    await refreshModels();
  }

  Future<void> refreshModels() async {
    models = EngineLocator.findModels(extra: <String>[
      if (settings.modelPath.isNotEmpty) p.dirname(settings.modelPath),
    ]);
    notifyListeners();
  }

  void _appendLog(String line) {
    logs.add(line);
    if (logs.length > 400) logs.removeAt(0);
  }

  Future<void> selectModel(String path) async {
    if (settings.modelPath == path) return;
    settings.modelPath = path;
    await store.save();
    notifyListeners();
  }

  Future<void> saveSettings() async {
    await store.save();
    notifyListeners();
  }

  Future<void> startEngine() async {
    try {
      await engine.ensureStarted();
    } catch (_) {
      // Status error sudah dipublikasikan oleh engine.
    }
  }

  Future<void> stopEngine() async {
    await engine.stop();
  }

  Future<void> restartEngine() async {
    try {
      await engine.restart();
    } catch (_) {
      // Status error sudah dipublikasikan oleh engine.
    }
  }

  Future<void> shutdown() async {
    chat.removeListener(notifyListeners);
    await _statusSub?.cancel();
    _statusSub = null;
    await engine.dispose();
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    super.dispose();
  }
}
