import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:window_manager/window_manager.dart';

import 'window_driver_base.dart';

/// Windows 原生桌面（非 Web、非 widget/unit 测试）启用自绘窗口控制条。
bool get nativeWindowChromeSupported =>
    !kIsWeb &&
    Platform.isWindows &&
    !Platform.environment.containsKey('FLUTTER_TEST');

Window? _resolveHostWindow() {
  final manager = WindowManager.instance;
  final current = manager.getCurrent();
  if (current != null) return current;
  final all = manager.getAll();
  return all.isEmpty ? null : all.first;
}

bool _chromeInitialized = false;

/// 隐藏系统标题栏与系统按钮（`TitleBarStyle.hidden` 文档：Windows 内容延伸到窗口顶边，
/// 其余三边仍保留原生缩放边框）。重复调用安全；窗口尚未可寻址时留待窗口条建好后重试。
void initializeNativeWindowChrome() {
  if (!nativeWindowChromeSupported || _chromeInitialized) return;
  try {
    final window = _resolveHostWindow();
    if (window == null) return;
    window.titleBarStyle = TitleBarStyle.hidden;
    window.isWindowControlButtonsVisible = false;
    _chromeInitialized = true;
  } catch (error) {
    debugPrint('[window] initialize chrome failed: $error');
  }
}

ZtWindowDriver createWindowDriver() {
  if (!nativeWindowChromeSupported) return const ZtNoopWindowDriver();
  return _NativeWindowDriver();
}

class _NativeWindowDriver implements ZtWindowDriver {
  final StreamController<bool> _maximized = StreamController<bool>.broadcast();
  Window? _bound;

  Window? _window() {
    if (_bound != null) return _bound;
    try {
      final resolved = _resolveHostWindow();
      if (resolved == null) return null;
      _bound = resolved;
      resolved.addListener(_onEvent);
      return resolved;
    } catch (error) {
      debugPrint('[window] resolve failed: $error');
      return null;
    }
  }

  void _onEvent(WindowEvent event) {
    final window = _bound;
    if (window == null) return;
    if (event is WindowMaximizedEvent && event.windowId == window.id) {
      _emit(true);
    } else if ((event is WindowRestoredEvent ||
            event is WindowMinimizedEvent) &&
        event.windowId == window.id) {
      _emit(false);
    } else if (event is WindowResizedEvent && event.windowId == window.id) {
      _emit(window.isMaximized);
    }
  }

  void _emit(bool value) {
    if (!_maximized.isClosed) _maximized.add(value);
  }

  @override
  Future<bool> isMaximized() async => _window()?.isMaximized ?? false;

  @override
  Future<bool> isAlwaysOnTop() async => _window()?.isAlwaysOnTop ?? false;

  @override
  Future<void> minimize() async {
    _window()?.minimize();
  }

  @override
  Future<void> toggleMaximize() async {
    final window = _window();
    if (window == null) return;
    if (window.isMaximized) {
      window.unmaximize();
    } else {
      window.maximize();
    }
    _emit(window.isMaximized);
  }

  @override
  Future<void> doubleClickTitleBar() async {
    final window = _window();
    if (window == null) return;
    window.performTitleBarDoubleClick();
  }

  @override
  Future<void> close() async {
    _window()?.close();
  }

  @override
  Future<void> startDragging() async {
    _window()?.startDragging();
  }

  @override
  Future<void> setAlwaysOnTop(bool value) async {
    _window()?.isAlwaysOnTop = value;
  }

  @override
  Stream<bool> get maximizedChanges => _maximized.stream;
}
