import 'package:flutter_test/flutter_test.dart';
import 'package:lensetek_desktop/core/agent/tool_call_parser.dart';

void main() {
  group('ToolCallParser', () {
    test('parses Qwen-style tool call tag', () {
      const text = 'Saya cek dulu.\n'
          '<tool_call>{"name": "read_file", "arguments": {"path": "a.md"}}</tool_call>';
      final call = ToolCallParser.parse(text);
      expect(call, isNotNull);
      expect(call!['name'], 'read_file');
      expect((call['arguments'] as Map)['path'], 'a.md');
    });

    test('falls back to raw JSON in text', () {
      const text = 'Panggil: {"name": "list_dir", "parameters": {"path": "."}}';
      final call = ToolCallParser.parse(text);
      expect(call, isNotNull);
      expect(call!['name'], 'list_dir');
    });

    test('returns null for a plain answer', () {
      expect(ToolCallParser.parse('Halo, ada yang bisa dibantu?'), isNull);
    });

    test('strips tool call block from assistant text', () {
      const text = 'Sebentar.\n<tool_call>{"name": "list_dir", "arguments": {}}</tool_call>';
      expect(ToolCallParser.strip(text), 'Sebentar.');
    });
  });
}
