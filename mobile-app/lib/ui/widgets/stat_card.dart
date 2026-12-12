import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'glass_card.dart';

class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.title, required this.value, this.sub = '', this.valueColor});

  final String title;
  final String value;
  final String sub;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => GlassCard(
        margin: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(title.toUpperCase(),
              style: const TextStyle(fontSize: 11, letterSpacing: 0.6, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: valueColor)),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
            ),
        ]),
      );
}
