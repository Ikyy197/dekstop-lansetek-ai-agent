import 'dart:io';

import 'package:path/path.dart' as p;

/// Konfigurasi satu sesi runtime llama-server.
///
/// Sengaja bebas dari Flutter agar bisa dipakai `tool/probe.dart`
/// (dijalankan dengan `dart run`, tanpa build Windows).
class EngineConfig {
  final String modelPath;

  /// Kosong = deteksi otomatis (env, PATH, ./bin, ~/.lensetek-agent/bin).
  final String binaryPath;
  final int port;
  final int ctxSize;
  final int threads;

  /// Satu-satunya default temperature untuk seluruh aplikasi.
  static const double defaultTemperature = 0.4;

  EngineConfig({
    required this.modelPath,
    this.binaryPath = '',
    this.port = 8081,
    this.ctxSize = 8192,
    int? threads,
  }) : threads = threads ?? recommendedThreads();

  String get modelName => modelPath.isEmpty ? '(belum dipilih)' : p.basename(modelPath);

  String get modelStem {
    final name = p.basename(modelPath);
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  EngineConfig copyWith({
    String? modelPath,
    String? binaryPath,
    int? port,
    int? ctxSize,
    int? threads,
  }) {
    return EngineConfig(
      modelPath: modelPath ?? this.modelPath,
      binaryPath: binaryPath ?? this.binaryPath,
      port: port ?? this.port,
      ctxSize: ctxSize ?? this.ctxSize,
      threads: threads ?? this.threads,
    );
  }

  /// Jumlah thread yang wajar untuk mesin ini (maks 8 agar tidak rebutan CPU).
  static int recommendedThreads() {
    final n = Platform.numberOfProcessors;
    if (n <= 2) return n;
    return n > 8 ? 8 : n - 1;
  }
}
