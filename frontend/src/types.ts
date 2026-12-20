export interface UserInfo {
  id: number;
  username: string;
  role: string;
}

export interface AuthTokens {
  access_token: string;
  refresh_token: string;
  token_type: string;
  expires_in: number;
  user: UserInfo;
}

export interface PairingStatus {
  active: boolean;
  remaining_seconds: number;
  expires_at: string | null;
  candidates?: Array<{
    mac: string;
    name: string;
    origin_name: string;
    display_name: string;
    ips: string[];
    is_randomized_mac: boolean;
  }>;
}

export interface RouterDiagnostics {
  is_ap_mode: boolean;
  wifi_filter_enabled: boolean;
  wifi_filter_mode: number;
  is_whitelist_mode: boolean;
  active_rule_count: number;
  last_synced_at: string | null;
  last_sync_error: string | null;
  router_reachable?: boolean;
  consecutive_sync_errors?: number;
  last_auto_reconcile_at?: string | null;
  auto_reconcile_enabled?: boolean;
  pairing: PairingStatus;
  warnings: string[];
}

export type ManagementStatus = 'managed' | 'pending' | 'deleted';

export interface SyncDiscrepancy {
  id: string;
  type: 'missing_on_router' | 'unexpected_on_router' | 'unmanaged_whitelisted' | 'filter_mode_mismatch';
  mac: string;
  display_name: string;
  db_state: string;
  router_state: string;
  message: string;
}

export interface DeviceItem {
  mac: string;
  name: string;
  origin_name: string;
  display_name: string;
  notes: string;
  ips: string[];
  online: boolean;
  is_lan: boolean;
  wan_blocked: boolean;
  wifi_blocked: boolean;
  is_blocked: boolean;
  whitelisted: boolean;
  desired_allowed: boolean;
  router_whitelisted: boolean;
  has_discrepancy: boolean;
  discrepancy_type: string | null;
  discrepancy_message: string | null;
  sync_status?: 'synced' | 'pending_push' | 'push_failed' | string;
  sync_error?: string;
  drift_streak?: number;
  is_cleanable: boolean;
  is_randomized_mac: boolean;
  wifi_band: string | null;
  signal: number | null;
  session_seconds: number;
  first_seen_at: string | null;
  last_seen_at: string | null;
  last_offline_at: string | null;
  total_online_seconds: number;
  management_status: ManagementStatus;
  managed_at: string | null;
  access_expires_at: string | null;
  access_remaining_seconds: number | null;
}

export interface DevicesSnapshot {
  source: 'sqlite' | string;
  devices: DeviceItem[];
  diagnostics: RouterDiagnostics;
  discrepancies: SyncDiscrepancy[];
  discrepancy_count: number;
  hidden_count: number;
  deleted_count: number;
  managed_count: number;
  pending_count: number;
  timed_count: number;
  synced_at: string;
}

export interface RescanResponse {
  ok: boolean;
  new_pending_count: number;
  new_pending_macs: string[];
  discrepancy_count: number;
  snapshot: DevicesSnapshot;
}

export interface ReconcileResponse {
  ok: boolean;
  resolved_count: number;
  errors?: string[];
  message: string;
  snapshot: DevicesSnapshot;
}

export interface DeviceEvent {
  id: number;
  mac: string;
  event_type: string;
  detail: Record<string, unknown>;
  actor: string;
  created_at: string;
}

export interface OperationLog {
  id: number;
  action: string;
  target_mac: string;
  target_name: string;
  actor: string;
  summary: string;
  detail: Record<string, unknown>;
  status: 'ok' | 'error' | string;
  created_at: string;
}

export interface PollerStatus {
  running: boolean;
  interval_seconds: number;
  poll_count: number;
  last_poll_at: string | null;
  last_error: string | null;
  started_at: string;
}

export interface DashboardData {
  hardware: Record<string, string>;
  cpu: { core?: number; load?: number };
  mem: { usage?: number; total?: string };
  wan: {
    downspeed: number;
    upspeed: number;
    maxdownloadspeed: number;
    maxuploadspeed: number;
    download: number;
    upload: number;
    uptime: number;
  };
  online_count: number;
  all_count: number;
  top_devices: Array<Record<string, unknown>>;
  poller: PollerStatus;
}

export interface WifiBand {
  ifname?: string;
  ssid?: string;
  password?: string;
  status?: string | number;
  encryption?: string;
  channel?: string | number;
  channelInfo?: { channel?: string | number; bandwidth?: string };
  bandwidth?: string | number;
  txpwr?: string;
  hidden?: string | number;
}
