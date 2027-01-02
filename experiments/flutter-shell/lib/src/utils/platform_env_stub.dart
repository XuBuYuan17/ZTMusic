/// Web 端平台环境：没有 `dart:io`，也没有本地文件系统。
bool get isWebHost => true;
bool get isFlutterTest => false;
bool get isAndroidHost => false;
bool get isIOSHost => false;
String get platformPathSeparator => '/';

Future<String?> defaultAppSupportDir() async => null;

Future<void> defaultEnsureDirectory(String dir) async {}
