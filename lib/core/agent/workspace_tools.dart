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
  });

  final String workspaceRoot;

  /// Callback persetujuan (menampilkan dialog di UI). Null = tolak aksi destruktif.
  final Future<bool> Function(String description)? confirm;
  final bool autoApprove;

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
    final joined = p.isAbsolute(cleaned)
        ? p.normalize(cleaned)
        : p.normalize(p.join(workspaceRoot, cleaned));
    final root = p.normalize(workspaceRoot);
    final inside = joined == root ||
        joined.toLowerCase().startsWith('${root.toLowerCase()}${p.separator}');
    if (!inside) {
      throw Exception('Akses di luar workspace ditolak: $raw');
    }
    return joined;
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

    try {
      final result = await Process.run(
        trimmed,
        <String>[],
        runInShell: true,
        workingDirectory: workingDir.path,
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(seconds: 90));

      final stdoutText = _decode(result.stdout);
      final stderrText = _decode(result.stderr);
      final buffer = StringBuffer('exit_code: ${result.exitCode}');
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
    } on TimeoutException {
      return 'ERROR: perintah timeout setelah 90 detik.';
    } catch (error) {
      return 'ERROR: gagal menjalankan perintah: $error';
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

  /// Daftar tool yang diumumkan ke model (format ringkas, hemat token).
  List<Map<String, dynamic>> get toolSpecs => <Map<String, dynamic>>[
        <String, dynamic>{
          'name': 'list_dir',
          'desc': 'Isi folder. args: {"path": "."}',
        },
        <String, dynamic>{
          'name': 'search_files',
          'desc': 'Cari file/folder berdasarkan nama. args: {"query": "...", "root_path": "."}',
        },
        <String, dynamic>{
          'name': 'read_file',
          'desc': 'Baca file dengan nomor baris. args: {"path": "...", "start_line": 1, "end_line": 160}',
        },
        <String, dynamic>{
          'name': 'write_or_edit_file',
          'desc': 'Tulis file (mode=write) atau ganti teks (mode=edit, target=teks lama). args: {"path": "...", "mode": "write|edit", "content": "...", "target": "..."}',
        },
        <String, dynamic>{
          'name': 'run_command',
          'desc': 'Jalankan perintah shell di workspace. args: {"command": "...", "cwd": "."}',
        },
        <String, dynamic>{
          'name': 'delete_file',
          'desc': 'Hapus file. args: {"path": "..."}',
        },
      ];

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
