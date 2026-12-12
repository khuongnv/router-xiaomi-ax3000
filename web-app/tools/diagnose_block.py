"""Chẩn đoán read-only các nguyên nhân khiến thiết bị đã chặn vẫn vào mạng trên Xiaomi AX3000.

Chỉ gọi các endpoint GET (read-only), TUYỆT ĐỐI không thay đổi cấu hình router.

Usage:
    python web-app/tools/diagnose_block.py
    python web-app/tools/diagnose_block.py --json block_diag.json
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from router_client import RouterClient, RouterError  # noqa: E402


def norm_mac(mac: object) -> str:
    return str(mac or "").strip().upper()


def is_randomized_mac(mac: str) -> bool:
    """Nhận diện MAC ngẫu nhiên (Private Wi-Fi Address) qua bit LAA (bit 1 của octet đầu)."""
    m = norm_mac(mac)
    if len(m) < 2:
        return False
    try:
        first_byte = int(m[:2], 16)
    except ValueError:
        return False
    return bool(first_byte & 0x02) and not bool(first_byte & 0x01)


def extract_macs(raw_list: object) -> set[str]:
    out: set[str] = set()
    if not isinstance(raw_list, list):
        return out
    for item in raw_list:
        if isinstance(item, str) and item.strip():
            out.add(norm_mac(item))
        elif isinstance(item, dict) and item.get("mac"):
            out.add(norm_mac(item["mac"]))
    return out


def safe_call(client: RouterClient, ep: str) -> dict:
    try:
        return client.call(ep)
    except Exception as e:  # noqa: BLE001
        return {"code": -1, "msg": str(e)}


def main() -> None:
    ap = argparse.ArgumentParser(description="Chẩn đoán chặn thiết bị trên Router Xiaomi AX3000 (read-only)")
    ap.add_argument("--json", help="Ghi toàn bộ dữ liệu chẩn đoán ra file JSON")
    args = ap.parse_args()

    try:
        client = RouterClient.from_env()
        client.login()
    except RouterError as e:
        sys.exit(f"[!] {e}")

    newstatus = safe_call(client, "misystem/newstatus")
    devlist = safe_call(client, "misystem/devicelist")
    wifi_mf = safe_call(client, "xqnetwork/wifi_macfilter_info")
    mac_mf = safe_call(client, "xqnetwork/macfilter_info")
    wifi_conn = safe_call(client, "xqnetwork/wifi_connect_devices")
    ipv6 = safe_call(client, "xqnetwork/get_ipv6")

    # Trích xuất tên API & tham số chặn thực tế trong trang web quản trị của router (read-only)
    ui_snippets: dict[str, list[str]] = {}
    for page in ("web/setting/safe", "web/home"):
        try:
            html = client._open(f"{client.host}/cgi-bin/luci/;stok={client.token}/{page}")
            matches = re.findall(r".{0,80}(?:set_mac_filter|set_wifi_macfilter|edit_device|macfilter).{0,120}", html)
            ui_snippets[page] = matches[:20]
        except Exception as e:  # noqa: BLE001
            ui_snippets[page] = [f"ERR: {e}"]

    hw = newstatus.get("hardware") or {}
    netmode = newstatus.get("netmode", 0)
    is_ap_mode = str(netmode) not in ("0", "", "None")

    ipv6_info = ipv6.get("info") if isinstance(ipv6.get("info"), dict) else ipv6
    ipv6_mode = str((ipv6_info or {}).get("mode", (ipv6_info or {}).get("ipv6_mode", "off"))).lower()
    ipv6_enabled = ipv6.get("code") == 0 and ipv6_mode not in ("off", "0", "none", "disabled", "")

    wf_enable = str(wifi_mf.get("enable", 0)) in ("1", "true", "True")
    wf_model = int(wifi_mf.get("model", 0) or 0)  # 0 = Blacklist, 1 = Whitelist
    # Trên Xiaomi AX3000 (RA80): 'macfilter' là danh sách MAC thực sự bị lọc;
    # còn 'list' chỉ là danh sách thiết bị Wi-Fi đang online, 'flist' là toàn bộ thiết bị đã biết.
    wf_macs = extract_macs(wifi_mf.get("macfilter"))

    # Trên một số firmware flist chứa cả danh sách thiết bị kèm authority; macfilter là danh sách MAC lọc Wi-Fi
    conn_map = {norm_mac(x.get("mac")): x for x in (wifi_conn.get("list") or []) if isinstance(x, dict)}

    print("=" * 68)
    print("  CHẨN ĐOÁN CHẶN THIẾT BỊ — XIAOMI AX3000 (READ-ONLY)")
    print("=" * 68)
    print(f"Model / Firmware   : {hw.get('platform', '?')} / {hw.get('version', '?')}")
    print(f"Chế độ mạng        : netmode={netmode} -> {'⚠️ AP/BRIDGE MODE (chặn WAN vô hiệu!)' if is_ap_mode else 'Router Mode (bình thường)'}")
    print(f"IPv6               : mode={ipv6_mode!r} -> {'⚠️ ĐANG BẬT (chặn WAN dễ bị lọt qua IPv6!)' if ipv6_enabled else 'Tắt / không hỗ trợ'}")
    print(
        f"Wi-Fi MAC Filter   : enable={wifi_mf.get('enable')} | model={wf_model} "
        f"({'Blacklist' if wf_model == 0 else 'Whitelist'}) | số MAC={len(wf_macs)}"
    )

    warnings: list[str] = []
    if is_ap_mode:
        warnings.append("Router đang chạy AP/Bridge mode: xqsystem/set_mac_filter (wan=0) KHÔNG có tác dụng, phải dùng Wi-Fi MAC Blacklist.")
    if ipv6_enabled:
        warnings.append("IPv6 đang bật: nhiều bản firmware Xiaomi chỉ chặn IPv4 khi wan=0, thiết bị vẫn vào mạng qua IPv6.")
    if not wf_enable:
        warnings.append("Wi-Fi MAC Filter đang TẮT: thiết bị bị chặn WAN vẫn bám sóng Wi-Fi và giữ kết nối LAN/conntrack.")
    elif wf_model == 1:
        warnings.append("Wi-Fi MAC Filter đang ở chế độ WHITELIST (model=1): không tự ghi đè sang Blacklist.")

    devices = [x for x in (devlist.get("list") or []) if isinstance(x, dict)]
    print("\n--- THIẾT BỊ ĐANG ĐÁNH DẤU CHẶN ---")
    found_blocked = 0
    for d in devices:
        mac = norm_mac(d.get("mac"))
        auth = d.get("authority") or {}
        wan_blocked = auth.get("wan") == 0
        wifi_blocked = wf_enable and wf_model == 0 and mac in wf_macs
        if not (wan_blocked or wifi_blocked):
            continue
        found_blocked += 1
        online = d.get("online") == 1
        rand_mac = is_randomized_mac(mac)
        sig = conn_map.get(mac)
        ips = [i.get("ip") for i in (d.get("ip") or []) if isinstance(i, dict) and i.get("ip")]
        flags = []
        if wan_blocked:
            flags.append("WAN=0")
        if wifi_blocked:
            flags.append("WIFI_BLACKLIST")
        if online:
            flags.append("⚠️ VẪN ONLINE")
        if sig:
            flags.append(f"WiFi {sig.get('signal')}%")
        if rand_mac:
            flags.append("⚠️ MAC NGẪU NHIÊN (LAA)")
        print(f"• {d.get('name') or d.get('oname') or '-'} | {mac} | IP={','.join(ips) or '-'} | {' · '.join(flags)}")

    if found_blocked == 0:
        print("(Không có thiết bị nào đang ở trạng thái chặn trong misystem/devicelist)")

    if warnings:
        print("\n--- CẢNH BÁO PHÁT HIỆN ---")
        for w in warnings:
            print(f"⚠️  {w}")

    if args.json:
        payload = {
            "summary": {
                "netmode": netmode,
                "is_ap_mode": is_ap_mode,
                "ipv6_mode": ipv6_mode,
                "ipv6_enabled": ipv6_enabled,
                "wifi_macfilter_enable": wf_enable,
                "wifi_macfilter_model": wf_model,
                "warnings": warnings,
            },
            "raw": {
                "newstatus": newstatus,
                "devicelist": devlist,
                "wifi_macfilter_info": wifi_mf,
                "macfilter_info": mac_mf,
                "wifi_connect_devices": wifi_conn,
                "get_ipv6": ipv6,
            },
            "ui_snippets": ui_snippets,
        }
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
        print(f"\nĐã lưu báo cáo chi tiết vào: {args.json}")


if __name__ == "__main__":
    main()
