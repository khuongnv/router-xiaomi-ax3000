#!/usr/bin/env bash
set -euo pipefail

SERVICE_ROOT="${HOME}/services/mi-router-ax3000"
BACKEND_DIR="${SERVICE_ROOT}/backend"
PLIST_SRC="${BACKEND_DIR}/deploy/com.khuongnv.mirouter.plist"
PLIST_DST="${HOME}/Library/LaunchAgents/com.khuongnv.mirouter.plist"
LABEL="com.khuongnv.mirouter"

echo "[1/5] Preparing directories..."
mkdir -p "${BACKEND_DIR}/data" "${HOME}/Library/LaunchAgents" "${HOME}/Library/Logs"

echo "[2/5] Setting up Python virtual environment..."
if [ -x /opt/homebrew/bin/python3 ]; then
    PYTHON_BIN="/opt/homebrew/bin/python3"
else
    PYTHON_BIN="$(command -v python3)"
fi
if [ ! -d "${BACKEND_DIR}/.venv" ]; then
    "${PYTHON_BIN}" -m venv "${BACKEND_DIR}/.venv"
fi
"${BACKEND_DIR}/.venv/bin/pip" install --upgrade pip >/dev/null
"${BACKEND_DIR}/.venv/bin/pip" install -r "${BACKEND_DIR}/requirements.txt"

echo "[3/5] Checking backend/.env..."
if [ ! -f "${BACKEND_DIR}/.env" ]; then
    cp "${BACKEND_DIR}/.env.example" "${BACKEND_DIR}/.env"
    echo "[!] Created ${BACKEND_DIR}/.env from template. Please set ROUTER_PASSWORD and ADMIN_PASSWORD!"
fi

echo "[4/5] Installing launchd service (${LABEL})..."
PLIST_CHANGED=1
if [ -f "${PLIST_DST}" ] && cmp -s "${PLIST_SRC}" "${PLIST_DST}"; then
    PLIST_CHANGED=0
fi
cp "${PLIST_SRC}" "${PLIST_DST}"
UID_NUM="$(id -u)"
if launchctl print "gui/${UID_NUM}" >/dev/null 2>&1; then
    if launchctl print "gui/${UID_NUM}/${LABEL}" >/dev/null 2>&1; then
        if [ "${PLIST_CHANGED}" -eq 1 ]; then
            launchctl bootout "gui/${UID_NUM}/${LABEL}" 2>/dev/null || true
            for _ in 1 2 3 4 5 6; do
                launchctl print "gui/${UID_NUM}/${LABEL}" >/dev/null 2>&1 || break
                sleep 1
            done
            launchctl bootstrap "gui/${UID_NUM}" "${PLIST_DST}"
        fi
    else
        launchctl bootstrap "gui/${UID_NUM}" "${PLIST_DST}"
    fi
    launchctl enable "gui/${UID_NUM}/${LABEL}" 2>/dev/null || true
    launchctl kickstart -k "gui/${UID_NUM}/${LABEL}"
else
    launchctl unload "${PLIST_DST}" 2>/dev/null || true
    sleep 1
    launchctl load -w "${PLIST_DST}"
fi

echo "[5/5] Verifying service health..."
for i in 1 2 3 4 5; do
    if curl -fsS http://127.0.0.1:8088/api/v1/health; then
        echo ""
        echo "[OK] Mi Router AX3000 Backend is running 24/7 via launchd!"
        exit 0
    fi
    sleep 1
done
echo "[!] Service did not answer on :8088 in 5s. Tail err log:"
tail -n 30 "${HOME}/Library/Logs/mi-router-backend.err.log" || true
exit 1
