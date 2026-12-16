import 'dart:convert';

/// Parser tool-call ganda untuk SLM 3B.
///
/// Port dari `cli-agent/agent.py` (bagian `_parse_xml_tool_calls`) dan
/// `lib/agent/lean_agent.dart` di aplikasi mobile:
///  1. tag `<tool_call>{...}</tool_call>` (format Qwen hasil fine-tune),
///  2. fallback: objek JSON mentah di tengah teks (SLM sering menjatuhkan tag).
class ToolCallParser {
  static final String tagOpen = '<' 'tool_call' '>';
  static final String tagClose = '<' '/tool_call' '>';

  static const int _quote = 34;
  static const int _braceOpen = 123;
  static const int _braceClose = 125;
  static const int _backslash = 92;

  /// Mengembalikan `{name, arguments}` atau null bila tidak ada tool call.
  static Map<String, dynamic>? parse(String text) {
    final tagStart = text.indexOf(tagOpen);
    if (tagStart != -1) {
      final closeIdx = text.indexOf(tagClose, tagStart + tagOpen.length);
      final jsonPart = text
          .substring(
            tagStart + tagOpen.length,
            closeIdx == -1 ? text.length : closeIdx,
          )
          .trim();
      final parsed =
          _tryParseJson(jsonPart) ?? _tryParseJson(_unwrapCodeFence(jsonPart));
      if (parsed != null) return parsed;
    }

    for (final object in jsonObjects(text)) {
      final hasName = object.containsKey('name');
      final hasArgs =
          object.containsKey('arguments') || object.containsKey('parameters');
      if (hasName && hasArgs) return object;
    }
    return null;
  }

  /// Membuang blok tool call dari teks agar tidak tampil di bubble chat.
  static String strip(String text) {
    var result = text;
    while (true) {
      final start = result.indexOf(tagOpen);
      if (start == -1) break;
      final end = result.indexOf(tagClose, start + tagOpen.length);
      if (end == -1) {
        result = result.substring(0, start);
        break;
      }
      result = result.replaceRange(start, end + tagClose.length, '');
    }
    return result.trim();
  }

  static String _unwrapCodeFence(String input) {
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(input);
    return fence?.group(1)?.trim() ?? input;
  }

  static Map<String, dynamic>? _tryParseJson(String input) {
    try {
      final value = jsonDecode(input);
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return value.cast<String, dynamic>();
    } catch (_) {
      // Bukan JSON valid.
    }
    return null;
  }

  /// Mengambil semua objek JSON seimbang (lebih toleran dari `jsonDecode`).
  static Iterable<Map<String, dynamic>> jsonObjects(String text) sync* {
    var depth = 0;
    var start = -1;
    var inString = false;
    var escaped = false;

    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (code == _backslash) {
          escaped = true;
        } else if (code == _quote) {
          inString = false;
        }
        continue;
      }
      if (code == _quote) {
        inString = true;
      } else if (code == _braceOpen) {
        if (depth == 0) start = i;
        depth++;
      } else if (code == _braceClose) {
        depth--;
        if (depth == 0 && start != -1) {
          final candidate = _tryParseJson(text.substring(start, i + 1));
          if (candidate != null) yield candidate;
          start = -1;
        }
      }
    }
  }
}
