import 'package:shared_preferences/shared_preferences.dart';

import '../engine/engine_config.dart';
import '../engine/engine_locator.dart';
import '../models/model_info.dart';

/// State pengaturan aplikasi (mutable, dipersistensikan lewat [SettingsStore]).
class AppSettings {
  String modelPath;
  String engineBinary;
  int port;
  int ctxSize;
  int threads;
  double temperature;
  int maxTokens;
  int maxSteps;
  String language; // 'id' | 'en'
  bool autoApprove;
  String workspacePath;

  AppSettings({
    this.modelPath = '',
    this.engineBinary = '',
    this.port = 8081,
    this.ctxSize = 8192,
    int? threads,
    this.temperature = EngineConfig.defaultTemperature,
    this.maxTokens = 512,
    this.maxSteps = 8,
    this.language = 'id',
    this.autoApprove = false,
    this.workspacePath = '',
  }) : threads = threads ?? EngineConfig.recommendedThreads();

  EngineConfig toEngineConfig() => EngineConfig(
        modelPath: modelPath,
        binaryPath: engineBinary,
        port: port,
        ctxSize: ctxSize,
        threads: threads,
      );
}

class SettingsStore {
  SettingsStore._(this._prefs, this.settings);

  final SharedPreferences _prefs;
  final AppSettings settings;

  static const _kModel = 'model_path';
  static const _kBinary = 'engine_binary';
  static const _kPort = 'server_port';
  static const _kCtx = 'ctx_size';
  static const _kThreads = 'threads';
  static const _kTemperature = 'temperature';
  static const _kMaxTokens = 'max_tokens';
  static const _kMaxSteps = 'max_steps';
  static const _kLanguage = 'language';
  static const _kAutoApprove = 'auto_approve';
  static const _kWorkspace = 'workspace_path';

  static Future<SettingsStore> load() async {
    final prefs = await SharedPreferences.getInstance();

    final models = EngineLocator.findModels();
    final detectedModel = _pickDefaultModel(models);
    final detectedBinary = EngineLocator.findBinary() ?? '';

    final settings = AppSettings(
      modelPath: prefs.getString(_kModel) ?? detectedModel?.path ?? '',
      engineBinary: prefs.getString(_kBinary) ?? detectedBinary,
      port: prefs.getInt(_kPort) ?? 8081,
      ctxSize: prefs.getInt(_kCtx) ?? 8192,
      threads: prefs.getInt(_kThreads) ?? EngineConfig.recommendedThreads(),
      temperature: prefs.getDouble(_kTemperature) ?? EngineConfig.defaultTemperature,
      maxTokens: prefs.getInt(_kMaxTokens) ?? 512,
      maxSteps: prefs.getInt(_kMaxSteps) ?? 8,
      language: prefs.getString(_kLanguage) ?? 'id',
      autoApprove: prefs.getBool(_kAutoApprove) ?? false,
      workspacePath: prefs.getString(_kWorkspace) ?? EngineLocator.defaultWorkspace(),
    );

    return SettingsStore._(prefs, settings);
  }

  static ModelInfo? _pickDefaultModel(List<ModelInfo> models) {
    if (models.isEmpty) return null;
    for (final model in models) {
      final name = model.name.toLowerCase();
      if (name.contains('lensetek') || name.contains('edge-loop')) return model;
    }
    return models.first;
  }

  Future<void> save() async {
    final s = settings;
    await _prefs.setString(_kModel, s.modelPath);
    await _prefs.setString(_kBinary, s.engineBinary);
    await _prefs.setInt(_kPort, s.port);
    await _prefs.setInt(_kCtx, s.ctxSize);
    await _prefs.setInt(_kThreads, s.threads);
    await _prefs.setDouble(_kTemperature, s.temperature);
    await _prefs.setInt(_kMaxTokens, s.maxTokens);
    await _prefs.setInt(_kMaxSteps, s.maxSteps);
    await _prefs.setString(_kLanguage, s.language);
    await _prefs.setBool(_kAutoApprove, s.autoApprove);
    await _prefs.setString(_kWorkspace, s.workspacePath);
  }
}
