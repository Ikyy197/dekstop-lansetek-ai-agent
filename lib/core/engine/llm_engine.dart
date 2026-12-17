/// Kontrak engine LLM.
///
/// Saat ini hanya ada satu implementasi ([LlamaServerEngine] yang men-spawn
/// `llama-server.exe`), tetapi antarmuka ini memungkinkan adapter lain
/// (mis. FFI llama.cpp di mobile) tanpa mengubah agent loop.
library;

enum EngineState { stopped, starting, ready, stopping, error }

class EngineStatus {
  final EngineState state;
  final String message;
  final int? port;
  final String? modelName;

  const EngineStatus(
    this.state, {
    this.message = '',
    this.port,
    this.modelName,
  });

  bool get isReady => state == EngineState.ready;
  bool get isBusy =>
      state == EngineState.starting || state == EngineState.stopping;

  @override
  String toString() =>
      'EngineStatus($state, port=$port, model=$modelName, "$message")';
}

class LlmException implements Exception {
  final String message;
  const LlmException(this.message);

  @override
  String toString() => message;
}

/// Fragmen tool call dari SSE (`delta.tool_calls`).
///
/// `arguments` datang bertahap sebagai potongan string JSON, sehingga
/// konsumen harus menyambungnya per [index].
class ToolCallDelta {
  final int index;
  final String? id;
  final String? name;
  final String? arguments;

  const ToolCallDelta({
    required this.index,
    this.id,
    this.name,
    this.arguments,
  });
}

/// Satu potongan respons chat: teks asisten dan/atau fragmen tool call.
class ChatChunk {
  final String text;
  final ToolCallDelta? toolCall;

  const ChatChunk({this.text = '', this.toolCall});
}

abstract class LlmEngine {
  EngineStatus get status;
  Stream<EngineStatus> get statusStream;

  /// Menjalankan engine bila belum siap. Idempoten & aman dipanggil paralel.
  Future<void> ensureStarted();

  Future<void> restart();
  Future<void> stop();

  /// Stream respons asisten.
  ///
  /// [tools] memakai skema OpenAI (`[{"type":"function","function":{...}}]`).
  /// `llama-server` mengubahnya menjadi tool call native lewat chat template
  /// model (spawn tidak mengoper `--jinja` secara eksplisit).
  Stream<ChatChunk> streamChat(
    List<Map<String, dynamic>> messages, {
    double temperature,
    int maxTokens,
    List<String> stop,
    List<Map<String, dynamic>> tools,
  });

  /// Membatalkan completion yang sedang berjalan.
  void cancelActive();
}
