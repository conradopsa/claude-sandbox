# claude-sandbox

Containerized dev environment with the Claude Code CLI preinstalled
and launched in `--dangerously-skip-permissions` mode.

The intent is "agentic Claude with the brakes off, but only inside a
disposable container." Anything destructive Claude tries hits the
container's filesystem — the only host paths it can write to are the
ones explicitly bind-mounted (your project, `~/.claude`,
`~/.config/gh`).

## Quickstart

```bash
# Build once (~10–20 min: pulls Flutter, Go, Node, apt deps).
make build

# From inside any project directory you want sandboxed:
cd ~/projects/my-project
~/projects/claude-sandbox/claude-sandbox        # interactive Claude
~/projects/claude-sandbox/claude-sandbox shell  # bash instead
~/projects/claude-sandbox/claude-sandbox make test   # one-off command
```

The current directory (or `CLAUDE_SANDBOX_MOUNT` if set) is bind-mounted
to `/workspace` inside the container.

## What's bind-mounted

| Host path           | Container path        | Mode | Purpose                            |
| ------------------- | --------------------- | ---- | ---------------------------------- |
| `$PWD` (or `$CLAUDE_SANDBOX_MOUNT`) | `/workspace` | rw | source tree, edits persist on host |
| `~/.claude`         | `/home/dev/.claude`   | rw   | reuse your Claude login + config   |
| `~/.config/gh`      | `/home/dev/.config/gh`| rw   | reuse your `gh auth` token         |
| `~/.gitconfig`      | `/home/dev/.gitconfig`| ro   | git identity                       |
| `~/.ssh`            | `/home/dev/.ssh`      | ro   | git push over ssh                  |

`GITHUB_TOKEN` and `GH_TOKEN` from the host env are forwarded into the
container, and the entrypoint runs `gh auth login --with-token` /
`gh auth setup-git` so the same token authenticates both `gh` and
HTTPS git pushes.

To use a separate Claude profile (instead of sharing the host's):

```bash
CLAUDE_SANDBOX_CLAUDE_HOME=$HOME/.claude-sandbox make run
```

## What's preinstalled

- **Claude Code** (`@anthropic-ai/claude-code`) on Node 20.
- **Go** (pinned via `GO_VERSION` build arg), `CGO_ENABLED=1`-ready.
- **Flutter** stable on `/opt/flutter`, Linux desktop precached.
- **Native build chain**: `clang`, `cmake`, `ninja-build`,
  `pkg-config`, `libc6-dev`, `libstdc++-12-dev`.
- **Linux Flutter desktop deps**: `libgtk-3-dev`, `liblzma-dev`,
  `libsecret-1-dev`, `libglu1-mesa`, `libxrandr2`.
- **Runtime tooling**: `gawk`, `sox`, `pulseaudio-utils` (`parec`),
  `gh`, `git`, `ripgrep`, `jq`, `vim`.

The non-root `dev` user has passwordless `sudo`, so Claude (or you)
can `apt-get install` extras without rebuilding.

`go` caches live in `/workspace/.gocache/{build,mod,go}` so they
survive container restarts via the bind mount.

> **Trim the image.** The Go/Flutter/whisper stack is inherited from
> the project this sandbox was carved out of. If your project doesn't
> need them, delete the relevant `RUN` blocks in `Dockerfile` and
> rebuild — the only hard requirements for Claude Code itself are
> Node.js, git, gh, and the non-root user setup at the bottom.

## Caveats

- **First build is slow.** Flutter alone is ~2 GB after `precache`.
  Subsequent runs are instant — the container starts in under a
  second once the image exists.
- **`parec` won't capture host audio.** `pulseaudio-utils` is
  installed for completeness, but the container has no PulseAudio
  socket. Live capture is a host-side activity; use the sandbox for
  building, testing, and Claude-driven edits.
- **CUDA is not bundled.** Add `--gpus all` (and a CUDA-bearing base
  image) yourself if you need GPU passthrough.
- **`--dangerously-skip-permissions`.** Claude won't prompt before
  running shell commands, edits, or network calls inside the
  container. Don't bind-mount additional host directories you
  wouldn't be comfortable handing to an agent with full access.

## Files

```
.
├── Dockerfile         – the image definition
├── claude-sandbox     – build/run/shell wrapper script
├── entrypoint.sh      – container entrypoint (git + gh auth wiring)
├── Makefile           – `make build|run|shell` shortcuts
└── README.md
```

## Env var reference

| Var                            | Default              | Purpose                                  |
| ------------------------------ | -------------------- | ---------------------------------------- |
| `CLAUDE_SANDBOX_MOUNT`         | `$PWD`               | host dir bind-mounted to `/workspace`    |
| `CLAUDE_SANDBOX_IMAGE`         | `claude-sandbox:latest` | docker image tag                      |
| `CLAUDE_SANDBOX_CONTAINER`     | `claude-sandbox`     | docker container name                    |
| `CLAUDE_SANDBOX_CLAUDE_HOME`   | `$HOME/.claude`      | host dir used as the container's `~/.claude` |
| `GITHUB_TOKEN` / `GH_TOKEN`    | (none)               | forwarded to gh + git inside the container |
