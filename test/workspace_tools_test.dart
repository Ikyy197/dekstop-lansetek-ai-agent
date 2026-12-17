import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lensetek_desktop/core/agent/workspace_tools.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;
  late Directory workspace;
  late Directory outside;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('lensetek_sandbox_test_');
    workspace = Directory(p.join(tempRoot.path, 'workspace'))..createSync();
    outside = Directory(p.join(tempRoot.path, 'outside'))..createSync();
  });

  tearDown(() {
    try {
      tempRoot.deleteSync(recursive: true);
    } catch (_) {
      // Diabaikan.
    }
  });

  test('menolak traversal dan path absolut di luar workspace', () async {
    File(p.join(outside.path, 'rahasia.txt')).writeAsStringSync('RAHASIA');
    final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);

    final traversal = await tools.execute('read_file', <String, dynamic>{
      'path': 'sub/../../outside/rahasia.txt',
    });
    expect(traversal, contains('di luar workspace'));
    expect(traversal, isNot(contains('RAHASIA')));

    final absolute = await tools.execute('read_file', <String, dynamic>{
      'path': p.join(outside.path, 'rahasia.txt'),
    });
    expect(absolute, contains('di luar workspace'));

    final writeEscape = await tools.execute('write_or_edit_file', <String, dynamic>{
      'path': '../outside/baru.txt',
      'mode': 'write',
      'content': 'x',
    });
    expect(writeEscape, contains('di luar workspace'));
    expect(File(p.join(outside.path, 'baru.txt')).existsSync(), isFalse);
  });

  test('menolak symlink/junction ke luar workspace (file, folder, menggantung)', () async {
    final secret = File(p.join(outside.path, 'rahasia.txt'))
      ..writeAsStringSync('RAHASIA');
    final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);

    Link(p.join(workspace.path, 'linkdir')).createSync(outside.path);
    Link(p.join(workspace.path, 'leak.txt')).createSync(secret.path);
    Link(p.join(workspace.path, 'dangling.txt'))
        .createSync(p.join(outside.path, 'baru.txt'));

    final viaDir = await tools.execute('read_file', <String, dynamic>{
      'path': 'linkdir/rahasia.txt',
    });
    expect(viaDir, contains('di luar workspace'));
    expect(viaDir, isNot(contains('RAHASIA')));

    final writeViaDir = await tools.execute('write_or_edit_file', <String, dynamic>{
      'path': 'linkdir/baru.txt',
      'mode': 'write',
      'content': 'x',
    });
    expect(writeViaDir, contains('di luar workspace'));
    expect(File(p.join(outside.path, 'baru.txt')).existsSync(), isFalse);

    final viaFile = await tools.execute('read_file', <String, dynamic>{
      'path': 'leak.txt',
    });
    expect(viaFile, contains('di luar workspace'));
    expect(viaFile, isNot(contains('RAHASIA')));

    final viaDangling =
        await tools.execute('write_or_edit_file', <String, dynamic>{
      'path': 'dangling.txt',
      'mode': 'write',
      'content': 'x',
    });
    expect(viaDangling, contains('di luar workspace'));
    expect(File(p.join(outside.path, 'baru.txt')).existsSync(), isFalse);

    final cwdEscape = await tools.execute('run_command', <String, dynamic>{
      'command': 'echo x',
      'cwd': 'linkdir',
    });
    expect(cwdEscape, contains('di luar workspace'));
  });

  test('symlink yang menunjuk ke dalam workspace tetap diizinkan', () async {
    final insideDir = Directory(p.join(workspace.path, 'inside'))..createSync();
    final insideFile = File(p.join(insideDir.path, 'ok.txt'))
      ..writeAsStringSync('awal');
    Link(p.join(workspace.path, 'alias.txt')).createSync(insideFile.path);
    final tools = WorkspaceTools(workspaceRoot: workspace.path, autoApprove: true);

    final write = await tools.execute('write_or_edit_file', <String, dynamic>{
      'path': 'alias.txt',
      'mode': 'write',
      'content': 'isi',
    });
    expect(write, startsWith('OK:'));
    final read = await tools.execute('read_file', <String, dynamic>{
      'path': 'alias.txt',
    });
    expect(read, contains('isi'));
    expect(insideFile.readAsStringSync(), 'isi');
  });

  test('run_command timeout membunuh proses dan tidak menggantung', () async {
    final tools = WorkspaceTools(
      workspaceRoot: workspace.path,
      autoApprove: true,
      commandTimeout: const Duration(milliseconds: 700),
    );
    final command = Platform.isWindows ? 'ping -n 10 127.0.0.1' : 'sleep 10';
    final watch = Stopwatch()..start();
    final result = await tools.execute('run_command', <String, dynamic>{
      'command': command,
    });
    watch.stop();
    expect(result, contains('timeout'));
    expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
  });
}
