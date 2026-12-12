import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class GlassNavItem {
  const GlassNavItem(this.icon, this.label, {this.showBadge = false});
  final IconData icon;
  final String label;
  final bool showBadge;
}

/// Dock điều hướng đáy nổi dạng viên thuốc, con trượt Capsule Pill chuyển động đàn hồi.
class FloatingGlassNavBar extends StatelessWidget {
  const FloatingGlassNavBar({super.key, required this.items, required this.index, required this.onChanged});

  final List<GlassNavItem> items;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.dock);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            height: 66,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.dock,
              borderRadius: radius,
              border: Border.all(color: AppColors.rim, width: 0.75),
            ),
            child: LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth / items.length;
              return Stack(children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 480),
                  curve: Curves.easeOutBack, // spring-like, có độ nảy nhẹ
                  left: w * index,
                  top: 0,
                  bottom: 0,
                  width: w,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: AppColors.pill, borderRadius: BorderRadius.circular(26)),
                  ),
                ),
                Row(children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        label: items[i].label,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(i),
                          child: _NavButton(item: items[i], selected: i == index),
                        ),
                      ),
                    ),
                ]),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected});
  final GlassNavItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.textSecondary;
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      AnimatedScale(
        scale: selected ? 1.08 : 1,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutBack,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(item.icon, color: color, size: 22),
            if (item.showBadge)
              Positioned(
                right: -3,
                top: -2,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppColors.bad,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black, width: 1.2),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 2),
      Text(item.label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
    ]);
  }
}
