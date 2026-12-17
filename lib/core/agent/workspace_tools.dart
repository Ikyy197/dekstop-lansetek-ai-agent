import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Port Dart dari `cli-agent/tools_fs.py` (LocalWorkspaceTools), versi desktop.
///
/// Perbedaan dengan versi mobile:
///  - ada `run_command` (desktop boleh shell),
///  - semua aksi destruktif wajib lewat [confirm] (HITL ala safety_guard.py),
///  - output dipotong agar tidak membanjiri konteks 8K model 3B.
class WorkspaceTools {
  WorkspaceTools({
    required this.workspaceRoot,
    this.confirm,
    this.autoApprove = false,
    this.commandTimeout = const Duration(seconds: 90),
  });

  final String workspaceRoot;

  /// Callback persetujuan (menampilkan dialog di UI). Null = tolak aksi destruktif.
  final Future<bool> Function(String description)? confirm;
  final bool autoApprove;
  final Duration commandTimeout;

  static const int _maxOutputChars = 8000;
  static const int _maxReadLines = 400;
  static const int _maxSearchFiles = 2000;

  static final List<RegExp> _blockedPatterns = <RegExp>[
    RegExp(r'\bformat(\.com)?\b', caseSensitive: false),
    RegExp(r'\bdiskpart\b', caseSensitive: false),
    RegExp(r'\bbcdedit\b', caseSensitive: false),
    RegExp(r'\bshutdown\b', caseSensitive: false),
    RegExp(r'\bdel\s+/[sfq]', caseSensitive: false),
    RegExp(r'\brd\s+/s', caseSensitive: false),
    RegExp(r'rm\s+-rf\s+/(\s|$)', caseSensitive: false),
    RegExp(r'\bmkfs\b', caseSensitive: false),
    RegExp(r'>\s*(\\\\\.\\)?[a-zA-Z]:\\', caseSensitive: false),
  ];

  String _resolve(String raw) {
    final cleaned = raw.trim().replaceAll('"', '');
    final rootLex = p.normalize(p.absolute(workspaceRoot));
    final joinedLex = p.normalize(
      p.isAbsolute(cleaned) ? cleaned : p.join(rootLex, cleaned),
    );
    if (!_isWithin(joinedLex, rootLex)) {
      throw Exception('Akses di luar workspace ditolak: $raw');
    }

    // Cek ulang setelah symlink/junction di-resolve: link di dalam workspace
    // yang menunjuk ke luar (termasuk link menggantung) harus tetap ditolak.
    final realRoot = _resolveRealPath(rootLex);
    final realTarget = _resolveRealPath(joinedLex);
    if (!_isWithin(realTarget, realRoot)) {
      throw Exception('Akses di luar workspace ditolak: $raw');
    }
    return joinedLex;
  }

  static bool _isWithin(String path, String root) {
    final normalizedPath = p.normalize(path);
    final normalizedRoot = p.normalize(root);
    final sep = p.separator;
    final rootPrefix =
        normalizedRoot.endsWith(sep) ? normalizedRoot : '$normalizedRoot$sep';
    if (Platform.isWindows) {
      final lowerPath = normalizedPath.toLowerCase();
      final lowerRoot = normalizedRoot.toLowerCase();
      final lowerPrefix = rootPrefix.toLowerCase();
      return lowerPath == lowerRoot || lowerPath.startsWith(lowerPrefix);
    }
    return normalizedPath == normalizedRoot ||
        normalizedPath.startsWith(rootPrefix);
  }

