# messages 功能层

- `ChatPage({Key? key, bool isMobile = false, VoidCallback? onBack, String peerName = '岑野'})` — 私信会话页；不包 Scaffold，根节点为 Column（有界高度内使用）。
- 内置 6 条演示消息；自己右对齐 accent 气泡、对方左对齐 surface 气泡，附时间戳；输入为空时发送按钮禁用并降透明，发送后追加并滚到底部。

建议接入点（当前未改动其他文件）：
- `pages/messages_page.dart` 的私信条目点击时，通过 `shell/app_shell.dart` 增加当前会话状态并渲染 `ChatPage(isMobile: mobile, onBack: ..., peerName: n.title)`。
- 也可独立打开：`Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(body: SafeArea(child: ChatPage(onBack: () => Navigator.pop(context))))))`。
