import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';
import 'feedback.dart';

const kDurationPresets = <(String, int)>[
  ('30 phút', 30),
  ('1 tiếng', 60),
  ('2 tiếng', 120),
  ('4 tiếng', 240),
];

Future<bool> showTimedAccessSheet(
  BuildContext context, {
  required BackendApi api,
  required DeviceItem device,
}) async {
  final isTimedNow = device.accessExpiresAt != null && device.desiredAllowed;
  var extend = isTimedNow;
  var minutes = 120;
  final customCtrl = TextEditingController(text: '120');
  var busy = false;

  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          decoration: const BoxDecoration(
            color: Color(0xFF141416),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
                ),
              ),
              const Text('Cho phép có thời hạn', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                '${device.displayName} • ${device.mac}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              if (isTimedNow) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Cộng thêm')),
                    ButtonSegment(value: false, label: Text('Đặt lại từ đầu')),
                  ],
                  selected: {extend},
                  onSelectionChanged: (s) => setState(() => extend = s.first),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, m) in kDurationPresets)
                    ChoiceChip(
                      label: Text(extend ? '+$label' : label),
                      selected: minutes == m,
                      onSelected: (_) {
                        setState(() {
                          minutes = m;
                          customCtrl.text = '$m';
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: customCtrl,
                keyboardType: TextInputType.number,
                onChanged: (v) => setState(() => minutes = int.tryParse(v) ?? 120),
                decoration: const InputDecoration(labelText: 'Số phút (Mac M1 Pro tự chặn khi về 0)'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            try {
                              final msg = await api.setAccessPolicy(device.mac, mode: 'permanent');
                              HapticFeedback.lightImpact();
                              if (ctx.mounted) {
                                Navigator.pop(ctx, true);
                                showMessage(context, msg);
                              }
                            } catch (e) {
                              if (ctx.mounted) showMessage(ctx, e.toString());
                            } finally {
                              if (ctx.mounted) setState(() => busy = false);
                            }
                          },
                    child: const Text('Vĩnh viễn'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setState(() => busy = true);
                              try {
                                final msg = await api.setAccessPolicy(
                                  device.mac,
                                  mode: 'timed',
                                  durationMinutes: minutes < 1 ? 1 : minutes,
                                  extend: extend,
                                );
                                HapticFeedback.lightImpact();
                                if (ctx.mounted) {
                                  Navigator.pop(ctx, true);
                                  showMessage(context, msg);
                                }
                              } catch (e) {
                                if (ctx.mounted) showMessage(ctx, e.toString());
                              } finally {
                                if (ctx.mounted) setState(() => busy = false);
                              }
                            },
                      child: Text(extend ? 'Cộng +${minutes}p' : 'Cho phép ${minutes}p'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  customCtrl.dispose();
  return changed == true;
}

Future<bool> showApproveDeviceSheet(
  BuildContext context, {
  required BackendApi api,
  required String mac,
  required String initialName,
  String initialNotes = '',
}) async {
  final nameCtrl = TextEditingController(text: initialName == mac ? '' : initialName);
  final notesCtrl = TextEditingController(text: initialNotes);
  var allowMode = 'permanent';
  var minutes = 120;
  var busy = false;

  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          decoration: const BoxDecoration(
            color: Color(0xFF141416),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
                  ),
                ),
                const Text('Thêm vào quản lý', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(mac, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Tên quản lý', hintText: 'VD: iPad Bé Bi...'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Ghi chú (tùy chọn)'),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'permanent', label: Text('Vĩnh viễn')),
                    ButtonSegment(value: 'timed', label: Text('Hẹn giờ')),
                    ButtonSegment(value: 'blocked', label: Text('Chặn')),
                  ],
                  selected: {allowMode},
                  onSelectionChanged: (s) => setState(() => allowMode = s.first),
                ),
                if (allowMode == 'timed') ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, m) in kDurationPresets)
                        ChoiceChip(
                          label: Text(label),
                          selected: minutes == m,
                          onSelected: (_) => setState(() => minutes = m),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => busy = true);
                          try {
                            final msg = await api.manageDevice(
                              mac,
                              name: nameCtrl.text.trim().isEmpty ? initialName : nameCtrl.text.trim(),
                              allowMode: allowMode,
                              durationMinutes: allowMode == 'timed' ? minutes : null,
                              notes: notesCtrl.text.trim(),
                            );
                            HapticFeedback.lightImpact();
                            if (ctx.mounted) {
                              Navigator.pop(ctx, true);
                              showMessage(context, msg);
                            }
                          } catch (e) {
                            if (ctx.mounted) showMessage(ctx, e.toString());
                          } finally {
                            if (ctx.mounted) setState(() => busy = false);
                          }
                        },
                  child: Text(busy ? 'Đang lưu...' : 'Lưu vào quản lý'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  nameCtrl.dispose();
  notesCtrl.dispose();
  return changed == true;
}

Future<bool> showManualMacSheet(BuildContext context, {required BackendApi api}) async {
  final macCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final notesCtrl = TextEditingController();
  var allowMode = 'permanent';
  var minutes = 120;
  var busy = false;

  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          decoration: const BoxDecoration(
            color: Color(0xFF141416),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
                  ),
                ),
                const Text('Thêm MAC thủ công', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                TextField(
                  controller: macCtrl,
                  decoration: const InputDecoration(labelText: 'Địa chỉ MAC', hintText: 'AA:BB:CC:11:22:33'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Tên thiết bị'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Ghi chú (tùy chọn)'),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'permanent', label: Text('Vĩnh viễn')),
                    ButtonSegment(value: 'timed', label: Text('Hẹn giờ')),
                    ButtonSegment(value: 'blocked', label: Text('Chặn')),
                  ],
                  selected: {allowMode},
                  onSelectionChanged: (s) => setState(() => allowMode = s.first),
                ),
                if (allowMode == 'timed') ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, m) in kDurationPresets)
                        ChoiceChip(
                          label: Text(label),
                          selected: minutes == m,
                          onSelected: (_) => setState(() => minutes = m),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (macCtrl.text.trim().isEmpty) return;
                          setState(() => busy = true);
                          try {
                            final msg = await api.addManualMac(
                              mac: macCtrl.text.trim(),
                              name: nameCtrl.text.trim(),
                              allowMode: allowMode,
                              durationMinutes: allowMode == 'timed' ? minutes : null,
                              notes: notesCtrl.text.trim(),
                            );
                            HapticFeedback.lightImpact();
                            if (ctx.mounted) {
                              Navigator.pop(ctx, true);
                              showMessage(context, msg);
                            }
                          } catch (e) {
                            if (ctx.mounted) showMessage(ctx, e.toString());
                          } finally {
                            if (ctx.mounted) setState(() => busy = false);
                          }
                        },
                  child: Text(busy ? 'Đang thêm...' : 'Thêm vào quản lý'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  macCtrl.dispose();
  nameCtrl.dispose();
  notesCtrl.dispose();
  return changed == true;
}
