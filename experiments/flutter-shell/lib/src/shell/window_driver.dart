import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'window_driver_base.dart';
export 'window_driver_base.dart';
import 'window_driver_stub.dart' if (dart.library.io) 'window_driver_io.dart'
    as platform;

/// 当前平台是否启用自绘窗口控制条（Windows 原生桌面；Web / 手持端 / 测试默认关闭）。
final windowChromeSupportedProvider = Provider<bool>(
  (ref) => platform.nativeWindowChromeSupported,
);

/// 原生窗口操作驱动；测试可 `overrideWithValue(假驱动)`。
final windowDriverProvider = Provider<ZtWindowDriver>((ref) {
  if (!ref.watch(windowChromeSupportedProvider)) {
    return const ZtNoopWindowDriver();
  }
  return platform.createWindowDriver();
});

/// 隐藏 Windows 原生标题栏与系统按钮；可重复调用。
void initializeNativeWindowChrome() => platform.initializeNativeWindowChrome();
