import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'brand_icon.dart';

/// 页面大标题。手持端在标题上方显示「哲听」品牌行；二级页显示返回按钮。
class ZtPageTitle extends StatelessWidget {
  const ZtPageTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.trailing,
    this.showBrand = false,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool showBrand;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBrand)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ZtBrandIcon(size: 18, radius: 5),
                const SizedBox(width: 6),
                Text(
                  '哲听',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.textSecondary),
                ),
              ],
            ),
          ),
        Row(
          children: [
            if (onBack != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: onBack,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.arrow_back, size: 22, color: c.text),
                  ),
                ),
              ),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.text),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(subtitle!, style: TextStyle(fontSize: 12, color: c.textSecondary)),
          ),
      ],
    );
  }
}
