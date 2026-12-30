# AGENTS.md

## Scope

Minimal container configuration repo for running **Google Antigravity CLI (`agy`)** in headless **Remote Control** mode with **headless Google Chrome (CDP)** and **`chrome-devtools-mcp`** on `arm64` (Raspberry Pi 5) and `amd64`.

Core files:
- `Dockerfile` — Debian Trixie multi-arch image (`agy`, Chrome, `chrome-devtools-mcp`, `tini`)
- `startup.sh` — starts loopback Chrome CDP, registers MCP, waits for login, sets device hostname, runs `agy remote-control serve`
- `quadlet/antigravity.container` — rootless Podman Quadlet unit
- `docker-compose.yml` — Docker Compose alternative
- `README.md` — setup, security design, and operations

## Runtime Constraints

- Base image: `debian:trixie-slim`, multi-arch Chrome APT entry using `arch=$(dpkg --print-architecture)` and build-time GPG fingerprint check (`EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796`).
- Runtime user: `devuser` (`1000:1000`), persistent home volume `antigravity-home:/home/devuser`, host workspace mounted to `/workspace`.
- Entrypoint: `tini` executing `/usr/local/bin/startup.sh` (`root:root`, `0755`) so mounting `/home/devuser` does not shadow it.
- Chrome settings: keep `ShmSize=2g` / `shm_size: 2gb`, `SeccompProfile=unconfined` / `seccomp=unconfined`, the `--disable-dev-shm-usage` wrapper at `/opt/google/chrome/chrome`, and stale `Singleton*` lock cleanup in `startup.sh`.
- Network & isolation: keep CDP bound strictly to `127.0.0.1:${CHROME_CDP_PORT:-9222}`, zero published ports, `DropCapability=all` / `cap_drop: [ALL]`, `NoNewPrivileges=true`, and `PidsLimit=1024`.
- Remote Control hostname: `agy` reads `userSettings.cliRemoteControlHostname` (not top-level `cliRemoteControlHostname`) in `/home/devuser/.gemini/config/config.json`.
- Authentication: when unauthenticated, `startup.sh` polls `agy login --status` every 5s instead of exiting/crash-looping.
- Quadlet startup: keep `TimeoutStartSec=900` so rootless `keep-id` UID mapping (`storage-chown-by-maps`) succeeds on first start on microSD storage.
- Quadlet portability: use `%h` for host paths, `%H` for the default device hostname (`antigravity-%H`), `:rw,z` on `/workspace` for SELinux compatibility (no-op on non-SELinux distros), and do not run `systemctl --user enable` on generated Quadlet units.

## Checks

### Local static validation

```bash
bash -n startup.sh
ruby -ryaml -e 'YAML.load_file("docker-compose.yml"); puts "YAML OK"'
```

### Runtime verification (Podman Quadlet)

```bash
podman build -t localhost/antigravity:latest .
systemctl --user daemon-reload
systemctl --user restart antigravity.service
podman exec antigravity curl -fsS http://127.0.0.1:9222/json/version
podman exec antigravity agy mcp list
podman exec antigravity agy login --status
podman exec antigravity agy remote-control status
podman exec antigravity agy server status
```

### Runtime verification (Docker Compose)

```bash
docker compose up -d --build
docker compose exec antigravity curl -fsS http://127.0.0.1:9222/json/version
docker compose exec antigravity agy mcp list
docker compose exec antigravity agy login --status
```
