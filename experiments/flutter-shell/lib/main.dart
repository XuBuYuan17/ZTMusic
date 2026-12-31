import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'src/app.dart';
import 'src/app/bootstrap.dart';
import 'src/player/desktop_audio_engine.dart' show isDesktopAudioRuntime;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isDesktopAudioRuntime) {
    try {
      MediaKit.ensureInitialized();
    } catch (e) {
      debugPrint('[main] MediaKit.ensureInitialized failed: $e');
    }
  }
  final ProviderContainer container = ProviderContainer();
  await bootstrapApp(container);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ZtExperimentApp(),
    ),
  );
}
