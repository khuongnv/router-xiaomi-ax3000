import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

void showMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Hiển thị kết quả gọi API ghi (code == 0 là thành công).
void showResult(BuildContext context, Map<String, dynamic> r) =>
    showMessage(context, r['code'] == 0 ? '✓ Thành công' : '✗ ${r['msg'] ?? 'Lỗi ${r['code']}'}');

String errorText(Object e) => '$e'.replaceFirst('Exception: ', '');

Future<bool> confirmAction(BuildContext context, String message, {bool destructive = false, String ok = 'Đồng ý'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(backgroundColor: AppColors.bad) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ??
    false;

/// Khoảng trống cuối danh sách để nội dung không bị dock nổi che.
const kDockSpacer = SizedBox(height: 110);
