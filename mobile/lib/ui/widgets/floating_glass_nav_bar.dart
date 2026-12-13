import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

const kDockSpacer = SizedBox(height: 100);

class NavTabItem {
  const NavTabItem({required this.label, required this.icon, required this.activeIcon});
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class FloatingGlassNavBar extends StatelessWidget {
  const FloatingGlassNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<NavTabItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.dock),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            height: 62,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.dock,
              borderRadius: BorderRadius.circular(AppRadius.dock),
              border: Border.all(color: AppColors.rim, width: 0.75),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / items.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutBack,
                      left: currentIndex * itemWidth,
                      top: 0,
                      bottom: 0,
                      width: itemWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(AppRadius.dock - 6),
                          border: Border.all(color: AppColors.accent.withValues(alpha: 0.45), width: 0.75),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onTap(i),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    i == currentIndex ? items[i].activeIcon : items[i].icon,
                                    size: 20,
                                    color: i == currentIndex ? AppColors.textPrimary : AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    items[i].label,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: i == currentIndex ? FontWeight.w700 : FontWeight.w500,
                                      color: i == currentIndex ? AppColors.textPrimary : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
