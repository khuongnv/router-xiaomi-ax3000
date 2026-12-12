import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Một phân đoạn trong thanh thống kê kiêm bộ lọc Liquid Glass.
class StatFilterOption {
  const StatFilterOption({
    required this.key,
    required this.label,
    required this.count,
    this.accentColor = AppColors.accent,
  });

  final String key;
  final String label;
  final int count;
  final Color accentColor;
}

/// Thanh thống kê kiêm bộ lọc chuẩn Liquid Glass x Apple Music HIG.
/// Thay thế ChoiceChip Material 3: chia đều vừa khít chiều ngang màn hình mobile,
/// hiển thị con số thống kê sắc nét ở trên và nhãn ngắn gọn ở dưới.
class GlassStatFilterBar extends StatelessWidget {
  const GlassStatFilterBar({
    super.key,
    required this.options,
    required this.selectedKey,
    required this.onSelected,
  });

  final List<StatFilterOption> options;
  final String selectedKey;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFF121214),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.rim, width: 0.75),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: _StatFilterSegment(
                option: opt,
                selected: opt.key == selectedKey,
                onTap: () => onSelected(opt.key),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatFilterSegment extends StatelessWidget {
  const _StatFilterSegment({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final StatFilterOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = option.accentColor;
    final countColor = selected ? activeColor : AppColors.textPrimary;
    final labelColor = selected ? activeColor.withValues(alpha: 0.92) : AppColors.textSecondary;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? activeColor.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: selected ? activeColor.withValues(alpha: 0.45) : Colors.transparent,
            width: 0.75,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${option.count}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: countColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              option.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: labelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
