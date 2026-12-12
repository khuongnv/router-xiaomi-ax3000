"""Endpoint scanner: calls READ-ONLY endpoints and discovers API names used by the router web UI.

Usage:
    python tools/scan.py               # print to console
    python tools/scan.py --json out.json

Only GET read-only endpoints are called. Write APIs found in the web UI are
listed but NEVER invoked.
"""
import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from router_client import RouterClient, RouterError  # noqa: E402

READ_ONLY_EPS = """
misystem/status misystem/devicelist misystem/router_name misystem/qos_info misystem/messages
misystem/sys_time misystem/smartvpn_info misystem/bandwidth_test misystem/newstatus misystem/topo_graph
xqsystem/fac_info xqsystem/check_rom_update xqsystem/vpn xqsystem/sys_log xqsystem/country_code xqsystem/wan_mac
xqnetwork/wifi_detail_all xqnetwork/wan_info xqnetwork/lan_info xqnetwork/lan_dhcp xqnetwork/wifi_macfilter_info
xqnetwork/macfilter_info xqnetwork/pppoe_status xqnetwork/wan_speed xqnetwork/get_wan_type xqnetwork/wifi_list
xqnetwork/wifi_connect_devices xqnetwork/wan_statistics xqnetwork/portforward xqnetwork/dmz xqnetwork/ddns
xqnetwork/upnp xqnetwork/get_band_steering xqnetwork/wifi_mode xqnetwork/mesh_nodes xqnetwork/guest_wifi
xqnetwork/get_ipv6 xqnetwork/wifi_timer xqnetwork/wifi_schedule
xqdatacenter/request xqsmarthome/request_smartcontroller misns/wifi_share_info xqnetdetect/netspeed
""".split()

UI_PAGES = ["web/home", "web/setting/wifi", "web/setting/safe", "web/setting/qos",
            "web/setting/upgrade", "web/setting/advanced"]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", help="write results to a JSON file")
    args = ap.parse_args()

    try:
        client = RouterClient.from_env()
        client.login()
    except RouterError as e:
        sys.exit(f"[!] {e}")

    results = {}
    for ep in READ_ONLY_EPS:
        try:
            status, txt = client.call_raw(ep)
            try:
                code = json.loads(txt).get("code")
            except ValueError:
                code = "nonjson"
            results[ep] = {"http": status, "code": code, "sample": txt[:160]}
        except Exception as e:  # noqa: BLE001
            results[ep] = {"http": "ERR", "code": None, "sample": str(e)[:60]}
        r = results[ep]
        print(f"[{r['code']}] {ep}: {r['sample']}")

    apis: set[str] = set()
    for page in UI_PAGES:
        try:
            html = client._open(f"{client.host}/cgi-bin/luci/;stok={client.token}/{page}")
            apis |= set(re.findall(r"api/([a-z_]+/[a-zA-Z0-9_]+)", html))
        except Exception as e:  # noqa: BLE001
            print("page err", page, e)
    print("\nUI_APIS:", " ".join(sorted(apis)))

    if args.json:
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump({"endpoints": results, "ui_apis": sorted(apis)}, f, ensure_ascii=False, indent=2)
        print(f"\nĐã ghi {args.json}")


if __name__ == "__main__":
    main()