  /// Resolve symlink/junction pada bagian path yang ada, lalu sambungkan sisa
  /// komponen yang belum ada. Link menggantung di-resolve lewat targetnya.
  static String _resolveRealPath(String path, [int depth = 0]) {
    final absolute = p.normalize(p.absolute(path));
    if (depth > 40) return absolute;

    final tail = <String>[];
    var current = absolute;
    while (true) {
      final type = FileSystemEntity.typeSync(current, followLinks: false);
      if (type == FileSystemEntityType.link) {
        String target;
        try {
          target = Link(current).targetSync();
        } catch (_) {
          return p.normalize(p.joinAll(<String>[current, ...tail.reversed]));
        }
        target = _cleanWindowsPrefix(target);
        final resolvedTarget = p.isAbsolute(target)
            ? target
            : p.join(p.dirname(current), target);
        return p.normalize(p.joinAll(<String>[
          _resolveRealPath(p.normalize(resolvedTarget), depth + 1),
          ...tail.reversed,
        ]));
      }
      if (type != FileSystemEntityType.notFound) {
        try {
          final resolved = type == FileSystemEntityType.directory
              ? Directory(current).resolveSymbolicLinksSync()
              : File(current).resolveSymbolicLinksSync();
          final clean = _cleanWindowsPrefix(resolved);
          return p.normalize(p.joinAll(<String>[clean, ...tail.reversed]));
        } catch (_) {
          // Coba parent terdekat.
        }
      }
      final parent = p.dirname(current);
      if (parent == current) {
        return p.normalize(p.joinAll(<String>[current, ...tail.reversed]));
      }
      tail.add(p.basename(current));
      current = parent;
    }
  }

  static String _cleanWindowsPrefix(String value) {
    if (!Platform.isWindows) return value;
    if (value.startsWith('\\\\?\\UNC\\')) {
      return '\\\\${value.substring(8)}';
    }
    if (value.startsWith('\\\\?\\') || value.startsWith('\\??\\')) {
      return value.substring(4);
    }
    return value;
  }

  Future<bool> _ask(String description) async {
    if (autoApprove) return true;
    final handler = confirm;
    if (handler == null) return false;
    return handler(description);
  }

  // ------------------------------------------------------------------- tools

  String listDir([String path = '.']) {
    final directory = Directory(_resolve(path));
    if (!directory.existsSync()) return 'ERROR: folder tidak ada: $path';
    final entries = directory.listSync()..sort((a, b) => a.path.compareTo(b.path));
    if (entries.isEmpty) return '(folder kosong)';
    final buffer = StringBuffer();
    for (final entry in entries) {
      final name = p.basename(entry.path);
      final stat = entry.statSync();
      if (entry is Directory) {
        buffer.writeln('[DIR ] $name/');
      } else {
        buffer.writeln('[FILE] $name (${_humanSize(stat.size)})');
      }
    }
    return _clip(buffer.toString());
  }

  String searchFiles(String query, [String rootPath = '.']) {
    final root = Directory(_resolve(rootPath));
    if (!root.existsSync()) return 'ERROR: folder tidak ada: $rootPath';
    final needle = query.toLowerCase();
    final hits = <String>[];
    final stack = <Directory>[root];
    var scanned = 0;

    while (stack.isNotEmpty && hits.length < 60 && scanned < _maxSearchFiles) {
      final directory = stack.removeLast();
      List<FileSystemEntity> entries;
      try {
        entries = directory.listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final entry in entries) {
        scanned++;
        final name = p.basename(entry.path);
        if (name.toLowerCase().contains(needle)) {
          hits.add(p.relative(entry.path, from: root.path));
        }
        if (entry is Directory) {
          final base = p.basename(entry.path);
          if (base == '.git' || base == 'node_modules' || base == 'build') {
            continue;
          }
          stack.add(entry);
        }
      }
    }

    return hits.isEmpty
        ? '(tidak ada hasil untuk "$query")'
        : _clip(hits.join('\n'));
  }

  String readFile(String path, {int startLine = 1, int endLine = 160}) {
    final file = File(_resolve(path));
    if (!file.existsSync()) return 'ERROR: file tidak ada: $path';
    final lines = file.readAsLinesSync();
    if (lines.isEmpty) return '(file kosong)';

    final start = (startLine - 1).clamp(0, lines.length);
    var end = endLine.clamp(0, lines.length);
    if (end - start > _maxReadLines) end = start + _maxReadLines;
    if (start >= lines.length) return '(mulai melewati akhir file: ${lines.length} baris)';

    final buffer = StringBuffer();
    for (var i = start; i < end; i++) {
      buffer.writeln('${i + 1}| ${lines[i]}');
    }
    if (end < lines.length) {
      buffer.writeln('… (${lines.length - end} baris lagi, baca dengan start_line/end_line)');
    }
    return _clip(buffer.toString());
  }

