class AuthSession {
  const AuthSession({
    required this.serverUrl,
    required this.username,
    required this.accessToken,
    required this.refreshToken,
  });

  final String serverUrl;
  final String username;
  final String accessToken;
  final String refreshToken;
}

class PairingCandidate {
  const PairingCandidate({
    required this.mac,
    required this.name,
    required this.originName,
    required this.displayName,
    required this.ips,
    required this.isRandomizedMac,
  });

  final String mac;
  final String name;
  final String originName;
  final String displayName;
  final List<String> ips;
  final bool isRandomizedMac;

  factory PairingCandidate.fromJson(Map<String, dynamic> j) => PairingCandidate(
        mac: '${j['mac'] ?? ''}',
        name: '${j['name'] ?? ''}',
        originName: '${j['origin_name'] ?? ''}',
        displayName: '${j['display_name'] ?? j['mac'] ?? ''}',
        ips: [for (final x in (j['ips'] as List? ?? const [])) '$x'],
        isRandomizedMac: j['is_randomized_mac'] == true,
      );
}

class PairingStatus {
  const PairingStatus({
    required this.active,
    required this.remainingSeconds,
    this.expiresAt,
    this.candidates = const [],
  });

  final bool active;
  final int remainingSeconds;
  final String? expiresAt;
  final List<PairingCandidate> candidates;

  factory PairingStatus.fromJson(Map<String, dynamic> j) => PairingStatus(
        active: j['active'] == true,
        remainingSeconds: int.tryParse('${j['remaining_seconds'] ?? 0}') ?? 0,
        expiresAt: j['expires_at']?.toString(),
        candidates: [
          for (final c in (j['candidates'] as List? ?? const []))
            if (c is Map) PairingCandidate.fromJson(Map<String, dynamic>.from(c)),
        ],
      );
}

class SyncDiscrepancy {
  const SyncDiscrepancy({
    required this.id,
    required this.type,
    required this.mac,
    required this.displayName,
    required this.dbState,
    required this.routerState,
    required this.message,
  });

  final String id;
  final String type;
  final String mac;
  final String displayName;
  final String dbState;
  final String routerState;
  final String message;

  factory SyncDiscrepancy.fromJson(Map<String, dynamic> j) => SyncDiscrepancy(
        id: '${j['id'] ?? ''}',
        type: '${j['type'] ?? ''}',
        mac: '${j['mac'] ?? ''}',
        displayName: '${j['display_name'] ?? ''}',
        dbState: '${j['db_state'] ?? ''}',
        routerState: '${j['router_state'] ?? ''}',
        message: '${j['message'] ?? ''}',
      );
}

class RouterDiagnostics {
  const RouterDiagnostics({
    required this.wifiFilterEnabled,
    required this.wifiFilterMode,
    required this.isWhitelistMode,
    required this.activeRuleCount,
    required this.pairing,
    this.lastSyncedAt,
    this.lastSyncError,
    this.routerReachable = true,
    this.consecutiveSyncErrors = 0,
    this.autoReconcileEnabled = true,
  });

  final bool wifiFilterEnabled;
  final int wifiFilterMode;
  final bool isWhitelistMode;
  final int activeRuleCount;
  final PairingStatus pairing;
  final String? lastSyncedAt;
  final String? lastSyncError;
  final bool routerReachable;
  final int consecutiveSyncErrors;
  final bool autoReconcileEnabled;

  factory RouterDiagnostics.fromJson(Map<String, dynamic> j) => RouterDiagnostics(
        wifiFilterEnabled: j['wifi_filter_enabled'] == true,
        wifiFilterMode: int.tryParse('${j['wifi_filter_mode'] ?? 1}') ?? 1,
        isWhitelistMode: j['is_whitelist_mode'] == true,
        activeRuleCount: int.tryParse('${j['active_rule_count'] ?? 0}') ?? 0,
        lastSyncedAt: j['last_synced_at']?.toString(),
        lastSyncError: j['last_sync_error']?.toString(),
        routerReachable: j['router_reachable'] != false,
        consecutiveSyncErrors: int.tryParse('${j['consecutive_sync_errors'] ?? 0}') ?? 0,
        autoReconcileEnabled: j['auto_reconcile_enabled'] != false,
        pairing: j['pairing'] is Map
            ? PairingStatus.fromJson(Map<String, dynamic>.from(j['pairing'] as Map))
            : const PairingStatus(active: false, remainingSeconds: 0),
      );
}

