#!/usr/bin/env bash
set -euo pipefail

cdp_port="${CHROME_CDP_PORT:-9222}"
chrome_dir="${HOME}/.config/chrome-cdp"
mkdir -p "${chrome_dir}"

# Remove leftover Chrome profile locks when the container restarts with a new hostname.
rm -f "${chrome_dir}/SingletonLock" "${chrome_dir}/SingletonCookie" "${chrome_dir}/SingletonSocket"

# Launch headless Chrome with CDP bound strictly to container loopback.
google-chrome-stable \
  --headless=new \
  --remote-debugging-address=127.0.0.1 \
  --remote-debugging-port="${cdp_port}" \
  --user-data-dir="${chrome_dir}" \
  --no-first-run \
  --no-default-browser-check \
  --disable-gpu \
  &
chrome_pid=$!

cleanup() {
  kill "${agy_pid:-}" "${chrome_pid:-}" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# Wait until the CDP endpoint responds.
for _ in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:${cdp_port}/json/version" >/dev/null 2>&1; then
    break
  fi
  sleep 0.5
done

if ! curl -fsS "http://127.0.0.1:${cdp_port}/json/version" >/dev/null 2>&1; then
  echo "ERROR: Headless Chrome CDP did not start on 127.0.0.1:${cdp_port}." >&2
  exit 1
fi
echo "Headless Chrome CDP ready on http://127.0.0.1:${cdp_port} ($(uname -m))"

# Register Chrome DevTools MCP against the local CDP endpoint.
agy mcp add chrome-devtools -- chrome-devtools-mcp --browserUrl "http://127.0.0.1:${cdp_port}"

# Hold cleanly until the user completes the initial sign-in.
if ! agy login --status >/dev/null 2>&1; then
  echo "Waiting for Antigravity sign-in. Run: podman exec -it antigravity agy login --no-browser (or: docker compose exec -it antigravity agy login --no-browser)"
  while ! agy login --status >/dev/null 2>&1; do
    if ! kill -0 "${chrome_pid}" 2>/dev/null; then
      echo "ERROR: Headless Chrome exited while waiting for sign-in." >&2
      exit 1
    fi
    sleep 5 &
    wait $! || true
  done
  echo "Antigravity sign-in detected; starting Remote Control daemon."
fi

# Persist the requested Remote Control hostname under userSettings.
if [[ -n "${ANTIGRAVITY_DEVICE_NAME:-}" ]]; then
  CONFIG_PATH="${HOME}/.gemini/config/config.json" node -e '
    const fs = require("fs");
    const path = require("path");
    const cfgPath = process.env.CONFIG_PATH;
    fs.mkdirSync(path.dirname(cfgPath), { recursive: true });
    let cfg = {};
    if (fs.existsSync(cfgPath)) {
      const raw = fs.readFileSync(cfgPath, "utf8").trim();
      if (raw) cfg = JSON.parse(raw);
    }
    delete cfg.cliRemoteControlHostname;
    if (!cfg.userSettings || typeof cfg.userSettings !== "object") {
      cfg.userSettings = {};
    }
    cfg.userSettings.cliRemoteControlHostname = process.env.ANTIGRAVITY_DEVICE_NAME;
    fs.writeFileSync(cfgPath, JSON.stringify(cfg, null, 2) + "\n");
  '
fi

# Run the Remote Control daemon in the foreground and monitor both processes.
cd /workspace
agy remote-control serve &
agy_pid=$!

while kill -0 "${agy_pid}" 2>/dev/null && kill -0 "${chrome_pid}" 2>/dev/null; do
  sleep 5 &
  wait $! || true
done
