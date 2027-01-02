import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/window_chrome.dart';
import '../../shell/window_driver.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';

bool useSongSheet(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final platform =
      ProviderScope.containerOf(context, listen: false).read(platformProvider);
  return shouldUseMobileLayout(
    width: size.width,
    height: size.height,
    isAndroid: platform == TargetPlatform.android,
  );
}

/// DEV `menuPosition(kind: 'point')`：右键取指针，更多按钮取触发控件的中心。
Future<void> showSongPopup(BuildContext context,
    {Offset? position, required Widget child}) {
  final RenderBox box = context.findRenderObject()! as RenderBox;
  final Offset anchor =
      position ?? box.localToGlobal(box.size.center(Offset.zero));
  return showGeneralDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    barrierLabel: '关闭歌曲菜单',
    barrierDismissible: true,
    transitionDuration: ZtMotion.effective(context, ZtMotion.menu),
    pageBuilder: (context, animation, _) => Consumer(
      builder: (context, ref, _) {
        final double inset = ref.watch(windowChromeSupportedProvider)
            ? ZtWindowTitleBar.height
            : 0;
        final ZtColors c = ZtColors.of(context);
        final FocusScopeNode scope = FocusScope.of(context);
        void focusEdge(bool first) {
          final List<FocusNode> items = scope.traversalDescendants.toList();
          if (items.isEmpty) return;
          final FocusNode node = first ? items.first : items.last;
          node.requestFocus();
          Scrollable.ensureVisible(node.context!);
        }

        return CustomSingleChildLayout(
          delegate: _PointLayout(anchor, inset),
          child: FadeTransition(
            opacity: animation.drive(CurveTween(curve: ZtMotion.panelEnter)),
            child: DecoratedBox(
              key: const ValueKey<String>('song-popup'),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ZtRadii.lg),
                boxShadow: ZtShadows.lg(
                    dark: Theme.of(context).brightness == Brightness.dark),
              ),
              child: Material(
                color: c.elevated,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: c.divider),
                  borderRadius: BorderRadius.circular(ZtRadii.lg),
                ),
                clipBehavior: Clip.antiAlias,
                child: CallbackShortcuts(
                  bindings: <ShortcutActivator, VoidCallback>{
                    const SingleActivator(LogicalKeyboardKey.arrowDown):
                        scope.nextFocus,
                    const SingleActivator(LogicalKeyboardKey.arrowUp):
                        scope.previousFocus,
                    const SingleActivator(LogicalKeyboardKey.home): () =>
                        focusEdge(true),
                    const SingleActivator(LogicalKeyboardKey.end): () =>
                        focusEdge(false),
                  },
                  child: Semantics(
                      label: '歌曲操作菜单', explicitChildNodes: true, child: child),
                ),
              ),
            ),
          ),
        );
      },
    ),
    // 淡入放在浮层自身而不是整屏路由上。
    transitionBuilder: (context, animation, secondaryAnimation, child) => child,
  );
}

void showSongMenuTip(
    ScaffoldMessengerState messenger, ZtColors c, String text) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text, style: TextStyle(fontSize: 13, color: c.text)),
        backgroundColor: c.elevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
}

/// 子页、信息展开、窗口缩放都会改变实际尺寸，布局时重新钳制到可见区。
class _PointLayout extends SingleChildLayoutDelegate {
  const _PointLayout(this.anchor, this.inset);
  final Offset anchor;
  final double inset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0.0, constraints.maxWidth - 24),
        maxHeight:
            math.min(620.0, math.max(0.0, constraints.maxHeight - inset - 24)),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double minTop = math.min(size.height, inset + 12);
    final double maxTop = math.max(minTop, size.height - childSize.height - 12);
    return Offset(
      anchor.dx.clamp(12.0, math.max(12.0, size.width - childSize.width - 12)),
      anchor.dy.clamp(minTop, maxTop),
    );
  }

  @override
  bool shouldRelayout(_PointLayout oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.inset != inset;
}