class DeviceItem {
  const DeviceItem({
    required this.mac,
    required this.name,
    required this.originName,
    required this.displayName,
    required this.notes,
    required this.ips,
    required this.online,
    required this.isLan,
    required this.isBlocked,
    required this.whitelisted,
    required this.desiredAllowed,
    required this.routerWhitelisted,
    required this.hasDiscrepancy,
    required this.isCleanable,
    required this.isRandomizedMac,
    required this.managementStatus,
    this.discrepancyMessage,
    this.syncStatus = 'synced',
    this.syncError = '',
    this.wifiBand,
    this.signal,
    this.sessionSeconds = 0,
    this.firstSeenAt,
    this.lastSeenAt,
    this.totalOnlineSeconds = 0,
    this.accessExpiresAt,
    this.accessRemainingSeconds,
  });

  final String mac;
  final String name;
  final String originName;
  final String displayName;
  final String notes;
  final List<String> ips;
  final bool online;
  final bool isLan;
  final bool isBlocked;
  final bool whitelisted;
  final bool desiredAllowed;
  final bool routerWhitelisted;
  final bool hasDiscrepancy;
  final String? discrepancyMessage;
  final String syncStatus;
  final String syncError;
  final bool isCleanable;
  final bool isRandomizedMac;
  final String managementStatus; // 'managed' | 'pending' | 'deleted'
  final String? wifiBand;
  final int? signal;
  final int sessionSeconds;
  final String? firstSeenAt;
  final String? lastSeenAt;
  final int totalOnlineSeconds;
  final String? accessExpiresAt;
  final int? accessRemainingSeconds;

  bool get isManaged => managementStatus == 'managed';
  bool get isPending => managementStatus == 'pending';
  bool isAllowedInMode(bool whitelistMode) => whitelistMode ? (isManaged ? desiredAllowed : routerWhitelisted) : !isBlocked;

  factory DeviceItem.fromJson(Map<String, dynamic> j) => DeviceItem(
        mac: '${j['mac'] ?? ''}',
        name: '${j['name'] ?? ''}',
        originName: '${j['origin_name'] ?? ''}',
        displayName: '${j['display_name'] ?? j['mac'] ?? ''}',
        notes: '${j['notes'] ?? ''}',
        ips: [for (final x in (j['ips'] as List? ?? const [])) '$x'],
        online: j['online'] == true,
        isLan: j['is_lan'] == true,
        isBlocked: j['is_blocked'] == true,
        whitelisted: j['whitelisted'] == true,
        desiredAllowed: j['desired_allowed'] == true || (j['desired_allowed'] == null && j['whitelisted'] == true),
        routerWhitelisted: j['router_whitelisted'] == true || (j['router_whitelisted'] == null && j['whitelisted'] == true),
        hasDiscrepancy: j['has_discrepancy'] == true,
        discrepancyMessage: j['discrepancy_message']?.toString(),
        syncStatus: '${j['sync_status'] ?? 'synced'}',
        syncError: '${j['sync_error'] ?? ''}',
        isCleanable: j['is_cleanable'] == true,
        isRandomizedMac: j['is_randomized_mac'] == true,
        managementStatus: '${j['management_status'] ?? 'managed'}',
        wifiBand: j['wifi_band']?.toString(),
        signal: j['signal'] == null ? null : int.tryParse('${j['signal']}'),
        sessionSeconds: int.tryParse('${j['session_seconds'] ?? 0}') ?? 0,
        firstSeenAt: j['first_seen_at']?.toString(),
        lastSeenAt: j['last_seen_at']?.toString(),
        totalOnlineSeconds: int.tryParse('${j['total_online_seconds'] ?? 0}') ?? 0,
        accessExpiresAt: j['access_expires_at']?.toString(),
        accessRemainingSeconds: j['access_remaining_seconds'] == null
            ? null
            : int.tryParse('${j['access_remaining_seconds']}'),
      );
}

class DevicesSnapshot {
  const DevicesSnapshot({
    required this.devices,
    required this.diagnostics,
    this.discrepancies = const [],
    this.hiddenCount = 0,
    this.deletedCount = 0,
    this.managedCount = 0,
    this.pendingCount = 0,
    this.timedCount = 0,
    this.syncedAt,
  });

  final List<DeviceItem> devices;
  final RouterDiagnostics diagnostics;
  final List<SyncDiscrepancy> discrepancies;
  final int hiddenCount;
  final int deletedCount;
  final int managedCount;
  final int pendingCount;
  final int timedCount;
  final String? syncedAt;

