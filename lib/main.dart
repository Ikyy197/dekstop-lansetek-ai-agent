import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_core.dart';
import 'core/settings/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await SettingsStore.load();
  final core = AppCore(store);
  await core.init();
  runApp(LensetekApp(core: core));
}
