#!/usr/bin/env bash
# Entrypoint for the claude-sandbox container. Normalizes git
# state and credentials so `gh`, `git`, and Claude Code work
# regardless of which host directories were bind-mounted.
set -euo pipefail

# 1. Trust every git tree we might touch — the bind-mounted repo,
#    nested submodules, and any vendored clones (e.g. Flutter).
#    Without this git refuses with "dubious ownership" when the host
#    UID doesn't line up with the in-container UID.
git config --global --add safe.directory '*' >/dev/null 2>&1 || true

# 2. Git identity. Prefer whatever the host's mounted .gitconfig
#    already says; otherwise fall back to env vars; finally a
#    placeholder so commits don't error out.
if ! git config --global --get user.name >/dev/null 2>&1; then
    git config --global user.name "${GIT_AUTHOR_NAME:-Claude Sandbox}"
fi
if ! git config --global --get user.email >/dev/null 2>&1; then
    git config --global user.email "${GIT_AUTHOR_EMAIL:-claude@sandbox.local}"
fi

# 3. GitHub auth. If the host passed GITHUB_TOKEN through, wire it
#    into both `gh` (so `gh pr create` works) and git (so HTTPS
#    pushes don't prompt). If only a mounted ~/.config/gh is
#    available, gh picks that up on its own — nothing to do.
if [ -n "${GITHUB_TOKEN:-}" ]; then
    if ! gh auth status >/dev/null 2>&1; then
        echo "$GITHUB_TOKEN" | gh auth login --with-token >/dev/null 2>&1 \
            || echo "warn: gh auth login --with-token failed; gh may be unauthenticated" >&2
    fi
    gh auth setup-git >/dev/null 2>&1 || true
fi

# 4. Claude Code refuses --dangerously-skip-permissions when uid 0;
#    the Dockerfile already drops to a non-root user, but warn
#    loudly if someone overrode that with `docker run --user 0`.
if [ "$(id -u)" = "0" ] && [ "${1:-}" = "claude" ]; then
    echo "warn: running as root — claude --dangerously-skip-permissions may refuse to start" >&2
fi

exec "$@"
