import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';

/// 原版 `--settings-group`：浅色 #fff，深色 #1c1c1e。
Color settingsGroupColor(BuildContext context) {
  final bool isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark ? const Color(0xFF1C1C1E) : Colors.white;
}

/// 设置子页统一骨架：与设置首页一致的左右内边距、840 居中宽度、
/// 桌面端强调色竖条大标题与返回按钮，手持端沿用 [ZtPageTitle] 品牌行。
class SettingsSubpage extends StatelessWidget {
  const SettingsSubpage({
    super.key,
    required this.title,
    this.subtitle,
    this.isMobile = false,
    this.onBack,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final bool isMobile;
  final VoidCallback? onBack;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final double pad = isMobile ? 16.0 : 8.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (isMobile)
                  ZtPageTitle(
                    title: title,
                    subtitle: subtitle,
                    showBrand: true,
                    onBack: onBack,
                  )
                else
                  _SubpageTitle(title: title, onBack: onBack),
                if (!isMobile && subtitle != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                ...children,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 桌面端子页标题：强调色竖条 + 34px 标题 + 可选返回键，对齐设置首页 `_title`。
class _SubpageTitle extends StatelessWidget {
  const _SubpageTitle({required this.title, this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Row(
        children: <Widget>[
          if (onBack != null) ...<Widget>[
            ZtPressable(
              onTap: onBack,
              borderRadius: BorderRadius.circular(999),
              hoverColor: c.hover,
              pressedScale: 0.94,
              semanticLabel: '返回',
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.arrow_back, size: 22, color: c.accent),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Container(
            width: 4,
            height: 29,
            decoration: BoxDecoration(
              color: c.accent,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 34,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置分组卡片：实色背景、12 圆角、无描边（原版 `.m-settings-list`）。
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: settingsGroupColor(context),
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// 分组小标题：原版 `.m-settings-section > h2`，13px 常规字重次级色。
class SettingsSectionTitle extends StatelessWidget {
  const SettingsSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          fontWeight: FontWeight.w400,
          color: c.textSecondary,
        ),
      ),
    );
  }
}

/// 组内分隔线：与设置首页一致，左侧从 58px 起描边。
class SettingsDivider extends StatelessWidget {
  const SettingsDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Divider(height: 1, thickness: 1, indent: 58, color: c.divider);
  }
}

/// 通用设置行：30px 强调色图标位 + 17px 常规字重标题 + 13px 摘要。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.note,
    this.icon,
    this.leading,
    this.trailing,
    this.onTap,
    this.semanticLabel,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    this.minHeight = 54,
  });

  final String title;
  final String? subtitle;
  final String? note;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final Widget? lead = leading ??
        (icon == null
            ? null
            : SizedBox(
                width: 30,
                height: 30,
                child: Center(child: Icon(icon, size: 21, color: c.accent)),
              ));
    final Widget content = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding,
      child: Row(
        children: <Widget>[
          if (lead != null) ...<Widget>[
            lead,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                    color: c.text,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary),
                  ),
                ],
                if (note != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    note!,
                    style: TextStyle(fontSize: 12, height: 1.5, color: c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
    if (onTap == null) {
      return Semantics(label: semanticLabel ?? title, child: content);
    }
    return ZtPressable(
      onTap: onTap,
      hoverColor: c.hover,
      pressedScale: 0.995,
      semanticLabel: semanticLabel ?? title,
      child: content,
    );
  }
}

/// 开关行：可选 30px 图标位与 13px 副标题，整行可点切换。
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool enabled = onChanged != null;
    // 整行可点即切换；点在 Switch 上时内层手势胜出，只会回调一次。
    return ZtPressable(
      onTap: enabled ? () => onChanged!(!value) : null,
      pressedScale: 0.995,
      hoverColor: enabled ? c.hover : null,
      semanticLabel: title,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            if (icon != null) ...<Widget>[
              SizedBox(
                width: 30,
                height: 30,
                child: Center(
                  child: Icon(
                    icon,
                    size: 21,
                    color: enabled ? c.accent : c.textTertiary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 17,
                      height: 1.4,
                      fontWeight: FontWeight.w400,
                      color: enabled ? c.text : c.textTertiary,
                    ),
                  ),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// 自绘单选指示器（不使用已弃用的 Radio groupValue 写法）。
class SettingsRadioDot extends StatelessWidget {
  const SettingsRadioDot({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return AnimatedContainer(
      duration: ZtMotion.effective(context, ZtMotion.fast),
      curve: ZtMotion.standard,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? c.accent : Colors.transparent,
        border: Border.all(
          color: selected ? c.accent : c.textTertiary,
          width: selected ? 0 : 1.5,
        ),
      ),
      child: selected
          ? const Icon(Icons.check, size: 13, color: Colors.white)
          : null,
    );
  }
}

/// 选择胶囊：选中态 accentSoft 底 + accent 描边，切换与悬停走 AnimatedContainer + ZtMotion。
class SettingsChoiceChip extends StatefulWidget {
  const SettingsChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.showCheck = true,
    this.semanticLabel,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool showCheck;
  final String? semanticLabel;

  @override
  State<SettingsChoiceChip> createState() => _SettingsChoiceChipState();
}

class _SettingsChoiceChipState extends State<SettingsChoiceChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool enabled = widget.onTap != null;
    final Color base = widget.selected ? c.accentSoft : c.layer;
    final Color bg = enabled && _hovered ? Color.alphaBlend(c.hover, base) : base;
    final Color fg = widget.selected
        ? (enabled ? c.accent : c.accent.withValues(alpha: 0.6))
        : (enabled ? c.textSecondary : c.textTertiary);
    return MouseRegion(
      onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: enabled ? (_) => setState(() => _hovered = false) : null,
      child: ZtPressable(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(999),
        pressedScale: 0.97,
        semanticLabel: widget.semanticLabel ?? widget.label,
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: widget.selected ? c.accent : c.divider),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (widget.selected && widget.showCheck) ...<Widget>[
                Icon(Icons.check, size: 13, color: c.accent),
                const SizedBox(width: 4),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主按钮：accent 填充，支持禁用、加载态与前置图标。
class SettingsPrimaryButton extends StatelessWidget {
  const SettingsPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool highlighted = onPressed != null || loading;
    final Color fg = highlighted ? Colors.white : c.textTertiary;
    return ZtPressable(
      // 加载态吞掉点击，防重复提交；视觉上仍保持 accent 高亮。
      onTap: loading ? null : onPressed,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: highlighted ? c.hover : null,
      pressedScale: 0.98,
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        height: 46,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: highlighted ? c.accent : c.active,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (loading) ...<Widget>[
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              ),
              const SizedBox(width: 8),
            ] else if (icon != null) ...<Widget>[
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
