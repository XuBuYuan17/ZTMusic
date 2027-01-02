import 'dart:io' show Directory, Platform;

import 'package:path_provider/path_provider.dart';

bool get isWebHost => false;
bool get isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');
bool get isAndroidHost => Platform.isAndroid;
bool get isIOSHost => Platform.isIOS;
String get platformPathSeparator => Platform.pathSeparator;

Future<String?> defaultAppSupportDir() async {
  final Directory dir = await getApplicationSupportDirectory();
  return dir.path;
}

Future<void> defaultEnsureDirectory(String dir) async {
  await Directory(dir).create(recursive: true);
}
