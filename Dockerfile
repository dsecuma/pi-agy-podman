FROM debian:trixie-slim

ENV DEBIAN_FRONTEND=noninteractive
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Base packages
RUN apt-get update && apt-get upgrade -y && apt-get install -y --no-install-recommends \
    dbus \
    procps \
    tini \
    git \
    curl \
    gpg \
    ca-certificates \
    nodejs \
    npm \
    && rm -rf /var/lib/apt/lists/*

# Google Chrome (multi-arch: amd64 / x86_64 and arm64)
RUN case "$(dpkg --print-architecture)" in \
      amd64|arm64) ;; \
      *) echo "Unsupported architecture: $(dpkg --print-architecture) (supported: amd64, arm64)" >&2; exit 1 ;; \
    esac \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://dl.google.com/linux/linux_signing_key.pub \
       | gpg --dearmor -o /etc/apt/keyrings/google-chrome.gpg \
    && chmod 0644 /etc/apt/keyrings/google-chrome.gpg \
    && actual_fpr="$(gpg --show-keys --with-colons /etc/apt/keyrings/google-chrome.gpg | awk -F: '/^pub:/{p=1; next} p && /^fpr:/{print $10; exit}')" \
    && test "${actual_fpr}" = "EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796" \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main" \
       > /etc/apt/sources.list.d/google-chrome.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends google-chrome-stable \
    && mv /opt/google/chrome/chrome /opt/google/chrome/chrome.real \
    && printf '%s\n' \
      '#!/usr/bin/env bash' \
      'set -euo pipefail' \
      '' \
      '# Avoid /dev/shm exhaustion inside containers.' \
      'exec -a "$0" /opt/google/chrome/chrome.real \' \
      '  --disable-dev-shm-usage \' \
      '  "$@"' \
      > /opt/google/chrome/chrome \
    && chmod 755 /opt/google/chrome/chrome \
    && rm -rf /var/lib/apt/lists/*

# Chrome DevTools MCP
RUN npm install -g chrome-devtools-mcp \
    && npm cache clean --force

# Antigravity CLI
RUN curl -fsSL https://antigravity.google/cli/install.sh \
       | bash -s -- --dir /usr/local/bin \
    && chmod 0755 /usr/local/bin/agy \
    && rm -rf /root/.cache/antigravity

# Runtime user
RUN groupadd -g 1000 devuser \
    && useradd -m -u 1000 -g 1000 -s /bin/bash devuser \
    && install -d -o devuser -g devuser /workspace

COPY --chmod=0755 startup.sh /usr/local/bin/startup.sh

USER devuser
WORKDIR /home/devuser

ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/startup.sh"]
