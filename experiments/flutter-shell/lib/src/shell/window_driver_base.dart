/// 原生窗口控制抽象：桌面外壳与控制条只依赖这里的接口，测试可注入假实现。
abstract class ZtWindowDriver {
  Future<bool> isMaximized();
  Future<bool> isAlwaysOnTop();
  Future<void> minimize();
  Future<void> toggleMaximize();

  /// 标题栏双击：交给系统原生语义（Win32 `PerformTitleBarDoubleClick`）。
  Future<void> doubleClickTitleBar();
  Future<void> close();
  Future<void> startDragging();
  Future<void> setAlwaysOnTop(bool value);

  /// 窗口最大化 / 还原变化（系统按钮、Win+↑、双击标题栏等都会触发）。
  Stream<bool> get maximizedChanges;
}

/// 非桌面 / Web / 测试环境下的空实现，所有操作都是 no-op。
class ZtNoopWindowDriver implements ZtWindowDriver {
  const ZtNoopWindowDriver();

  @override
  Future<bool> isMaximized() async => false;

  @override
  Future<bool> isAlwaysOnTop() async => false;

  @override
  Future<void> minimize() async {}

  @override
  Future<void> toggleMaximize() async {}

  @override
  Future<void> doubleClickTitleBar() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> startDragging() async {}

  @override
  Future<void> setAlwaysOnTop(bool value) async {}

  @override
  Stream<bool> get maximizedChanges => const Stream<bool>.empty();
}
