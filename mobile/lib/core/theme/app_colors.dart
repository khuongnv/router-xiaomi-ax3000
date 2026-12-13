import 'package:flutter/material.dart';

/// Liquid Glass design tokens (AMOLED #000000 + Mi Orange #FF6900).
abstract final class AppColors {
  static const background = Color(0xFF000000);
  static const glass = Color(0xC71C1C1E);
  static const dock = Color(0xE0161618);
  static const rim = Color(0x24FFFFFF);
  static const pill = Color(0x1FFFFFFF);

  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFF8E8E93);

  static const accent = Color(0xFFFF6900);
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
