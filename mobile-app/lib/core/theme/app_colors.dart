import 'package:flutter/material.dart';

/// Liquid Glass design tokens (xem docs/rules/rule_ui_ux_liquid_glass.md).
/// Đồng bộ với CSS variables trong web-app/static/index.html.
abstract final class AppColors {
  static const background = Color(0xFF000000); // AMOLED đen tuyền
  static const glass = Color(0xC71C1C1E); // #1C1C1E @ ~0.78
  static const dock = Color(0xE0161618); // #161618 @ ~0.88
  static const rim = Color(0x24FFFFFF); // viền phản quang 0.75dp
  static const pill = Color(0x1FFFFFFF);

  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFF8E8E93);

  static const accent = Color(0xFFFF6900); // Mi Orange — màu nhấn thương hiệu
  static const blue = Color(0xFF0A84FF);
  static const good = Color(0xFF34C759);
  static const warn = Color(0xFFFF9F0A);
  static const bad = Color(0xFFFF453A);
}

abstract final class AppRadius {
  static const card = 22.0;
  static const dock = 32.0;
  static const field = 14.0;
}
