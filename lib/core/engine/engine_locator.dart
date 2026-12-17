import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/model_info.dart';

/// Menemukan binary `llama-server` dan berkas model `.gguf`.
///
/// Urutan pencarian binary sengaja meniru `cli-agent/config.py`:
/// env override -> folder aplikasi -> ./bin -> ~/.lensetek-agent/bin -> PATH.
class EngineLocator {
  static String get executableName =>
      Platform.isWindows ? 'llama-server.exe' : 'llama-server';

  static String get _home =>
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';

  static List<String> binaryCandidates() {
    final envPath = (Platform.environment['LENSETEK_LLAMA_SERVER'] ?? '').trim();
    final exeDir = p.dirname(Platform.resolvedExecutable);
    return <String>[
      if (envPath.isNotEmpty) envPath,
      p.join(exeDir, executableName),
      p.join(exeDir, 'bin', executableName),
      p.join(Directory.current.path, 'bin', executableName),
      if (_home.isNotEmpty) p.join(_home, '.lensetek-agent', 'bin', executableName),
    ];
  }

  static String? findBinary() {
    for (final candidate in binaryCandidates()) {
      if (candidate.isEmpty) continue;
      if (File(candidate).existsSync()) return candidate;
    }
    // Fallback: telusuri PATH.
    final rawPath = Platform.environment['PATH'] ?? '';
    final separator = Platform.isWindows ? ';' : ':';
    for (final entry in rawPath.split(separator)) {
      final dir = entry.trim();
      if (dir.isEmpty) continue;
      final candidate = p.join(dir, executableName);
      try {
        if (File(candidate).existsSync()) return candidate;
      } catch (_) {
        // Path tidak valid (mis. wildcard) -> abaikan.
      }
    }
    return null;
  }

  static List<String> modelDirs({
    List<String> extra = const [],
    String? modelsDirEnv,
  }) {
    final envDir =
        (modelsDirEnv ?? Platform.environment['LENSETEK_MODELS_DIR'] ?? '').trim();
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final dirs = <String>{
      if (envDir.isNotEmpty) p.normalize(p.absolute(envDir)),
      ...extra
          .map((d) => d.trim())
          .where((d) => d.isNotEmpty)
          .map((d) => p.normalize(p.absolute(d))),
      p.join(Directory.current.path, 'models'),
      Directory.current.path,
      p.join(exeDir, 'models'),
      if (_home.isNotEmpty) p.join(_home, '.lensetek-agent'),
    }.toList();
    return dirs;
  }

  /// Memindai `.gguf` satu level di tiap direktori kandidat (cukup cepat).
  static List<ModelInfo> findModels({
    List<String> extra = const [],
    String? modelsDirEnv,
  }) {
    final found = <String, ModelInfo>{};
    for (final dir in modelDirs(extra: extra, modelsDirEnv: modelsDirEnv)) {
      final directory = Directory(dir);
      if (!directory.existsSync()) continue;
      List<FileSystemEntity> entries;
      try {
        entries = directory.listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final entity in entries) {
        if (entity is! File) continue;
        if (!entity.path.toLowerCase().endsWith('.gguf')) continue;
        try {
          final size = entity.lengthSync();
          if (size < 1024 * 1024) continue; // abaikan file rusak/parsial
          final normalized = p.normalize(entity.path);
          found[normalized.toLowerCase()] = ModelInfo(path: normalized, sizeBytes: size);
        } catch (_) {
          // File terkunci / hilang saat dipindai.
        }
      }
    }
    final models = found.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return models;
  }

  static String defaultWorkspace() {
    if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? _home;
      if (home.isNotEmpty) return p.join(home, 'Documents', 'LensetekWorkspace');
    }
    if (_home.isNotEmpty) return p.join(_home, 'LensetekWorkspace');
    return p.join(Directory.current.path, 'workspace');
  }
}
