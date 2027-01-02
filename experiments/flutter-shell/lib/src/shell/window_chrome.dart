import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/hover_builder.dart';
import '../widgets/pressable.dart';
import 'window_driver.dart';

/// PC 桌面自绘窗口条，对照 `origin/DEV:src/lib/components/WindowTitleBar.svelte`
/// + `src/styles/shell.css`：
/// - `--win-ctrl-safe-top: 54px` 的顶部安全区；
/// - 右上角 `--win-ctrl-top/right: 8px`、高 38px 的半透明浮动药丸；
/// - 按钮：置顶（DEV 之外按用户要求追加的固定按钮）、最小化、最大化/还原、关闭；
/// 空白区域可拖动窗口，双击交给系统标题栏双击语义。
class ZtWindowTitleBar extends ConsumerStatefulWidget {
  const ZtWindowTitleBar({super.key});

  /// `--win-ctrl-safe-top`
  static const double height = 54;

  /// `--win-ctrl-top` / `--win-ctrl-height`
  static const double pillTop = 8;
  static const double pillHeight = 38;

  /// `--win-ctrl-right`
  static const double pillRight = 8;

  /// `.win-ctrl-pill button { width: 30px; height: 30px }`
  static const double buttonSize = 30;

  /// `.win-ctrl-pill { gap: 2px; padding: 0 6px }`
  static const double pillGap = 2;
  static const double pillPadding = 6;

  @override
  ConsumerState<ZtWindowTitleBar> createState() => _ZtWindowTitleBarState();
}

class _ZtWindowTitleBarState extends ConsumerState<ZtWindowTitleBar> {
  StreamSubscription<bool>? _maxSub;
  ZtWindowDriver? _driver;
  bool _maximized = false;
  bool _pinned = false;
  DateTime? _lastPointerDownAt;
  Offset? _lastPointerDownPos;

