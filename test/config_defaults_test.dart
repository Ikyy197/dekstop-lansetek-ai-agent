import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lensetek_desktop/core/agent/agent_loop.dart';
import 'package:lensetek_desktop/core/engine/engine_config.dart';
import 'package:lensetek_desktop/core/engine/engine_locator.dart';
import 'package:lensetek_desktop/core/settings/settings_store.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default temperature 0.4 dan threads recommendedThreads konsisten', () async {
    final expectedThreads = EngineConfig.recommendedThreads();
    expect(EngineConfig.defaultTemperature, 0.4);
    expect(EngineConfig(modelPath: 'm.gguf').threads, expectedThreads);
    expect(EngineConfig(modelPath: 'm.gguf', threads: 3).threads, 3);
    expect(const AgentConfig().temperature, 0.4);

    final settings = AppSettings();
    expect(settings.temperature, 0.4);
    expect(settings.threads, expectedThreads);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = await SettingsStore.load();
    expect(store.settings.temperature, 0.4);
    expect(store.settings.threads, expectedThreads);
  });

  test('LENSETEK_MODELS_DIR dipakai sebagai folder prioritas teratas', () {
    final envDir = Directory.systemTemp.createTempSync('lensetek_env_models_');
    addTearDown(() {
      try {
        envDir.deleteSync(recursive: true);
      } catch (_) {
        // Diabaikan.
      }
    });
    final modelFile = File(p.join(envDir.path, 'env-model.gguf'))
      ..writeAsBytesSync(List<int>.filled(1024 * 1024, 0));

    final dirs = EngineLocator.modelDirs(modelsDirEnv: '  ${envDir.path}  ');
    expect(dirs.first, p.normalize(p.absolute(envDir.path)));
    final found = EngineLocator.findModels(modelsDirEnv: envDir.path);
    expect(found.any((m) => p.equals(m.path, modelFile.path)), isTrue);

    // Fallback relatif executable: ./bin dan ./models di samping binary.
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final bins = EngineLocator.binaryCandidates();
    expect(bins, contains(p.join(exeDir, EngineLocator.executableName)));
    expect(bins, contains(p.join(exeDir, 'bin', EngineLocator.executableName)));
    expect(
      bins,
      contains(p.join(Directory.current.path, 'bin', EngineLocator.executableName)),
    );
    expect(dirs, contains(p.join(exeDir, 'models')));
  });
}
