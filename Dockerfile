# syntax=docker/dockerfile:1.7
#
# Containerized dev sandbox with Claude Code preinstalled in
# --dangerously-skip-permissions mode. Bundles a fairly fat toolchain
# (Go, Flutter, the whisper.cpp build chain, parec/gawk/sox) carried
# over from the project this was extracted from. Trim freely for a
# slimmer image — the only hard requirements for Claude Code itself
# are Node.js, git, gh, and the non-root user setup at the bottom.
#
# Build:  ./claude-sandbox build      (or: make build)
# Run:    ./claude-sandbox            (or: make run)

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

# Pinned versions — bump intentionally.
ARG GO_VERSION=1.23.4
ARG FLUTTER_REF=stable
ARG NODE_MAJOR=20

# UID/GID are matched to the host user at build time so bind-mounted
# files (the project repo, ~/.claude, ~/.config/gh) stay writable
# without root-owned droppings on the host.
ARG USERNAME=dev
ARG USER_UID=1000
ARG USER_GID=1000

# ── Base toolchain ────────────────────────────────────────────────
# build-essential / clang / cmake / ninja / pkg-config: native build
#   chains (e.g. cgo against C/C++ libraries, Flutter Linux desktop).
# libgtk-3-dev / liblzma-dev / libsecret-1-dev / libglu1-mesa /
#   libxrandr2: Flutter Linux desktop deps (per `flutter doctor`).
# gawk / sox / pulseaudio-utils: parec capture + translate-shell
#   (drop these if your project doesn't need audio tooling).
# git / openssh-client / gh: source control + PRs.
# nodejs: Claude Code is npm-distributed.
RUN apt-get update && apt-get install -y --no-install-recommends \
        bash ca-certificates curl wget gnupg lsb-release \
        sudo unzip xz-utils zip file \
        build-essential clang cmake ninja-build pkg-config \
        libc6-dev libstdc++-12-dev \
        libgtk-3-dev liblzma-dev libsecret-1-dev \
        libglu1-mesa libxrandr2 \
        gawk sox pulseaudio-utils \
        git openssh-client \
        vim less jq tree ripgrep \
        python3 python3-pip \
        fonts-dejavu-core \
    && rm -rf /var/lib/apt/lists/*

# ── GitHub CLI ────────────────────────────────────────────────────
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | gpg --dearmor -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && chmod 644 /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/*

# ── Node.js (Claude Code runtime) ─────────────────────────────────
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# ── Go ────────────────────────────────────────────────────────────
RUN ARCH=$(dpkg --print-architecture) \
    && case "$ARCH" in \
         amd64) GOARCH=amd64 ;; \
         arm64) GOARCH=arm64 ;; \
         *) echo "unsupported arch $ARCH"; exit 1 ;; \
       esac \
    && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${GOARCH}.tar.gz" \
       | tar -C /usr/local -xz
ENV PATH="/usr/local/go/bin:${PATH}"

# ── Flutter ───────────────────────────────────────────────────────
# Cloned from the official channel (vs. a versioned tarball) so
# `flutter upgrade` inside the container Just Works. World-writable
# so the non-root user can run `flutter precache` / pub get against
# this tree.
ENV FLUTTER_HOME=/opt/flutter
RUN git clone --depth 1 -b ${FLUTTER_REF} \
        https://github.com/flutter/flutter.git ${FLUTTER_HOME} \
    && chmod -R a+rwX ${FLUTTER_HOME}
ENV PATH="${FLUTTER_HOME}/bin:${FLUTTER_HOME}/bin/cache/dart-sdk/bin:${PATH}"

# ── Claude Code CLI ───────────────────────────────────────────────
RUN npm install -g @anthropic-ai/claude-code \
    && npm cache clean --force

# ── Non-root user ─────────────────────────────────────────────────
# Passwordless sudo so the agent can `apt-get install` extras at
# runtime without bouncing the container.
RUN if [ "${USER_UID}" = "0" ] || [ "${USER_GID}" = "0" ]; then \
        echo "USER_UID/USER_GID must be non-zero; got UID=${USER_UID} GID=${USER_GID}" >&2; \
        exit 1; \
    fi \
    && if ! getent group ${USER_GID} >/dev/null; then \
           groupadd --gid ${USER_GID} ${USERNAME}; \
       else \
           existing=$(getent group ${USER_GID} | cut -d: -f1); \
           echo "GID ${USER_GID} already taken by group '${existing}'; reusing it for ${USERNAME}"; \
           groupmod -n ${USERNAME} "${existing}" 2>/dev/null || true; \
       fi \
    && if ! getent passwd ${USER_UID} >/dev/null; then \
           useradd --uid ${USER_UID} --gid ${USER_GID} -m -s /bin/bash ${USERNAME}; \
       else \
           existing=$(getent passwd ${USER_UID} | cut -d: -f1); \
           echo "UID ${USER_UID} already taken by user '${existing}'; reusing it as ${USERNAME}"; \
           usermod -l ${USERNAME} -d /home/${USERNAME} -m "${existing}" 2>/dev/null || true; \
       fi \
    && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} \
    && chmod 0440 /etc/sudoers.d/${USERNAME}

# Go caches under /workspace so they survive container restarts via
# the bind mount and don't bloat the image. Created lazily on first
# `go` invocation; we just point the env at the right paths.
ENV GOPATH=/workspace/.gocache/go \
    GOCACHE=/workspace/.gocache/build \
    GOMODCACHE=/workspace/.gocache/mod

USER ${USERNAME}
WORKDIR /home/${USERNAME}

# Pre-warm Flutter — runs as the non-root user so the engine
# artefacts land owned by ${USERNAME}, not root. Failures here are
# non-fatal (offline build, network blip): `flutter run` will redo
# the precache on first invocation.
RUN git config --global --add safe.directory ${FLUTTER_HOME} \
    && flutter config --no-analytics --no-cli-animations >/dev/null \
    && flutter precache --linux --no-android --no-ios --no-web --no-macos --no-windows \
       || echo "flutter precache deferred to first run"

WORKDIR /workspace

COPY --chown=${USERNAME}:${USERNAME} entrypoint.sh /usr/local/bin/claude-sandbox-entrypoint
USER root
RUN chmod 0755 /usr/local/bin/claude-sandbox-entrypoint
USER ${USERNAME}

ENTRYPOINT ["/usr/local/bin/claude-sandbox-entrypoint"]
# Default: drop straight into Claude with permissions bypassed.
# Override the CMD for `bash`, `make ...`, etc.
CMD ["claude", "--dangerously-skip-permissions"]
