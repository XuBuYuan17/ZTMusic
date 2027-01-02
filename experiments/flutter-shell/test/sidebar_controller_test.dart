import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/shell/sidebar_controller.dart';

void main() {
  test('侧栏控制器只在首帧和跨越 1120px 时自动收起展开', () {
    final controller = SidebarController();
    controller.updateWidth(1440);
    expect(controller.collapsed, isFalse);

    controller.toggle();
    expect(controller.collapsed, isTrue);
    controller.updateWidth(1280);
    expect(controller.collapsed, isTrue, reason: '同一档调整窗口保留手动状态');

    controller.updateWidth(1020);
    expect(controller.collapsed, isTrue);
    controller.toggle();
    expect(controller.collapsed, isFalse, reason: '窄屏仍可手动展开');
    controller.updateWidth(1100);
    expect(controller.collapsed, isFalse);

    controller.updateWidth(1440);
    expect(controller.collapsed, isFalse);
    controller.toggle();
    controller.updateWidth(1020);
    expect(controller.collapsed, isTrue, reason: '跨档重新触发窄屏自动收起');

    final narrow = SidebarController();
    narrow.updateWidth(1020);
    expect(narrow.collapsed, isTrue);
    narrow.updateWidth(1440);
    expect(narrow.collapsed, isFalse);
  });

  test('展开宽度沿用 260/236/68 三档', () {
    expect(
      SidebarController.widthFor(collapsed: false, windowWidth: 1440),
      SidebarController.expandedWidth,
    );
    expect(
      SidebarController.widthFor(collapsed: false, windowWidth: 1280),
      SidebarController.expandedWidth,
    );
    expect(
      SidebarController.widthFor(collapsed: false, windowWidth: 1279),
      SidebarController.narrowExpandedWidth,
    );
    expect(
      SidebarController.widthFor(collapsed: false, windowWidth: 1120),
      SidebarController.narrowExpandedWidth,
    );
    expect(
      SidebarController.widthFor(collapsed: true, windowWidth: 1440),
      SidebarController.collapsedWidth,
    );
  });
}