  factory DevicesSnapshot.fromJson(Map<String, dynamic> j) => DevicesSnapshot(
        devices: [
          for (final d in (j['devices'] as List? ?? const []))
            if (d is Map) DeviceItem.fromJson(Map<String, dynamic>.from(d)),
        ],
        diagnostics: RouterDiagnostics.fromJson(
          j['diagnostics'] is Map ? Map<String, dynamic>.from(j['diagnostics'] as Map) : const {},
        ),
        discrepancies: [
          for (final x in (j['discrepancies'] as List? ?? const []))
            if (x is Map) SyncDiscrepancy.fromJson(Map<String, dynamic>.from(x)),
        ],
        hiddenCount: int.tryParse('${j['hidden_count'] ?? 0}') ?? 0,
        deletedCount: int.tryParse('${j['deleted_count'] ?? 0}') ?? 0,
        managedCount: int.tryParse('${j['managed_count'] ?? 0}') ?? 0,
        pendingCount: int.tryParse('${j['pending_count'] ?? 0}') ?? 0,
        timedCount: int.tryParse('${j['timed_count'] ?? 0}') ?? 0,
        syncedAt: j['synced_at']?.toString(),
      );
}

class SyncResult {
  const SyncResult({
    required this.ok,
    required this.newPendingCount,
    required this.discrepancyCount,
    required this.snapshot,
  });

  final bool ok;
  final int newPendingCount;
  final int discrepancyCount;
  final DevicesSnapshot snapshot;

  factory SyncResult.fromJson(Map<String, dynamic> j) => SyncResult(
        ok: j['ok'] != false,
        newPendingCount: int.tryParse('${j['new_pending_count'] ?? 0}') ?? 0,
        discrepancyCount: int.tryParse('${j['discrepancy_count'] ?? 0}') ?? 0,
        snapshot: DevicesSnapshot.fromJson(
          j['snapshot'] is Map ? Map<String, dynamic>.from(j['snapshot'] as Map) : const {},
        ),
      );
}

class DeviceEvent {
  const DeviceEvent({
    required this.id,
    required this.mac,
    required this.eventType,
    required this.actor,
    required this.createdAt,
  });

  final int id;
  final String mac;
  final String eventType;
  final String actor;
  final String createdAt;

  factory DeviceEvent.fromJson(Map<String, dynamic> j) => DeviceEvent(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        mac: '${j['mac'] ?? ''}',
        eventType: '${j['event_type'] ?? ''}',
        actor: '${j['actor'] ?? ''}',
        createdAt: '${j['created_at'] ?? ''}',
      );
}

class OperationLog {
  const OperationLog({
    required this.id,
    required this.action,
    required this.targetMac,
    required this.targetName,
    required this.actor,
    required this.summary,
    required this.status,
    required this.createdAt,
  });

  final int id;
  final String action;
  final String targetMac;
  final String targetName;
  final String actor;
  final String summary;
  final String status;
  final String createdAt;

  factory OperationLog.fromJson(Map<String, dynamic> j) => OperationLog(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        action: '${j['action'] ?? ''}',
        targetMac: '${j['target_mac'] ?? ''}',
        targetName: '${j['target_name'] ?? ''}',
        actor: '${j['actor'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        status: '${j['status'] ?? 'ok'}',
        createdAt: '${j['created_at'] ?? ''}',
      );
}

class DeviceHistoryData {
  const DeviceHistoryData({required this.events, required this.operations});
  final List<DeviceEvent> events;
  final List<OperationLog> operations;
}

class WifiBand {
  const WifiBand({
    required this.ifname,
    required this.ssid,
    required this.password,
    required this.isOn,
    required this.encryption,
    required this.channel,
    required this.bandwidth,
    required this.txpwr,
    required this.hidden,
  });

  final String ifname;
  final String ssid;
  final String password;
  final bool isOn;
  final String encryption;
  final String channel;
  final String bandwidth;
  final String txpwr;
  final bool hidden;

  int get wifiIndex => ifname == 'wl0' ? 2 : 1;
  String get bandLabel => ifname == 'wl0' ? 'Wi-Fi 5 GHz' : 'Wi-Fi 2.4 GHz';

  factory WifiBand.fromJson(Map<String, dynamic> j) => WifiBand(
        ifname: '${j['ifname'] ?? ''}',
        ssid: '${j['ssid'] ?? ''}',
        password: '${j['password'] ?? ''}',
        isOn: '${j['status'] ?? '0'}' == '1',
        encryption: '${j['encryption'] ?? 'psk2'}',
        channel: '${j['channel'] ?? '0'}',
        bandwidth: '${j['bandwidth'] ?? '0'}',
        txpwr: '${j['txpwr'] ?? 'max'}',
        hidden: '${j['hidden'] ?? '0'}' == '1',
      );
}

class WifiInfo {
  const WifiInfo({required this.bsd, required this.bands});
  final bool bsd;
  final List<WifiBand> bands;

  factory WifiInfo.fromJson(Map<String, dynamic> j) => WifiInfo(
        bsd: j['bsd'] == true || j['bsd'] == 1,
        bands: [
          for (final b in (j['bands'] as List? ?? const []))
            if (b is Map) WifiBand.fromJson(Map<String, dynamic>.from(b)),
        ],
      );
}
