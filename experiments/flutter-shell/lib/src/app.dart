import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shell/app_shell.dart';
import 'state/providers.dart';
import 'theme/app_theme.dart';
import 'theme/motion.dart';

class ZtExperimentApp extends ConsumerWidget {
  const ZtExperimentApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: '哲听 Flutter 实验',
      debugShowCheckedModeBanner: false,
      theme: buildZtTheme(Brightness.light),
      darkTheme: buildZtTheme(Brightness.dark),
      themeMode: mode,
      themeAnimationDuration: ZtMotion.medium,
      themeAnimationCurve: ZtMotion.emphasized,
      home: const AppShell(),
    );
  }
}
