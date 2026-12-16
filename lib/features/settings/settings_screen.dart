import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/app_core.dart';
import '../../ui/theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.core});

  final AppCore core;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _pickWorkspace() async {
    final path = await getDirectoryPath(confirmButtonText: 'Pilih folder');
    if (path == null) return;
    widget.core.settings.workspacePath = path;
    await widget.core.saveSettings();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Workspace: $path')),
    );
  }

  Future<void> _openWorkspace() async {
    final path = widget.core.settings.workspacePath;
    if (path.isEmpty) return;
    try {
      final target = Directory(path).existsSync() ? path : Directory.current.path;
      if (Platform.isWindows) {
        await Process.run('explorer', <String>[target]);
      } else if (Platform.isMacOS) {
        await Process.run('open', <String>[target]);
      } else {
        await Process.run('xdg-open', <String>[target]);
      }
    } catch (_) {
      // Diabaikan.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.core,
      builder: (context, _) {
        final core = widget.core;
        final settings = core.settings;
        final scheme = Theme.of(context).colorScheme;
        final maxSteps = settings.maxSteps;

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  'Preferensi agent & workspace. Semua data tetap di mesin ini.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 20),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.tune, color: scheme.primary),
                            const SizedBox(width: 10),
                            const Text('Agent', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          ],
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: settings.language,
                          decoration: const InputDecoration(labelText: 'Bahasa sistem prompt'),
                          items: const [
                            DropdownMenuItem(value: 'id', child: Text('Bahasa Indonesia')),
                            DropdownMenuItem(value: 'en', child: Text('English')),
                          ],
                          onChanged: (value) async {
                            if (value == null) return;
                            settings.language = value;
                            await core.saveSettings();
                            setState(() {});
                          },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            SizedBox(
                              width: 110,
                              child: Text('Max step', style: TextStyle(color: scheme.onSurfaceVariant)),
                            ),
                            Expanded(
                              child: Slider(
                                value: maxSteps.toDouble().clamp(1, 12),
                                min: 1,
                                max: 12,
                                divisions: 11,
                                label: '$maxSteps',
                                onChanged: (value) async {
                                  settings.maxSteps = value.round();
                                  await core.saveSettings();
                                  setState(() {});
                                },
                              ),
                            ),
                            Text('$maxSteps tool-call'),
                          ],
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto-approve aksi destruktif'),
                          subtitle: const Text(
                            'Jika mati: setiap tulis/hapus/command memunculkan dialog persetujuan (HITL).',
                          ),
                          value: settings.autoApprove,
                          onChanged: (value) async {
                            settings.autoApprove = value;
                            await core.saveSettings();
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.folder_outlined, color: scheme.primary),
                            const SizedBox(width: 10),
                            const Text('Workspace', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            const Spacer(),
                            OutlinedButton.icon(
                              onPressed: _openWorkspace,
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: const Text('Buka'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonalIcon(
                              onPressed: _pickWorkspace,
                              icon: const Icon(Icons.drive_folder_upload, size: 16),
                              label: const Text('Ganti folder'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SelectableText(
                          settings.workspacePath,
                          style: monoStyle(context, size: 12),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Semua tool file & shell dipagari ke folder ini. Path di luar workspace ditolak.',
                          style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.info_outline, color: scheme.primary),
                            const SizedBox(width: 10),
                            const Text('Tentang spike ini', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const _ScopeRow(ok: true, text: 'llama-server sebagai sidecar (spawn, health-check, auto-restart, kill tree)'),
                        const _ScopeRow(ok: true, text: 'Chat streaming (SSE) + markdown + metrik TTFT'),
                        const _ScopeRow(ok: true, text: 'Agent loop 1:1 dari cli-agent/agent.py + parser tool-call ganda'),
                        const _ScopeRow(ok: true, text: 'Tool workspace: list/read/write/edit/search/run_command'),
                        const _ScopeRow(ok: true, text: 'Persetujuan HITL + safety guard perintah berbahaya'),
                        const _ScopeRow(ok: false, text: 'RAG SQLite + embedding hash (fase 3)'),
                        const _ScopeRow(ok: false, text: 'MCP, skills, plugin, voice, updater (fase 2–5)'),
                        const SizedBox(height: 10),
                        Text(
                          'Roadmap lengkap: ANALISIS-KONVERSI-FLUTTER.md',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: core.chat.busy ? null : core.chat.clear,
                      icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                      label: const Text('Reset percakapan'),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScopeRow extends StatelessWidget {
  const _ScopeRow({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 16,
            color: ok ? kBrand : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: ok ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
