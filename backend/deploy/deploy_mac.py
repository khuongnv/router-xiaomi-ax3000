#!/usr/bin/env python3
"""Deploy Backend + built Frontend SPA to Mac M1 Pro (24/7 launchd service over Tailscale).

Usage:
    python backend/deploy/deploy_mac.py --host 100.111.29.5 --user khuongnv

Environment variables (never commit real passwords to git):
    MAC_HOST       Default: 100.111.29.5
    MAC_USER       Default: khuongnv
    MAC_PASSWORD   SSH password (or use SSH key if omitted)
"""
from __future__ import annotations

import argparse
import io
import os
import secrets
import subprocess
import sys
import tarfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BACKEND_DIR = ROOT / "backend"
FRONTEND_DIR = ROOT / "frontend"
LEGACY_WEB_ENV = ROOT / "web-app" / ".env"
REMOTE_ROOT = "~/services/mi-router-ax3000"

EXCLUDE_PARTS = {".venv", "__pycache__", ".pytest_cache", "data", ".env", "node_modules"}


def parse_env_file(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.is_file():
        return out
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def build_initial_env_content(admin_password: str) -> str | None:
    src = parse_env_file(BACKEND_DIR / ".env") or parse_env_file(LEGACY_WEB_ENV)
    if not src.get("ROUTER_PASSWORD"):
        return None
    jwt_secret = src.get("JWT_SECRET_KEY") or secrets.token_urlsafe(48)
    lines = [
        f"ROUTER_HOST={src.get('ROUTER_HOST', 'http://192.168.31.1')}",
        f"ROUTER_USER={src.get('ROUTER_USER', 'admin')}",
        f"ROUTER_PASSWORD={src['ROUTER_PASSWORD']}",
        "APP_HOST=0.0.0.0",
        "APP_PORT=8088",
        "DB_PATH=data/router.db",
        "FRONTEND_DIST=../frontend/dist",
        f"JWT_SECRET_KEY={jwt_secret}",
        "JWT_ACCESS_EXPIRE_MINUTES=30",
        "JWT_REFRESH_EXPIRE_DAYS=30",
        f"ADMIN_USERNAME={src.get('ADMIN_USERNAME', 'admin')}",
        f"ADMIN_PASSWORD={src.get('ADMIN_PASSWORD', admin_password)}",
        "POLL_INTERVAL_SECONDS=15",
        "EVENT_RETENTION_DAYS=60",
        "PAIRING_DURATION_SECONDS=300",
        "ENABLE_POLLER=true",
    ]
    return "\n".join(lines) + "\n"


def build_frontend() -> None:
    print("[1/4] Building Frontend (React + Vite)...")
    npm = "npm.cmd" if sys.platform == "win32" else "npm"
    subprocess.run([npm, "run", "build"], cwd=str(FRONTEND_DIR), check=True)
    if not (FRONTEND_DIR / "dist" / "index.html").is_file():
        raise RuntimeError("frontend/dist/index.html not found after build.")


def create_bundle() -> bytes:
    print("[2/4] Packaging backend/ + frontend/dist/...")
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for base, arc_prefix in ((BACKEND_DIR, "backend"), (FRONTEND_DIR / "dist", "frontend/dist")):
            for path in base.rglob("*"):
                rel = path.relative_to(base)
                if any(part in EXCLUDE_PARTS for part in rel.parts):
                    continue
                if path.name.endswith(".pyc"):
                    continue
                tar.add(path, arcname=f"{arc_prefix}/{rel.as_posix()}")
    return buf.getvalue()


def deploy_ssh(
    host: str,
    port: int,
    user: str,
    password: str | None,
    bundle: bytes,
    initial_env: str | None = None,
) -> None:
    try:
        import paramiko
    except ImportError as e:
        raise RuntimeError("Cần cài paramiko trên máy deploy: pip install paramiko") from e

    print(f"[3/4] Uploading bundle to {user}@{host}:{REMOTE_ROOT}...")
    ssh = paramiko.SSHClient()
    ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    ssh.connect(hostname=host, port=port, username=user, password=password or None, timeout=20)
    try:
        sftp = ssh.open_sftp()
        remote_tar = "/tmp/mi-router-ax3000-bundle.tar.gz"
        with sftp.open(remote_tar, "wb") as f:
            f.write(bundle)
        remote_env_tmp = None
        if initial_env:
            remote_env_tmp = "/tmp/mi-router-ax3000-initial.env"
            with sftp.open(remote_env_tmp, "wb") as f:
                f.write(initial_env.encode("utf-8"))
        sftp.close()

        env_seed_cmd = (
            f"if [ ! -f {REMOTE_ROOT}/backend/.env ] && [ -f {remote_env_tmp} ]; then "
            f"mv {remote_env_tmp} {REMOTE_ROOT}/backend/.env && chmod 600 {REMOTE_ROOT}/backend/.env; "
            f"else rm -f {remote_env_tmp}; fi && "
            if remote_env_tmp
            else ""
        )
        cmds = (
            f"mkdir -p {REMOTE_ROOT}/backend && "
            f"tar -xzf {remote_tar} -C {REMOTE_ROOT} && "
            f"rm -f {remote_tar} && "
            f"{env_seed_cmd}"
            f"sed -i '' 's/\\r$//' {REMOTE_ROOT}/backend/deploy/setup_mac.sh && "
            f"chmod +x {REMOTE_ROOT}/backend/deploy/setup_mac.sh && "
            f"bash {REMOTE_ROOT}/backend/deploy/setup_mac.sh"
        )
        _, stdout, stderr = ssh.exec_command(cmds, timeout=240)
        out = stdout.read().decode("utf-8", errors="replace")
        err = stderr.read().decode("utf-8", errors="replace")
        exit_code = stdout.channel.recv_exit_status()
        if out.strip():
            print(out)
        if err.strip():
            print(err, file=sys.stderr)
        if exit_code != 0:
            raise RuntimeError(f"Remote setup failed with exit code {exit_code}")
    finally:
        ssh.close()


def verify_health(host: str, port: int = 8088) -> None:
    url = f"http://{host}:{port}/api/v1/health"
    print(f"[4/4] Verifying remote health at {url}...")
    with urllib.request.urlopen(url, timeout=10) as resp:
        body = resp.read().decode("utf-8", errors="replace")
        print(f"Health OK ({resp.status}): {body}")


def main() -> None:
    ap = argparse.ArgumentParser(description="Deploy Mi Router AX3000 stack to Mac M1 Pro")
    ap.add_argument("--host", default=os.environ.get("MAC_HOST", "100.111.29.5"))
    ap.add_argument("--ssh-port", type=int, default=22)
    ap.add_argument("--user", default=os.environ.get("MAC_USER", "khuongnv"))
    ap.add_argument("--password", default=os.environ.get("MAC_PASSWORD", ""))
    ap.add_argument("--skip-build", action="store_true")
    ap.add_argument("--sync-router-env", action="store_true")
    ap.add_argument("--admin-password", default=os.environ.get("ADMIN_PASSWORD", "MiRouter@2026"))
    args = ap.parse_args()

    if not args.skip_build:
        build_frontend()
    bundle = create_bundle()
    initial_env = build_initial_env_content(args.admin_password) if args.sync_router_env else None
    deploy_ssh(args.host, args.ssh_port, args.user, args.password or None, bundle, initial_env=initial_env)
    verify_health(args.host)


if __name__ == "__main__":
    main()
