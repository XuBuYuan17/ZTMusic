import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/startup/launch_animation.dart';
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
      home: const _LaunchGate(),
    );
  }
}


/// 启动门：先盖一层品牌进场动画（可点击跳过），结束后移除露出外壳。
/// `flutter test` 下直接渲染外壳，避免动画文本干扰 widget 测试与拖慢用例。
class _LaunchGate extends StatefulWidget {
  const _LaunchGate();

  @override
  State<_LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends State<_LaunchGate> {
  bool _showLaunch = !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const AppShell(),
        if (_showLaunch)
          LaunchAnimation(
            onFinished: () {
              if (mounted) setState(() => _showLaunch = false);
            },
          ),
      ],
    );
  }
}
