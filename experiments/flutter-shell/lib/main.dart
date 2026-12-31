import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/app/bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final ProviderContainer container = ProviderContainer();
  await bootstrapApp(container);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ZtExperimentApp(),
    ),
  );
}
