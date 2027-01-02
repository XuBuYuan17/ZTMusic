import 'package:flutter/material.dart';

import '../theme/motion.dart';
import 'desktop_sidebar.dart';

const sidebarDrawerPanelKey = ValueKey('sidebar-drawer-panel');

/// 独立的模态路由接管焦点、Esc 和遮罩点击，不改桌面 Row 的布局或折叠状态。
Future<void> showSidebarDrawer(BuildContext context) {
  final reduced = ZtMotion.reduced(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭侧拉面板',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: ZtMotion.effective(context, ZtMotion.panel),
    pageBuilder: (context, animation, secondaryAnimation) {
      final panel = Material(
        key: sidebarDrawerPanelKey,
        type: MaterialType.transparency,
        child: DesktopSidebar.drawer(
          onClose: () => Navigator.of(context).pop(),
        ),
      );
      return SafeArea(
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            height: double.infinity,
            child: reduced
                ? panel
                : SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(-1, 0),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(
                      parent: animation,
                      curve: ZtMotion.panelEnter,
                      reverseCurve: ZtMotion.panelExitCurve,
                    )),
                    child: panel,
                  ),
          ),
        ),
      );
    },
    transitionBuilder: (_, __, ___, child) => child,
  );
}
