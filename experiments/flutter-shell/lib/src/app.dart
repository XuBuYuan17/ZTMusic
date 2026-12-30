import 'package:flutter/material.dart';

import 'screens/library_screen.dart';
import 'screens/player_screen.dart';
import 'screens/settings_screen.dart';
import 'theme.dart';

class ZtExperimentApp extends StatelessWidget {
  const ZtExperimentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '哲听 Flutter 实验',
      debugShowCheckedModeBanner: false,
      theme: buildZtTheme(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          PlayerScreen(),
          LibraryScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        backgroundColor: const Color(0xFF0F1425),
        indicatorColor: const Color(0xFF7C6CF0).withValues(alpha: 0.28),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.play_circle_outline),
            selectedIcon: Icon(Icons.play_circle),
            label: '播放',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(Icons.library_music),
            label: '资料库',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
