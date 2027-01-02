# dotfiles

Declarative, one-shot workstation & homelab dotfiles powered natively by [`mise`](https://mise.jdx.dev) (`mise bootstrap` + `mise dotfiles`), designed to maintain Omarchy Linux workstations (`amarna` and future boxes), macOS machines (MacBook Pro, Mac Studio, older MacBook Pro), and headless Linux servers (NAS) from one clean repository.

This repository **is** `~/.config/mise`.

---

## One-Shot Bootstrap on a New Machine

### Option A — Thin wrapper (installs `mise` if missing, auto-detects OS)

Replace `YOUR_GITHUB_USER/dotfiles` with your GitHub slug (or edit the default in `install.sh`):

```sh
DOTFILES_REPO="YOUR_GITHUB_USER/dotfiles" \
  sh -c "$(curl -fsSL https://raw.githubusercontent.com/YOUR_GITHUB_USER/dotfiles/main/install.sh)"
```

Optional overrides:
- `DOTFILES_PROFILE=macos-lite` — pick a lighter profile (e.g., older MacBook Pro)
- `DOTFILES_PROFILE=nas` — headless Linux / NAS
- `DOTFILES_HOST=amarna` — layer a host file from `conf.d/hosts/mise.<host>.toml`
- `DOTFILES_DRY_RUN=1` — preview without applying

### Option B — Pure `mise` (if `mise` is already installed)

```sh
# Omarchy workstation (e.g. amarna, with NAS CIFS automounts)
mise -E omarchy,amarna,nas-client,nas-client-linux bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# macOS full workstation (MacBook Pro / Mac Studio, with NAS helpers)
mise -E macos,nas-client bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# macOS lighter machine (older MacBook Pro)
mise -E macos-lite bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# Generic headless Linux host
mise -E nas bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# Ubuntu NAS server (nineveh — full host infra + Docker Compose stacks)
mise -E nineveh bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars
```

`--save-env` records the machine's chosen profile into untracked `~/.config/mise/miserc.local.toml`, and `--prompt-vars` saves your Git identity (`git_name`, `git_email`) locally under `$MISE_STATE_DIR/vars.toml`—never committed to git.

---

## Module Architecture

Every module is a self-contained 1-level directory under `conf.d/<module>/` containing its TOML config, OS overlays, and dotfile sources side-by-side—no numeric prefixes, no separate mirror tree.

### Always-on modules (loaded on every machine, including the NAS)

| Module | What it owns |
|---|---|
| `conf.d/bash/` | Cross-platform Bash, `[env]`, `[shell_alias]`, Starship, Atuin (local-only), `fnox` activation, Readline `inputrc` |
| `conf.d/fnox/` | jdx `fnox` secrets manager (`packslip:`) + global Vaultwarden/Bitwarden (`bw`) provider scaffold (`~/.config/fnox/config.toml`) |
| `conf.d/git/` | Templated `~/.config/git/config` (`delta`, `main`, zero-prompt Tier-1 hardware commit signing via `~/.config/git/signing-host.conf` with per-repo overrides in `~/.config/git/signing.conf`), native Git 2.54+ global commit-style soft-warn hook (`committed` + 50/72 & 1–2 paragraph bias) and `pre-push` guardrail (`gitleaks` secret scan, signed-commit gate, and `main`/`master` force-push block), global `hk` hook shim + `~/.config/hk/config.pkl`, hardware-backed two-tier SSH configs (`sc_auth` Secure Enclave on macOS, `ssh-tpm-agent` on Omarchy, `nineveh-breakglass` YubiKey), Day-0-safe `authorized_keys` + `allowed_signers` sync, and `host:*` / `ssh:*` / `gh:enforce-repo` tasks |
| `conf.d/neovim/` | LazyVim base (leaves `theme.lua` to Omarchy on Linux; sets Tokyo Night on macOS & NAS) |
| `conf.d/tui/` | Mise-first CLI/TUI tools & linters (`ripgrep`, `fd`, `bat`, `eza`, `jq`, `gh`, `jj`, `starship`, `zoxide`, `fzf`, `delta`, `lazygit`, `yazi`, `btop`, `atuin`, `navi`, `tealdeer`, `moor` pager via OS overlays, `shellcheck`, `shfmt`, `taplo`, `stylua`, `actionlint`, `typos`) and curated cheatsheets |

### Toggleable modules (composed via `[env_sets]` in `miserc.toml`)

| Module | Toggle name | What it owns |
|---|---|---|
| `conf.d/dev/` | `dev` (+ `orbstack`) | Node/pnpm/Bun, Python/uv/Ruff, Rust/cargo-binstall, Go, Docker CLI + macOS `swiftly` (OrbStack split into optional `orbstack` toggle) |
| `conf.d/ghostty/` | `ghostty` | Ghostty split config (`shared.conf` + OS `macos.conf`/`omarchy.conf`, Tokyo Night on macOS, live Omarchy theme/font preserved on Linux) |
| `conf.d/tern/` | `tern` | Tern terminal (`brew-cask:stencil-tern` on macOS, `aur:stencil-tern-bin` on Arch/Omarchy), non-destructive `settings.json` merge (fonts, editor, agent ACP/feedback), Orrery/Solforge themes, and macOS `Tern.app` CLI `PATH` |
| `conf.d/cursor/` | `cursor` + `cursor-{linux,macos}` | Cursor cask (macOS), shared `keybindings.json`, non-destructive `settings.json` partial merge, and CLI `cli-config.json` attribution merge |
| `conf.d/agents/` | `agents` (+ `vale`) | Agent CLIs (`claude`, `codex`, `gemini`, `grok`, `oh-my-pi`, `opencode`, `pi`) + `ovnfs`, `vale` + `LLMTics` prose rules, canonical `~/.agents/AGENTS.md` (+ `~/.omp/agent/AGENTS.md` & macOS harness links), individual custom skills (`symlink-each`), cross-harness hooks/statusline (`agent-vale-post-edit`, `agent-diff-budget-stop`, `agent-statusline`), Antigravity (`agy`), Claude Code, and Oh My Pi (`omp`) config/preset merges, and `mise` + `fnox` MCP servers |
| `conf.d/t3code/` | `t3code` | T3 Code desktop app and `t3` CLI (`brew-cask:t3-code` on macOS, Omarchy's `pacman:t3code-bin` on Linux), plus non-destructive `settings.json` and `client-settings.json` merges under `~/.t3/userdata/` |
| `conf.d/media/` | `media` | Personal desktop & media tools (`obsidian`, `signal`, `calibre`, `beets`, `yt-dlp`, `ffmpeg`, `flac`, `deno`), OS-templated `beets` config, `yt-dlp` defaults, and `navi` media cheatsheet |
| `conf.d/omarchy/` | `omarchy` | Hyprland user overrides (excluding `monitors.lua`, Bitwarden hotkey & autostart), `shell.json` partial merge, `uwsm/env.d/`, hardened workstation `sshd` + tailnet-only UFW rules, Bitwarden CLI (`bw` via `mise`) & AUR desktop (`bitwarden-bin`) |
| `conf.d/macos/` | `macos` | Xcode CLT, Homebrew Bash + completions + `bash-preexec`, Bitwarden GUI/CLI (`bitwarden`, `bitwarden-cli`), hardened workstation `sshd` + tailnet-only PF anchor & LaunchDaemon, Brave, Tinycast, JetBrainsMono Nerd Font, declarative `[bootstrap.settings.macos]` |
| `conf.d/nas-base/` | `nas-base` | Ubuntu NAS host infra: OpenZFS/Sanoid, Samba (`data`/`media`/`ha-backups` + `fnox` password sync), hardened SSH, strict tailnet-only `nftables` firewall, `tailscale-services-sync` (`svc:*`), standalone `ntfy`, hardware/unit/reboot/Compose alerts, `unattended-upgrades` |
| `conf.d/nas-media/` | `nas-media` | Docker Compose media stack: Jellyfin (VA-API), Audiobookshelf, Kavita, Navidrome, and Syncthing (`network_mode: host`) |
| `conf.d/nas-photos/` | `nas-photos` | Docker Compose Immich stack (pinned minor release, `vectorchord` Postgres + Valkey, VA-API) + nightly `zstd` `pg_dumpall` timer |
| `conf.d/nas-downloads/` | `nas-downloads` | Docker Compose downloads & `*arr` stack: `ts-qbit` Tailscale+Mullvad sidecar with kernel `iptables` UID 2000 kill-switch, qBittorrent, Prowlarr, Sonarr, Radarr, Bazarr, Lidarr, Seerr, and daily Recyclarr TRaSH sync |
| `conf.d/nas-vault/` | `nas-vault` | Docker Compose Vaultwarden password manager stack (non-root `2010:2010`, tailnet-only `svc:vault`, external SMTP, Bitwarden Push Relay) + nightly `age`-encrypted SQLite/state backups mirrored to Syncthing |
| `conf.d/nas-client/` | `nas-client` + `nas-client-linux` | Workstation NAS integration: `[bootstrap.remote.hosts.nineveh]`, macOS/Linux `nas:*` tasks, and Linux systemd CIFS automounts (`/mnt/nineveh/{data,media}`) |
| `conf.d/hosts/` | `<hostname>` | Optional per-host overrides (e.g. `mise.amarna.toml`, `mise.nineveh.toml`) |

---

## Turning Modules On & Off Per Machine

Presets are defined in `miserc.toml`:

```toml
[env_sets]
nas        = ["nas"]
nineveh    = ["nas", "nas-base", "nas-media", "nas-photos", "nas-downloads", "nas-vault", "nineveh"]
omarchy    = ["omarchy", "dev", "ghostty", "tern", "tern-linux", "cursor", "cursor-linux", "agents", "t3code", "vale", "media"]
macos      = ["darwin", "dev", "orbstack", "ghostty", "tern", "tern-macos", "cursor", "cursor-macos", "agents", "t3code", "vale", "media"]
macos-lite = ["darwin", "dev", "ghostty", "tern", "tern-macos"]
```

*(When adopting onto an already-initialized machine such as a stock Omarchy install, pass `--force-dotfiles` on the first run—`mise` backs up any replaced files automatically into `$MISE_STATE_DIR`.)*

To customize one machine (for example, turning off `cursor` on an older MacBook Pro or adding `dev` on the NAS), edit `~/.config/mise/miserc.local.toml` (gitignored):

```toml
env = ["darwin", "dev", "ghostty", "tern", "tern-macos", "agents", "vale"]
```

Preview and apply:

```sh
mise run check
mise bootstrap
```

To remove resources created by a module you turned off:

```sh
mise -E cursor bootstrap unapply
```

---

## Day-2 Workflow

| Command | Purpose |
|---|---|
| `mise run check` | List active configs, check dotfile drift, and run `mise bootstrap --dry-run` |
| `mise run plan` | Show Terraform-style resource plan (`mise bootstrap plan`) |
| `mise run status` | Show status of all bootstrap parts and dotfiles |
| `mise run lint` | Validate all profiles (`omarchy`, `macos`, `macos-lite`, `nas`) and run `hk check --all` |
| `mise run fix` | Auto-fix formatting & lint issues across this repo via `hk fix --all` |
| `mise run sync` | Pull latest commits and converge (`mise bootstrap --update`) |
| `mise run update` | OS-safe update (`omarchy`: skips pacman to respect Omarchy's guard; `macos`/`nas`: updates tools & packages) |
| `mise vars prompt && mise dot apply` | Set or update per-machine Git name and email |
| `mise run host:enroll` / `host:admit` | Enroll a new workstation (`workstations-age.txt` + hardware SSH keys + GitHub key) and admit it into `fnox.toml` |
| `mise run ssh:setup` / `ssh:sync-keys` / `ssh:status` | Provision hardware SSH keys & zero-prompt commit signing, sync `~/.ssh/authorized_keys` + `allowed_signers`, or audit SSH hardening and push guardrails |
| `mise run gh:enforce-repo` | Apply GitHub default-branch Ruleset (no force-push, linear history), rebase-only merge settings, and secret scanning (`--dry-run`, `--all`, `--require-pr`) |
| `mise skills sync` | Sync `mise`'s built-in skill and any declared `[skills]` into coding agent directories |
| `mise run nas:plan` / `nas:deploy` | Dry-run or push/converge `nineveh` over SSH via `mise bootstrap remote` (requires `nas-client`) |
| `mise run nas:mount` | Trigger Linux CIFS automounts or open `nineveh` SMB shares in macOS Finder (requires `nas-client`) |
| `mise run nas:health` / `nas:update-images` | On `nineveh`: inspect ZFS/ECC/Tailscale/Compose health or intentionally pull updated container images |

---

## Global Git Commit Rules & `hk`

- **Native Git 2.54+ config hooks** (`[hook "..."]` in `conf.d/git/config.tmpl`, paired with `brew:git` on macOS) run globally across every repository without overriding per-repo `.git/hooks/`:
  - `commit-style` (`~/.config/git/hooks/check-commit-msg`) auto-wraps unwrapped body prose lines to 72 characters in place (preserving code fences, indented blocks, URLs, comments, and trailers) and soft-warns on non-imperative titles, titles over 50/72 chars, trailing periods, missing blank lines, remaining lines over 72 chars, or bodies exceeding 2 paragraphs. Set `GIT_COMMIT_STYLE_STRICT=1` to hard-reject, `GIT_COMMIT_WRAP_SKIP=1` to skip auto-wrapping, or `GIT_COMMIT_STYLE_SKIP=1` to skip entirely.
  - `push-guard` (`~/.config/git/hooks/check-push`) runs across every repository on `pre-push`, hard-blocking force-pushes or deletions on `main`/`master`, requiring outgoing commits by `user.email` to be signed when `user.signingkey` is set, and blocking outgoing commits flagged by `gitleaks`. Override explicitly with `GIT_PUSH_GUARD_SKIP=1` (`GIT_PUSH_FORCE_MAIN_SKIP=1`, `GIT_PUSH_SIGN_SKIP=1`, or `GIT_PUSH_GITLEAKS_SKIP=1`).
  - `hk-*` (`~/.config/git/hooks/run-hk`) runs `mise x -- hk run <hook>` in any repo with an `hk.pkl` (including `~/.config/mise/hk.pkl`) and no-ops silently everywhere else.
- **`packslip` provenance**: `hk`, `fnox`, and `usage` install through `mise`'s built-in `packslip:` backend with Sigstore verification, pinned signers (`mise packslip pins`), and shell completions (`packslip.compinit = true`).

## Omarchy Linux Notes

- **System updates**: Always use `omarchy update` for Arch/Omarchy package upgrades (never `pacman -Syu` directly; Omarchy guards against it).
- **Default terminal**: On a fresh Omarchy install, run `omarchy install terminal ghostty` so Omarchy configures `xdg-terminals.list` and default Ghostty theming alongside our split `shared.conf` / `platform.conf`.
- **Bash activation**: Omarchy's `/usr/share/omarchy/default/bash/init` already activates `mise` with `_omarchy_prioritize_agent_accounts_path`, so `[bootstrap.mise_shell_activate]` is intentionally disabled on `omarchy`.
- **Theming**: `conf.d/ghostty/omarchy.conf` and `conf.d/neovim/` intentionally leave live theme/font hooks to Omarchy. On macOS, Ghostty, Neovim, and Cursor default to **Tokyo Night** as a clean baseline.