  Future<String> writeOrEditFile(
    String path, {
    required String mode,
    String content = '',
    String target = '',
  }) async {
    final resolved = _resolve(path);
    final file = File(resolved);
    final allowed = await _ask(
      mode == 'write'
          ? 'Menulis file:\n$path\n\n${_preview(content)}'
          : 'Mengedit file:\n$path\n\nGanti:\n${_preview(target)}\n\nDengan:\n${_preview(content)}',
    );
    if (!allowed) return 'DITOLAK: pengguna tidak menyetujui operasi tulis.';

    file.parent.createSync(recursive: true);
    if (mode == 'write') {
      file.writeAsStringSync(content);
      return 'OK: ${content.length} karakter ditulis ke $path';
    }
    if (mode == 'edit') {
      if (!file.existsSync()) return 'ERROR: file tidak ada: $path';
      final old = file.readAsStringSync();
      if (!old.contains(target)) return 'ERROR: target teks tidak ditemukan di $path';
      file.writeAsStringSync(old.replaceFirst(target, content));
      return 'OK: $path diedit';
    }
    return 'ERROR: mode tidak dikenal "$mode" (pakai write|edit)';
  }

  Future<String> deleteFile(String path) async {
    final file = File(_resolve(path));
    if (!file.existsSync()) return 'ERROR: file tidak ada: $path';
    final allowed = await _ask('Menghapus file:\n$path');
    if (!allowed) return 'DITOLAK: pengguna tidak menyetujui penghapusan.';
    file.deleteSync();
    return 'OK: $path dihapus';
  }

