import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/app_core.dart';
import '../../core/engine/llm_engine.dart';
import '../../core/models/model_info.dart';
import '../../ui/theme.dart';

class ModelsScreen extends StatefulWidget {
  const ModelsScreen({super.key, required this.core});

  final AppCore core;

  @override
  State<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends State<ModelsScreen> {
  late final TextEditingController _portController;
  late final TextEditingController _maxTokensController;
  late int _ctxSize;
  late int _threads;
  late double _temperature;
  bool _saving = false;

  static const List<int> _ctxOptions = <int>[2048, 4096, 8192, 16384, 32768];

  @override
  void initState() {
    super.initState();
    final settings = widget.core.settings;
    _portController = TextEditingController(text: '${settings.port}');
    _maxTokensController = TextEditingController(text: '${settings.maxTokens}');
    _ctxSize = settings.ctxSize;
    _threads = settings.threads;
    _temperature = settings.temperature;
  }

  @override
  void dispose() {
    _portController.dispose();
    _maxTokensController.dispose();
    super.dispose();
  }

  Future<void> _save({bool restart = false}) async {
    final settings = widget.core.settings;
    settings.port = int.tryParse(_portController.text.trim()) ?? settings.port;
    settings.maxTokens = int.tryParse(_maxTokensController.text.trim()) ?? settings.maxTokens;
    settings.ctxSize = _ctxSize;
    settings.threads = _threads;
    settings.temperature = _temperature;

    setState(() => _saving = true);
    try {
      await widget.core.saveSettings();
      if (restart) {
        await widget.core.restartEngine();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(restart ? 'Pengaturan disimpan, engine direstart.' : 'Pengaturan disimpan.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickModel() async {
    const group = XTypeGroup(label: 'GGUF model', extensions: <String>['gguf']);
    final file = await openFile(acceptedTypeGroups: const <XTypeGroup>[group]);
    if (file == null) return;
    await widget.core.selectModel(file.path);
    await widget.core.refreshModels();
  }

  Future<void> _pickBinary() async {
    final group = Platform.isWindows
        ? const XTypeGroup(label: 'Executable', extensions: <String>['exe'])
        : const XTypeGroup(label: 'Executable');
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
    if (file == null) return;
    widget.core.settings.engineBinary = file.path;
    await widget.core.saveSettings();
  }

  Future<void> _openFolder(String path) async {
    if (path.isEmpty) return;
    final dir = Directory(path);
    final target = dir.existsSync() ? path : p.dirname(path);
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', <String>[target]);
      } else if (Platform.isMacOS) {
        await Process.run('open', <String>[target]);
      } else {
        await Process.run('xdg-open', <String>[target]);
      }
    } catch (_) {
      // Diabaikan: hanya kenyamanan.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.core,
      builder: (context, _) {
        final core = widget.core;
        final scheme = Theme.of(context).colorScheme;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Models & runtime', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  'Engine llama.cpp dijalankan sebagai proses lokal; model GGUF dimuat sesuai pilihan di bawah.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                _engineCard(context, core),
                const SizedBox(height: 16),
                _modelsCard(context, core),
                const SizedBox(height: 16),
                _paramsCard(context, core),
                const SizedBox(height: 16),
                _binaryCard(context, core),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _engineCard(BuildContext context, AppCore core) {
    final scheme = Theme.of(context).colorScheme;
    final status = core.engineStatus;
    final (color, label) = switch (status.state) {
      EngineState.ready => (kBrand, 'READY'),
      EngineState.starting => (const Color(0xFFF2C94C), 'STARTING'),
      EngineState.stopping => (const Color(0xFFF2C94C), 'STOPPING'),
      EngineState.error => (const Color(0xFFEB5757), 'ERROR'),
      EngineState.stopped => (const Color(0xFF8A949C), 'STOPPED'),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.memory, color: scheme.primary),
                const SizedBox(width: 10),
                const Text('Engine runtime', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: color.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: color),
                  ),
                ),
                const Spacer(),
                if (status.isBusy)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                if (status.isReady) ...[
                  OutlinedButton.icon(
                    onPressed: () => core.restartEngine(),
                    icon: const Icon(Icons.refresh, size: 17),
                    label: const Text('Restart'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => core.stopEngine(),
                    icon: const Icon(Icons.stop, size: 17),
                    label: const Text('Stop'),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: status.isBusy ? null : () => core.startEngine(),
                    icon: const Icon(Icons.play_arrow, size: 17),
                    label: const Text('Start engine'),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _kv(context, 'Model', core.settings.modelPath.isEmpty ? '(belum dipilih)' : core.settings.modelPath),
            const SizedBox(height: 6),
            _kv(
              context,
              'Endpoint',
              status.isReady ? 'http://127.0.0.1:${status.port}/v1' : '—',
            ),
            if (status.state == EngineState.error && status.message.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
                ),
                child: SelectableText(
                  status.message,
                  style: TextStyle(color: scheme.onErrorContainer, height: 1.4),
                ),
              ),
            ],
            const SizedBox(height: 10),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              dense: true,
              title: Text('Log engine (${core.logs.length} baris)', style: const TextStyle(fontSize: 13)),
              children: [
                Container(
                  height: 220,
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: core.logs.isEmpty
                      ? Text('(belum ada log)', style: TextStyle(color: scheme.onSurfaceVariant))
                      : ListView.builder(
                          reverse: true,
                          itemCount: core.logs.length,
                          itemBuilder: (context, index) {
                            final line = core.logs[core.logs.length - 1 - index];
                            return SelectableText(line, style: monoStyle(context, size: 11.5));
                          },
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _modelsCard(BuildContext context, AppCore core) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.inventory_2_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Text(
                  'Model GGUF (${core.models.length})',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Pindai ulang',
                  onPressed: () => core.refreshModels(),
                  icon: const Icon(Icons.sync),
                ),
                OutlinedButton.icon(
                  onPressed: _pickModel,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Tambah .gguf'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (core.models.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  'Tidak ada .gguf ditemukan. Tambahkan manual, atau unduh model dari Hugging Face.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else
              for (final model in core.models) _modelTile(context, core, model),
          ],
        ),
      ),
    );
  }

  Widget _modelTile(BuildContext context, AppCore core, ModelInfo model) {
    final scheme = Theme.of(context).colorScheme;
    final selected = p.equals(core.settings.modelPath, model.path);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: selected ? scheme.primary.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? scheme.primary.withValues(alpha: 0.55) : scheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
        ),
        title: Text(model.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          '${model.sizeLabel} · ${shortPath(model.path, max: 84)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: IconButton(
          tooltip: 'Buka folder',
          onPressed: () => _openFolder(model.path),
          icon: const Icon(Icons.folder_open_outlined),
        ),
        onTap: () => core.selectModel(model.path),
      ),
    );
  }

  Widget _paramsCard(BuildContext context, AppCore core) {
    final scheme = Theme.of(context).colorScheme;
    final maxThreads = Platform.numberOfProcessors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, color: scheme.primary),
                const SizedBox(width: 10),
                const Text('Parameter inference', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 18,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port server'),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<int>(
                    initialValue: _ctxSize,
                    decoration: const InputDecoration(labelText: 'Context size'),
                    items: _ctxOptions
                        .map((value) => DropdownMenuItem<int>(value: value, child: Text('$value token')))
                        .toList(),
                    onChanged: (value) => setState(() => _ctxSize = value ?? _ctxSize),
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: _maxTokensController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Max token output'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 76,
                  child: Text('Threads', style: TextStyle(color: scheme.onSurfaceVariant)),
                ),
                Expanded(
                  child: Slider(
                    value: _threads.toDouble().clamp(1, maxThreads.toDouble()),
                    min: 1,
                    max: maxThreads.toDouble(),
                    divisions: (maxThreads - 1).clamp(1, 64),
                    label: '$_threads',
                    onChanged: (value) => setState(() => _threads = value.round()),
                  ),
                ),
                Text('$_threads / $maxThreads'),
              ],
            ),
            Row(
              children: [
                SizedBox(
                  width: 76,
                  child: Text('Temp', style: TextStyle(color: scheme.onSurfaceVariant)),
                ),
                Expanded(
                  child: Slider(
                    value: _temperature.clamp(0.0, 1.5),
                    min: 0,
                    max: 1.5,
                    divisions: 30,
                    label: _temperature.toStringAsFixed(2),
                    onChanged: (value) => setState(() => _temperature = value),
                  ),
                ),
                Text(_temperature.toStringAsFixed(2)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => _save(),
                  child: const Text('Simpan'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _saving ? null : () => _save(restart: true),
                  icon: _saving
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.restart_alt, size: 17),
                  label: const Text('Simpan & restart engine'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Catatan: context 8192 + 3B Q4_K_M ≈ 2.5 GB RAM. Turunkan ke 4096 bila RAM < 8 GB.',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _binaryCard(BuildContext context, AppCore core) {
    final scheme = Theme.of(context).colorScheme;
    final binary = core.settings.engineBinary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.settings_applications_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                const Text('Binary llama-server', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _pickBinary,
                  icon: const Icon(Icons.folder_open, size: 17),
                  label: const Text('Pilih…'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SelectableText(
              binary.isEmpty ? '(tidak ditemukan — letakkan di ./bin atau ~/.lensetek-agent/bin)' : binary,
              style: monoStyle(context, size: 12),
            ),
            const SizedBox(height: 8),
            Text(
              'Deteksi otomatis: env LENSETEK_LLAMA_SERVER → folder aplikasi → ./bin → ~/.lensetek-agent/bin → PATH.',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(BuildContext context, String key, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 74,
          child: Text(key, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: monoStyle(context, size: 12),
          ),
        ),
      ],
    );
  }
}
