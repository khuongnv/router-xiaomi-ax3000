"""Quick login probe: verifies credentials and dumps a few read-only endpoints.

Usage:
    python tools/probe.py                 # uses ROUTER_PASSWORD from .env / env
    python tools/probe.py <password>      # override password
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from router_client import DEFAULT_HOST, RouterClient, RouterError, load_env  # noqa: E402

load_env()
pwd = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("ROUTER_PASSWORD", "")
if not pwd:
    sys.exit("Thiếu mật khẩu: truyền tham số hoặc đặt ROUTER_PASSWORD trong web-app/.env")

client = RouterClient(os.environ.get("ROUTER_HOST", DEFAULT_HOST), pwd, os.environ.get("ROUTER_USER", "admin"))
try:
    client.login()
except RouterError as e:
    sys.exit(f"login: FAILED - {e}")
print("login: OK")

for ep in ["misystem/status", "misystem/devicelist", "xqnetwork/wifi_detail_all"]:
    _, txt = client.call_raw(ep)
    print(f"{ep} -> {txt[:600]}")