  Future<String> runCommand(String command, {String cwd = '.'}) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty) return 'ERROR: perintah kosong.';

    for (final pattern in _blockedPatterns) {
      if (pattern.hasMatch(trimmed)) {
        return 'DITOLAK: perintah terdeteksi berbahaya dan diblokir oleh safety guard.';
      }
    }

    final workingDir = Directory(_resolve(cwd));
    if (!workingDir.existsSync()) return 'ERROR: folder kerja tidak ada: $cwd';

    final allowed = await _ask('Menjalankan perintah:\n$trimmed\n\nDi: ${workingDir.path}');
    if (!allowed) return 'DITOLAK: pengguna tidak menyetujui eksekusi perintah.';

    final timeoutLabel = commandTimeout.inMilliseconds % 1000 == 0
        ? '${commandTimeout.inSeconds} detik'
        : '${commandTimeout.inMilliseconds} ms';
    Process process;
    try {
      process = await Process.start(
        trimmed,
        const <String>[],
        runInShell: true,
        workingDirectory: workingDir.path,
      );
    } catch (error) {
      return 'ERROR: gagal menjalankan perintah: $error';
    }

    final outFuture = process.stdout.fold<List<int>>(
      <int>[],
      (buffer, data) => buffer..addAll(data),
    );
    final errFuture = process.stderr.fold<List<int>>(
      <int>[],
      (buffer, data) => buffer..addAll(data),
    );

    int exitCode;
    try {
      exitCode = await process.exitCode.timeout(commandTimeout);
    } on TimeoutException {
      await _killProcessTree(process);
      await Future.wait<List<int>>(<Future<List<int>>>[
        outFuture.catchError((_) => <int>[]),
        errFuture.catchError((_) => <int>[]),
      ]).timeout(
        const Duration(seconds: 5),
        onTimeout: () => <List<int>>[<int>[], <int>[]],
      );
      return 'ERROR: perintah timeout setelah $timeoutLabel.';
    }

    final stdoutText = _decode(await outFuture);
    final stderrText = _decode(await errFuture);
    final buffer = StringBuffer('exit_code: $exitCode');
    if (stdoutText.trim().isNotEmpty) {
      buffer.write('\n--- stdout ---\n$stdoutText');
    }
    if (stderrText.trim().isNotEmpty) {
      buffer.write('\n--- stderr ---\n$stderrText');
    }
    if (stdoutText.isEmpty && stderrText.isEmpty) {
      buffer.write('\n(tidak ada output)');
    }
    return _clip(buffer.toString());
  }

  /// Kill seluruh process tree; di Windows `taskkill /T /F` membunuh shell
  /// beserta anak proses yang menahan pipe/output.
  static Future<void> _killProcessTree(Process process) async {
    try {
      if (Platform.isWindows) {
        await Process.run('taskkill', <String>[
          '/PID',
          '${process.pid}',
          '/T',
          '/F',
        ]);
        return;
      }
      process.kill(ProcessSignal.sigterm);
      await process.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    } catch (_) {
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {
        // Proses mungkin sudah mati.
      }
    }
  }

  /// Skema OpenAI tools — dikirim ke llama-server agar model memakai
  /// native tool calling (sama seperti `cli-agent/agent.py`).
  List<Map<String, dynamic>> get openAiTools => <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'list_dir',
            'description': 'Menampilkan isi folder di workspace.',
            'parameters': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'path': <String, dynamic>{
                  'type': 'string',
                  'description': 'Path relatif, "." untuk root',
                },
              },
            },
          },
        },
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'search_files',
            'description': 'Mencari file/folder berdasarkan nama.',
            'parameters': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'query': <String, dynamic>{'type': 'string'},
                'root_path': <String, dynamic>{'type': 'string'},
              },
              'required': <String>['query'],
            },
          },
        },
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'read_file',
            'description': 'Membaca file (per baris, dengan nomor baris).',
            'parameters': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'path': <String, dynamic>{'type': 'string'},
                'start_line': <String, dynamic>{'type': 'integer'},
                'end_line': <String, dynamic>{'type': 'integer'},
              },
              'required': <String>['path'],
            },
          },
        },
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'write_or_edit_file',
            'description':
                'Menulis file baru (mode=write) atau mengedit bagian tertentu (mode=edit, target=teks lama, content=teks baru).',
            'parameters': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'path': <String, dynamic>{'type': 'string'},
                'mode': <String, dynamic>{
                  'type': 'string',
                  'enum': <String>['write', 'edit'],
                },
                'content': <String, dynamic>{'type': 'string'},
                'target': <String, dynamic>{'type': 'string'},
              },
              'required': <String>['path', 'mode'],
            },
          },
        },
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'run_command',
            'description': 'Menjalankan perintah shell di dalam workspace.',
            'parameters': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'command': <String, dynamic>{'type': 'string'},
                'cwd': <String, dynamic>{'type': 'string'},
              },
              'required': <String>['command'],
            },
          },
        },
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'delete_file',
            'description': 'Menghapus file di workspace.',
            'parameters': <String, dynamic>{
              'type': 'object',
              'properties': <String, dynamic>{
                'path': <String, dynamic>{'type': 'string'},
              },
              'required': <String>['path'],
            },
          },
        },
      ];

  // ---------------------------------------------------------------- dispatch

  Future<String> execute(String name, Map<String, dynamic> args) async {
    try {
      switch (name) {
        case 'list_dir':
          return listDir(_str(args['path'], '.'));
        case 'search_files':
          return searchFiles(_str(args['query']), _str(args['root_path'], '.'));
        case 'read_file':
          return readFile(
            _str(args['path']),
            startLine: _int(args['start_line'], 1),
            endLine: _int(args['end_line'], 160),
          );
        case 'write_or_edit_file':
          return await writeOrEditFile(
            _str(args['path']),
            mode: _str(args['mode'], 'write'),
            content: _str(args['content']),
            target: _str(args['target']),
          );
        case 'delete_file':
          return await deleteFile(_str(args['path']));
        case 'run_command':
          return await runCommand(_str(args['command']), cwd: _str(args['cwd'], '.'));
        default:
          return 'ERROR: tool tidak dikenal: $name';
      }
    } catch (error) {
      return 'ERROR: $error';
    }
  }

  // ----------------------------------------------------------------- helpers

  static String _str(Object? value, [String fallback = '']) {
    if (value == null) return fallback;
    final text = value.toString();
    return text.isEmpty ? fallback : text;
  }

  static int _int(Object? value, int fallback) {
    if (value is int) return value;
    final parsed = int.tryParse('$value');
    return parsed ?? fallback;
  }

  static String _decode(Object? data) {
    if (data == null) return '';
    if (data is String) return data;
    if (data is List<int>) return utf8.decode(data, allowMalformed: true);
    return data.toString();
  }

  static String _clip(String text) {
    if (text.length <= _maxOutputChars) return text;
    return '${text.substring(0, _maxOutputChars)}\n… (output dipotong ${text.length - _maxOutputChars} karakter)';
  }

  static String _preview(String text) {
    final one = text.replaceAll('\n', ' ↵ ');
    return one.length <= 160 ? one : '${one.substring(0, 160)}…';
  }

  static String _humanSize(int bytes) {
    if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }
}
