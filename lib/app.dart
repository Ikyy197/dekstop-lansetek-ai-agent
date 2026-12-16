import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'core/app_core.dart';
import 'features/chat/chat_screen.dart';
import 'features/models/models_screen.dart';
import 'features/settings/settings_screen.dart';
import 'ui/theme.dart';

class LensetekApp extends StatefulWidget {
  const LensetekApp({super.key, required this.core});

  final AppCore core;

  @override
  State<LensetekApp> createState() => _LensetekAppState();
}

class _LensetekAppState extends State<LensetekApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        await widget.core.shutdown();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lensetek Edge AI Studio',
      debugShowCheckedModeBanner: false,
      theme: buildLensetekTheme(),
      home: HomeShell(core: widget.core),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.core});

  final AppCore core;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: MediaQuery.sizeOf(context).width >= 1100,
            minExtendedWidth: 190,
            selectedIndex: _index,
            onDestinationSelected: (value) => setState(() => _index = value),
            labelType: MediaQuery.sizeOf(context).width >= 1100
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: _BrandMark(extended: MediaQuery.sizeOf(context).width >= 1100),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.forum_outlined),
                selectedIcon: Icon(Icons.forum),
                label: Text('Chat'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.memory_outlined),
                selectedIcon: Icon(Icons.memory),
                label: Text('Models'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune),
                label: Text('Settings'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: [
                ChatScreen(core: widget.core),
                ModelsScreen(core: widget.core),
                SettingsScreen(core: widget.core),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [kBrand, Color(0xFF2F80ED)]),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.bolt, size: 20, color: Colors.black),
        ),
        if (extended) ...[
          const SizedBox(width: 10),
          Text(
            'LENSETEK',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: scheme.onSurface,
            ),
          ),
        ],
      ],
    );
  }
}
