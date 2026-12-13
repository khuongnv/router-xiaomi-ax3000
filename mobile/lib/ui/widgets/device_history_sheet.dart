import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';

class DeviceHistorySheet extends StatefulWidget {
  const DeviceHistorySheet({
    super.key,
    required this.api,
    required this.device,
    this.onApprove,
    this.onTimer,
    this.onTogglePolicy,
    this.onRename,
    this.onDelete,
  });

  final BackendApi api;
  final DeviceItem device;
  final VoidCallback? onApprove;
  final VoidCallback? onTimer;
  final void Function(String targetMode)? onTogglePolicy;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  State<DeviceHistorySheet> createState() => _DeviceHistorySheetState();
}

class _DeviceHistorySheetState extends State<DeviceHistorySheet> {
  List<OperationLog> _operations = const [];
  List<DeviceEvent> _events = const [];
  bool _showOps = true;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.getDeviceHistory(widget.device.mac);
      if (mounted) {
        setState(() {
          _operations = data.operations;
          _events = data.events;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _eventColor(String type) {
    switch (type) {
      case 'online':
      case 'unblocked':
      case 'whitelisted':
      case 'managed_approved':
        return AppColors.good;
      case 'blocked':
      case 'timed_access_expired':
      case 'device_deleted':
        return AppColors.bad;
      case 'unwhitelisted':
      case 'timed_whitelist_granted':
      case 'timed_whitelist_extended':
        return AppColors.warn;
      case 'new_device':
        return AppColors.blue;
      default:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    final hasTimer = d.accessExpiresAt != null && d.desiredAllowed;

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF141416),
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
        ),
        child: ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Text(
              d.displayName,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.25),
            ),
            const SizedBox(height: 4),
            Text(
              '${d.mac}${d.ips.isNotEmpty ? ' • ${d.ips.first}' : ''}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),

            // Quick Actions Grid
            if (!d.isManaged && widget.onApprove != null)
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onApprove!();
                },
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text('Thêm vào quản lý'),
              ),
            if (d.isManaged)
              Row(
                children: [
                  if (widget.onTimer != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: AppColors.warn.withValues(alpha: 0.55)),
                          foregroundColor: const Color(0xFFFFD166),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onTimer!();
                        },
                        icon: const Icon(Icons.timer_outlined, size: 17),
                        label: Text(hasTimer ? 'Gia hạn' : 'Hẹn giờ 2g'),
                      ),
                    ),
                  if (widget.onTimer != null && widget.onTogglePolicy != null) const SizedBox(width: 8),
                  if (widget.onTogglePolicy != null)
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: d.desiredAllowed ? AppColors.bad : AppColors.good,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onTogglePolicy!(d.desiredAllowed ? 'blocked' : 'permanent');
                        },
                        icon: Icon(d.desiredAllowed ? Icons.block_rounded : Icons.check_circle_rounded, size: 17),
                        label: Text(d.desiredAllowed ? 'Chặn Wi-Fi' : 'Cho phép'),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (d.isManaged && widget.onRename != null) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onRename!();
                      },
                      icon: const Icon(Icons.edit_rounded, size: 16),
                      label: const Text('Đổi tên'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (widget.onDelete != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.bad,
                        side: BorderSide(color: AppColors.bad.withValues(alpha: 0.45)),
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onDelete!();
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Xóa thiết bị'),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.rim, width: 0.75),
              ),
              child: Column(
                children: [
                  if (d.notes.isNotEmpty) ...[
                    _infoRow('Ghi chú', d.notes),
                    const SizedBox(height: 7),
                  ],
                  if (d.originName.isNotEmpty && d.originName != d.displayName) ...[
                    _infoRow('Tên gốc', d.originName),
                    const SizedBox(height: 7),
                  ],
                  _infoRow('Hoạt động gần nhất', d.online ? 'Đang online' : formatFullDateTime(d.lastSeenAt)),
                  const SizedBox(height: 7),
                  _infoRow('Tổng thời gian 24/7', formatDuration(d.totalOnlineSeconds)),
                  const SizedBox(height: 7),
                  _infoRow(
                    'DB / Router',
                    '${d.desiredAllowed ? 'Cho phép' : 'Chặn'} / ${d.routerWhitelisted ? 'Có WL' : 'Không WL'}',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.rim, width: 0.75),
              ),
              child: Row(
                children: [
                  _segTab('Thao tác (${_operations.length})', _showOps, () => setState(() => _showOps = true)),
                  _segTab('Online/Offline (${_events.length})', !_showOps, () => setState(() => _showOps = false)),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (_loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.bad))
            else if (_showOps)
              if (_operations.isEmpty)
                const Text('Chưa có lịch sử thao tác nào.', style: TextStyle(color: AppColors.textSecondary))
              else
                for (final op in _operations)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.rim, width: 0.6),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              operationActionLabel(op.action),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.accent),
                            ),
                            const Spacer(),
                            Text(
                              formatFullDateTime(op.createdAt),
                              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(op.summary, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  )
            else if (_events.isEmpty)
              const Text('Chưa có sự kiện kết nối nào.', style: TextStyle(color: AppColors.textSecondary))
            else
              for (final ev in _events)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.rim, width: 0.6),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: _eventColor(ev.eventType)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          eventTypeLabel(ev.eventType),
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                      Text(
                        formatFullDateTime(ev.createdAt),
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _segTab(String label, bool active, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: active ? AppColors.accent.withValues(alpha: 0.24) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? AppColors.textPrimary : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      );

  Widget _infoRow(String label, String value) => Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
}
