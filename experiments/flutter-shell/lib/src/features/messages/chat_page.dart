import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.isMine,
    required this.time,
  });

  final String text;
  final bool isMine;
  final String time;
}

const _demoMessages = [
  _ChatMessage(text: '新歌《风的形状》上线了，来听听看', isMine: false, time: '21:02'),
  _ChatMessage(text: '刚听完，副歌那段好抓耳', isMine: true, time: '21:03'),
  _ChatMessage(text: '谢谢！编曲里加了一点海风采样', isMine: false, time: '21:04'),
  _ChatMessage(text: '难怪戴耳机听像站在海边', isMine: true, time: '21:05'),
  _ChatMessage(text: '下个月还有一首慢歌，先给你留个位置', isMine: false, time: '21:06'),
  _ChatMessage(text: '好，到时候第一时间来听', isMine: true, time: '21:07'),
];

/// 私信会话页。不包 Scaffold，返回 Column，需要放在有界高度的容器内。
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    this.isMobile = false,
    this.onBack,
    this.peerName = '岑野',
  });

  final bool isMobile;
  final VoidCallback? onBack;
  final String peerName;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatMessage> _messages = List<_ChatMessage>.of(_demoMessages);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _nowLabel() {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _messages.add(_ChatMessage(text: text, isMine: true, time: _nowLabel()));
      _input.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _scrollToBottom() {
    if (!mounted || !_scroll.hasClients) return;
    final target = _scroll.position.maxScrollExtent;
    if (ZtMotion.reduced(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: ZtMotion.medium,
        curve: ZtMotion.standard,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final canSend = _input.text.trim().isNotEmpty;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 6),
          child: ZtPageTitle(
            title: widget.peerName,
            subtitle: '私信',
            showBrand: widget.isMobile,
            onBack: widget.onBack,
          ),
        ),
        Divider(height: 1, thickness: 1, color: c.divider),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 12),
            itemCount: _messages.length,
            itemBuilder: (_, index) => _MessageBubble(message: _messages[index]),
          ),
        ),
        _buildComposer(c, pad, canSend),
      ],
    );
  }

  Widget _buildComposer(ZtColors c, double pad, bool canSend) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.divider)),
      ),
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _send(),
              style: TextStyle(fontSize: 14, color: c.text),
              cursorColor: c.accent,
              decoration: InputDecoration(
                hintText: '发消息给 ${widget.peerName}…',
                hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
                filled: true,
                fillColor: c.elevated,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: c.divider),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: c.divider),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: c.accent, width: 1.2),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          AnimatedOpacity(
            opacity: canSend ? 1.0 : 0.4,
            duration: ZtMotion.effective(context, ZtMotion.fast),
            child: ZtPressable(
              onTap: canSend ? _send : null,
              pressedScale: 0.9,
              borderRadius: BorderRadius.circular(20),
              semanticLabel: '发送',
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.arrow_upward_rounded,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final _ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final mine = message.isMine;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment:
                    mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: mine ? c.accent : c.surface,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(ZtRadii.lg),
                        topRight: const Radius.circular(ZtRadii.lg),
                        bottomLeft: Radius.circular(mine ? ZtRadii.lg : 4.0),
                        bottomRight: Radius.circular(mine ? 4.0 : ZtRadii.lg),
                      ),
                      border: mine ? null : Border.all(color: c.divider),
                    ),
                    child: Text(
                      message.text,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: mine ? Colors.white : c.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    message.time,
                    style: TextStyle(fontSize: 11, color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
