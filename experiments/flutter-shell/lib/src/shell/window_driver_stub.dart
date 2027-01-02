import 'window_driver_base.dart';

/// Web 等没有 `dart:io` 的平台：不启用自绘窗口条。
bool get nativeWindowChromeSupported => false;

ZtWindowDriver createWindowDriver() => const ZtNoopWindowDriver();

void initializeNativeWindowChrome() {}