  @override
  void initState() {
    super.initState();
    final driver = ref.read(windowDriverProvider);
    _bind(driver);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      initializeNativeWindowChrome();
      _refreshWindowState();
    });
  }

  void _bind(ZtWindowDriver driver) {
    _driver = driver;
    _maxSub?.cancel();
    _maxSub = driver.maximizedChanges.listen((value) {
      if (mounted && _maximized != value) {
        setState(() => _maximized = value);
      }
    });
  }

  Future<void> _refreshWindowState() async {
    final driver = _driver;
    if (driver == null) return;
    try {
      final results = await Future.wait<bool>(<Future<bool>>[
        driver.isMaximized(),
        driver.isAlwaysOnTop(),
      ]);
      if (!mounted) return;
      setState(() {
        _maximized = results[0];
        _pinned = results[1];
      });
    } catch (_) {
      // 驱动不可用时保持默认未最大化 / 未置顶。
    }
  }

  @override
  void dispose() {
    _maxSub?.cancel();
    super.dispose();
  }

  Future<void> _togglePin() async {
    final driver = _driver;
    if (driver == null) return;
    final next = !_pinned;
    setState(() => _pinned = next);
    try {
      await driver.setAlwaysOnTop(next);
      final actual = await driver.isAlwaysOnTop();
      if (mounted) setState(() => _pinned = actual);
    } catch (_) {
      if (mounted) setState(() => _pinned = !next);
    }
  }

  Future<void> _toggleMaximize() async {
    final driver = _driver;
    if (driver == null) return;
    try {
      await driver.toggleMaximize();
      final maximized = await driver.isMaximized();
      if (mounted) setState(() => _maximized = maximized);
    } catch (_) {}
  }

  Future<void> _minimize() async {
    try {
      await _driver?.minimize();
    } catch (_) {}
  }

  Future<void> _close() async {
    try {
      await _driver?.close();
    } catch (_) {}
  }

  void _handlePointerDown(PointerDownEvent event) {
    final driver = _driver;
    if (driver == null || event.buttons != kPrimaryButton) return;
    final now = DateTime.now();
    final lastAt = _lastPointerDownAt;
    final lastPos = _lastPointerDownPos;
    final isDoubleClick = lastAt != null &&
        lastPos != null &&
        now.difference(lastAt) <= const Duration(milliseconds: 350) &&
        (event.position - lastPos).distance <= 6;
    if (isDoubleClick) {
      _lastPointerDownAt = null;
      _lastPointerDownPos = null;
      driver.doubleClickTitleBar();
      return;
    }
    _lastPointerDownAt = now;
    _lastPointerDownPos = event.position;
    driver.startDragging();
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    // 颜色取自 DEV `--floating-chrome-bg` / `--floating-chrome-border`，随主题插值。
    final pillFill = c.resolve(
      dark: const Color(0xC7202022),
      light: const Color(0xC7F6F5F2),
    );
    final pillBorder = c.resolve(
      dark: Colors.white.withValues(alpha: 0.14),
      light: const Color(0x1A1D1D1F),
    );

    final dragArea = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _handlePointerDown,
      child: const SizedBox.expand(),
    );

    final pill = Container(
      height: ZtWindowTitleBar.pillHeight,
      padding: const EdgeInsets.symmetric(
        horizontal: ZtWindowTitleBar.pillPadding,
      ),
      decoration: BoxDecoration(
        color: pillFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: pillBorder),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0x24000000),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _TitleBarButton(
            key: const ValueKey<String>('window-control-pin'),
            icon: _pinned ? Icons.push_pin : Icons.push_pin_outlined,
            semanticLabel: _pinned ? '取消置顶' : '置顶窗口',
            tooltip: _pinned ? '取消置顶' : '置顶',
            active: _pinned,
            size: 17,
            onTap: _togglePin,
          ),
          _TitleBarButton(
            key: const ValueKey<String>('window-control-minimize'),
            icon: Icons.minimize_rounded,
            semanticLabel: '最小化',
            tooltip: '最小化',
            size: 18,
            onTap: _minimize,
          ),
          _TitleBarButton(
            key: const ValueKey<String>('window-control-maximize'),
            icon: _maximized ? Icons.filter_none : Icons.crop_square,
            semanticLabel: _maximized ? '还原' : '最大化',
            tooltip: _maximized ? '还原' : '最大化',
            size: _maximized ? 15 : 14,
            onTap: _toggleMaximize,
          ),
          _TitleBarButton(
            key: const ValueKey<String>('window-control-close'),
            icon: Icons.close_rounded,
            semanticLabel: '关闭窗口',
            tooltip: '关闭',
            size: 18,
            danger: true,
            onTap: _close,
          ),
        ],
      ),
    );

    return SizedBox(
      height: ZtWindowTitleBar.height,
      child: Semantics(
        container: false,
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: dragArea),
            Positioned(
              top: ZtWindowTitleBar.pillTop,
              right: ZtWindowTitleBar.pillRight,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {},
                child: pill,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `.win-ctrl-pill button`：30px 圆形图标键，悬停按深浅主题提亮，关闭键悬停变危险色。
class _TitleBarButton extends StatelessWidget {
  const _TitleBarButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.tooltip,
    required this.size,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final IconData icon;
  final String semanticLabel;
  final String tooltip;
  final double size;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration =
        ZtMotion.effective(context, const Duration(milliseconds: 150));

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 450),
      child: ZtHoverBuilder(
        builder: (context, hovered, _) {
          final Color background;
          if (hovered) {
            background = danger
                ? c.danger
                : c.resolve(
                    dark: Colors.white.withValues(alpha: 0.14),
                    light: Colors.black.withValues(alpha: 0.08),
                  );
          } else {
            background = Colors.transparent;
          }
          final Color foreground;
          if (hovered && danger) {
            foreground = Colors.white;
          } else if (active) {
            foreground = c.accent;
          } else {
            foreground = hovered ? c.text : c.textSecondary;
          }
          return ZtPressable(
            semanticLabel: semanticLabel,
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            pressedScale: 0.92,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.ease,
              width: ZtWindowTitleBar.buttonSize,
              height: ZtWindowTitleBar.buttonSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: background,
              ),
              child: Center(
                child: Icon(icon, size: size, color: foreground),
              ),
            ),
          );
        },
      ),
    );
  }
}
