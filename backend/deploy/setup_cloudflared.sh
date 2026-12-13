#!/usr/bin/env bash
# Install and start Cloudflare Tunnel (cloudflared) as a 24/7 macOS launchd user agent.
# Usage on Mac M1 Pro:
#   CF_TUNNEL_TOKEN="<token_from_cloudflare_zero_trust>" bash ~/services/mi-router-ax3000/backend/deploy/setup_cloudflared.sh
set -euo pipefail

TOKEN="${CF_TUNNEL_TOKEN:-${1:-}}"
if [ -z "${TOKEN}" ]; then
    echo "[!] Missing Cloudflare Tunnel token. Pass via CF_TUNNEL_TOKEN env var or first argument." >&2
    exit 1
fi

CLOUDFLARED_BIN="$(command -v cloudflared || echo /opt/homebrew/bin/cloudflared)"
if [ ! -x "${CLOUDFLARED_BIN}" ]; then
    echo "[!] cloudflared not found. Run: brew install cloudflared" >&2
    exit 1
fi

SECRET_DIR="${HOME}/services/mi-router-ax3000/backend/data"
TOKEN_FILE="${SECRET_DIR}/.cf_tunnel_token"
RUNNER_SCRIPT="${HOME}/services/mi-router-ax3000/backend/deploy/run_cloudflared.sh"
PLIST_DST="${HOME}/Library/LaunchAgents/com.khuongnv.cloudflared.plist"
LABEL="com.khuongnv.cloudflared"

mkdir -p "${SECRET_DIR}" "${HOME}/Library/LaunchAgents" "${HOME}/Library/Logs"
printf '%s' "${TOKEN}" > "${TOKEN_FILE}"
chmod 600 "${TOKEN_FILE}"

cat > "${RUNNER_SCRIPT}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
TOKEN="$(cat "${HOME}/services/mi-router-ax3000/backend/data/.cf_tunnel_token")"
exec /opt/homebrew/bin/cloudflared tunnel --no-autoupdate run --token "${TOKEN}"
EOF
chmod 700 "${RUNNER_SCRIPT}"

cat > "${PLIST_DST}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${RUNNER_SCRIPT}</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>5</integer>
    <key>StandardOutPath</key>
    <string>${HOME}/Library/Logs/mi-router-cloudflared.log</string>
    <key>StandardErrorPath</key>
    <string>${HOME}/Library/Logs/mi-router-cloudflared.err.log</string>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
if launchctl print "gui/${UID_NUM}" >/dev/null 2>&1; then
    if launchctl print "gui/${UID_NUM}/${LABEL}" >/dev/null 2>&1; then
        launchctl bootout "gui/${UID_NUM}/${LABEL}" 2>/dev/null || true
        for _ in 1 2 3 4 5; do
            launchctl print "gui/${UID_NUM}/${LABEL}" >/dev/null 2>&1 || break
            sleep 1
        done
    fi
    launchctl bootstrap "gui/${UID_NUM}" "${PLIST_DST}"
    launchctl enable "gui/${UID_NUM}/${LABEL}" 2>/dev/null || true
    launchctl kickstart -k "gui/${UID_NUM}/${LABEL}"
else
    launchctl unload "${PLIST_DST}" 2>/dev/null || true
    sleep 1
    launchctl load -w "${PLIST_DST}"
fi

sleep 3
echo "[OK] cloudflared 24/7 tunnel service started!"
tail -n 15 "${HOME}/Library/Logs/mi-router-cloudflared.err.log" || true
