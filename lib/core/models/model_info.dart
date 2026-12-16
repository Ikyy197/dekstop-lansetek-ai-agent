import 'dart:io';

import 'package:path/path.dart' as p;

/// Metadata ringan satu berkas model GGUF.
class ModelInfo {
  final String path;
  final int sizeBytes;

  const ModelInfo({required this.path, required this.sizeBytes});

  String get name => p.basename(path);

  String get sizeLabel {
    final gb = sizeBytes / (1024 * 1024 * 1024);
    if (gb >= 1) return '${gb.toStringAsFixed(2)} GB';
    final mb = sizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  bool get exists => File(path).existsSync();
}
