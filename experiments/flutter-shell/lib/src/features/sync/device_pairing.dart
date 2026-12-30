import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';

/// 设备配对卡片（对照 Tauri 版 `DevicePairing.svelte` 的 receive/approve 语义，做本地演示版）：
/// 展示 6 位配对码 + 复制占位，「开始配对」本地转圈 1.5s 后落定为已配对，可刷新配对码。
/// 不发任何真实请求，全部状态只在组件内部。
class DevicePairingCard extends StatefulWidget {
  const DevicePairingCard({super.key});

  @override
  State<DevicePairingCard> createState() => _DevicePairingCardState();
}

class _DevicePairingCardState extends State<DevicePairingCard> {
  static const int _codeLength = 6;

  final Random _random = Random();
  Timer? _pairTimer;
  late String _code = _generateCode();
  bool _pairing = false;
  bool _paired = false;

  @override
  void dispose() {
    _pairTimer?.cancel();
    super.dispose();
  }

  String _generateCode() {
    final buffer = StringBuffer();
    for (var i = 0; i < _codeLength; i++) {
      buffer.write(_random.nextInt(10));
    }
    return buffer.toString();
  }

  void _startPairing() {
    if (_pairing) return;
    _pairTimer?.cancel();
    setState(() {
      _pairing = true;
      _paired = false;
    });
    _pairTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() {
        _pairing = false;
        _paired = true;
      });
    });
  }

  void _refreshCode() {
    _pairTimer?.cancel();
    setState(() {
      _pairing = false;
      _paired = false;
      _code = _generateCode();
    });
  }

  void _copyCode() {
    final c = ZtColors.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    Clipboard.setData(ClipboardData(text: _code));
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '配对码 $_code 已复制（演示）',
            style: TextStyle(fontSize: 13, color: c.text),
          ),
          backgroundColor: c.elevated,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);

    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                ),
                child: Icon(Icons.qr_code_2, size: 19, color: c.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '授权另一台哲听',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '在另一台设备输入下面的 6 位配对码',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              ZtPressable(
                onTap: _refreshCode,
                semanticLabel: '刷新配对码',
                borderRadius: BorderRadius.circular(ZtRadii.md),
                hoverColor: c.hover,
                child: Padding(
                  padding: const EdgeInsets.all(7),
                  child: Icon(Icons.sync, size: 18, color: c.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _CodeDisplay(code: _code, dimmed: _paired, onCopy: _copyCode),
          const SizedBox(height: 14),
          SettingsPrimaryButton(
            label: _pairing ? '正在配对…' : _paired ? '重新配对' : '开始配对',
            icon: _paired ? Icons.check : null,
            loading: _pairing,
            onPressed: _startPairing,
          ),
          const SizedBox(height: 10),
          _PairingStatus(pairing: _pairing, paired: _paired),
          const SizedBox(height: 8),
          Text(
            '两台设备需登录同一账号。演示版只在本地走一遍配对过程，不会连接配对服务。',
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: c.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 6 位配对码：一格一位的大字号等宽风格展示，尾部带复制按钮。
class _CodeDisplay extends StatelessWidget {
  const _CodeDisplay({
    required this.code,
    required this.dimmed,
    required this.onCopy,
  });

  final String code;
  final bool dimmed;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return AnimatedOpacity(
      opacity: dimmed ? 0.45 : 1.0,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      curve: ZtMotion.standard,
      child: Row(
        children: [
          for (var i = 0; i < code.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.elevated,
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  border: Border.all(color: c.divider),
                ),
                child: Text(
                  code[i],
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: c.text,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),
          ZtPressable(
            onTap: onCopy,
            semanticLabel: '复制配对码',
            borderRadius: BorderRadius.circular(ZtRadii.md),
            hoverColor: c.hover,
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Icon(Icons.content_copy, size: 18, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// 配对进度与结果文案：转圈 / 已配对（演示）/ 待开始，切换时用淡入淡出承接。
class _PairingStatus extends StatelessWidget {
  const _PairingStatus({required this.pairing, required this.paired});

  final bool pairing;
  final bool paired;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final String text;
    final Widget leading;
    if (pairing) {
      text = '正在等待另一台设备确认…';
      leading = SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
      );
    } else if (paired) {
      text = '已配对（演示）';
      leading = Icon(Icons.check_circle_outline, size: 16, color: c.accent);
    } else {
      // 演示版没有过期计时器，不承诺时限，只说明可手动刷新。
      text = '配对码仅本次配对有效，可点右上角刷新。';
      leading = Icon(Icons.info_outline, size: 16, color: c.textTertiary);
    }

    return AnimatedSwitcher(
      duration: ZtMotion.effective(context, ZtMotion.fast),
      switchInCurve: ZtMotion.standard,
      switchOutCurve: ZtMotion.standard,
      child: Row(
        key: ValueKey<String>(text),
        children: [
          SizedBox(width: 16, child: Center(child: leading)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: paired ? FontWeight.w700 : FontWeight.w400,
                color: paired ? c.accent : c.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
