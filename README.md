# Antigravity CLI Remote Control Container

Self-contained headless container for running **Google Antigravity CLI (`agy`)** in **Remote Control** mode alongside **headless Google Chrome (CDP)** and **`chrome-devtools-mcp`**.

Built on **Debian 13 (Trixie)** with native **`x86_64` (`amd64`)** and **`arm64`** (Raspberry Pi 5) support using the exact same image definition, startup script, and Quadlet unit — the architecture, Chrome package, `agy` binary, and default device hostname are all resolved dynamically. The container exposes **zero inbound ports**: Remote Control connects outbound over encrypted WebRTC to **Antigravity Mobile** and [https://antigravity.google.com](https://antigravity.google.com).

## Architecture

| Component | Role |
| --- | --- |
| `tini` | PID 1 signal forwarder and zombie reaper |
| `agy` (`agy remote-control serve`) | Headless Remote Control daemon (installed via official SHA-512-verified script) |
| `google-chrome-stable` (`--headless=new`) | Local browser exposing CDP strictly on container loopback (`127.0.0.1:9222`) |
| `chrome-devtools-mcp` | MCP bridge registered automatically in `agy` pointing at the local CDP endpoint |
| `antigravity-home` volume | Persists `/home/devuser` (auth tokens, device name, MCP config, Chrome profile) |
| `/workspace` bind mount | Host directory exposed to the agent |

## Quick Start: Rootless Podman Quadlet (Linux x86_64 & arm64)

### Prerequisites

- 64-bit Linux host (`x86_64` / `amd64` or `arm64`, 4 GB RAM+ recommended)
- Rootless Podman 4.4+ / 5:
  - Debian 13 (Trixie) / Ubuntu 24.04+ / Raspberry Pi OS Trixie: `sudo apt-get update && sudo apt-get install -y podman`
  - Fedora / RHEL / Rocky / Alma: `sudo dnf install -y podman`
  - Arch Linux: `sudo pacman -S podman`

### Deploy

1. Build the native image (automatically detects `amd64` on `x86_64` or `arm64` on ARM64 for Debian, Chrome, and `agy`):

```bash
podman build -t localhost/antigravity:latest .
```

2. Create the workspace directory and install the Quadlet unit:

```bash
mkdir -p ~/workspace ~/.config/containers/systemd
cp quadlet/antigravity.container ~/.config/containers/systemd/antigravity.container
```

   Edit `~/.config/containers/systemd/antigravity.container` to customize:
   - `ANTIGRAVITY_DEVICE_NAME` — hostname displayed in Antigravity Mobile and on the web (defaults dynamically to `antigravity-%H`, using your host's hostname)
   - `MemoryHigh` / `MemoryMax` — uncomment on 4 GB hosts (e.g., `3G` / `3584M`)

3. Reload systemd, start the service, and keep it running across logouts and reboots:

```bash
systemctl --user daemon-reload
systemctl --user start antigravity.service
loginctl enable-linger "$USER"
```

4. Sign in once with your Google Account:

```bash
podman exec -it antigravity agy login --no-browser
```

   Open the printed URL in a browser, authorize your account, and paste the returned code into the terminal. Within 5 seconds, the container detects the credentials and starts `agy remote-control serve`.

5. Verify the running instance:

```bash
podman exec antigravity agy remote-control status
podman exec antigravity agy server status
```

## Alternative: Docker Compose

```bash
# Optional overrides:
# export WORKSPACE_DIR=/absolute/path/to/project
# export ANTIGRAVITY_DEVICE_NAME=my-devbox

docker compose up -d --build
docker compose exec -it antigravity agy login --no-browser
```

Stop with:

```bash
docker compose down
```

When using rootless `podman-compose`, uncomment `userns_mode: "keep-id:uid=1000,gid=1000"` in `docker-compose.yml` (Quadlet is preferred for systemd integration).

## Configuration Reference

| Variable / Mount | Default | Description |
| --- | --- | --- |
| `ANTIGRAVITY_DEVICE_NAME` | `antigravity-%H` (Quadlet, host hostname) / `antigravity-container` (Compose) | Written to `userSettings.cliRemoteControlHostname` in `~/.gemini/config/config.json` |
| `CHROME_CDP_PORT` | `9222` | Loopback CDP port inside the container |
| `WORKSPACE_DIR` | `.` (Compose) / `~/workspace` (Quadlet) | Host directory mounted to `/workspace` |
| `antigravity-home` | named volume | Persists `/home/devuser` across rebuilds and restarts |

## Security Design

- **Zero published ports**: no listener is exposed on the host or LAN; Remote Control initiates outbound connections only.
- **Loopback-only CDP**: Chrome binds `--remote-debugging-address=127.0.0.1` inside the container network namespace.
- **Unprivileged runtime**: runs as `devuser` (`1000:1000`) with `DropCapability=all` / `cap_drop: [ALL]`, `NoNewPrivileges=true`, and `PidsLimit=1024`.
- **Protected entrypoint**: `/usr/local/bin/startup.sh` is owned by `root:root` (`0755`) so workspace/home mounts cannot alter or shadow it.
- **Supply-chain checks**: Google Chrome's APT signing key fingerprint (`EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796`) is verified during build, and the official `agy` installer verifies SHA-512 checksums.
- **Chromium compatibility**: `seccomp=unconfined`, `shm_size=2g`, and the `--disable-dev-shm-usage` wrapper allow Chromium to run reliably inside the container.

## Maintenance & Troubleshooting

### Update `agy`, Chrome, and base packages

Rebuild without layer cache (`antigravity-home` preserves credentials and settings):

```bash
podman build --no-cache --pull -t localhost/antigravity:latest .
systemctl --user restart antigravity.service
```

For Docker Compose:

```bash
docker compose build --no-cache --pull antigravity
docker compose up -d --force-recreate antigravity
```

### Rename the Remote Control device

Update `ANTIGRAVITY_DEVICE_NAME` in `~/.config/containers/systemd/antigravity.container` (or Compose environment), then run:

```bash
systemctl --user daemon-reload
systemctl --user restart antigravity.service
```

### Verify Chrome CDP and MCP registration

```bash
podman exec antigravity curl -fsS http://127.0.0.1:9222/json/version
podman exec antigravity agy mcp list
podman exec antigravity agy login --status
podman logs --tail 50 antigravity
```

### Notes

- **SELinux (`Fedora` / `RHEL` / `Rocky` / `Alma`)**: `Volume=%h/workspace:/workspace:rw,z` applies a shared SELinux label automatically on SELinux-enforcing hosts and is safely ignored on Debian/Ubuntu/Raspberry Pi OS/Arch.
- **Subordinate UID/GID ranges on minimal Linux servers**: if `UserNS=keep-id` fails, verify `grep "^$USER:" /etc/subuid /etc/subgid` and allocate a range with `sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$USER"`.
- **First start on microSD cards**: rootless Podman with `UserNS=keep-id` runs `storage-chown-by-maps` once per newly built image to map UID ownership. On SSD/NVMe `x86_64` hosts this completes quickly, while on slow microSD storage it can take several minutes; `TimeoutStartSec=900` is configured in the Quadlet unit to accommodate it. Subsequent restarts are immediate.
- **Chrome profile locks on restart**: `startup.sh` removes stale `SingletonLock`, `SingletonCookie`, and `SingletonSocket` files before starting Chrome so container recreation with a new hostname never blocks startup.
