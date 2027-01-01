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
# Omarchy workstation (e.g. amarna)
mise -E omarchy,amarna bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# macOS full workstation (MacBook Pro / Mac Studio)
mise -E macos bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# macOS lighter machine (older MacBook Pro)
mise -E macos-lite bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars

# Headless Linux / NAS
mise -E nas bootstrap --adopt YOUR_GITHUB_USER/dotfiles --save-env --prompt-vars
```

`--save-env` records the machine's chosen profile into untracked `~/.config/mise/miserc.local.toml`, and `--prompt-vars` saves your Git identity (`git_name`, `git_email`, `git_signing_key`) locally under `$MISE_STATE_DIR/vars.toml`—never committed to git.

---

## Module Architecture

Every module is a self-contained 1-level directory under `conf.d/<module>/` containing its TOML config, OS overlays, and dotfile sources side-by-side—no numeric prefixes, no separate mirror tree.

### Always-on modules (loaded on every machine, including the NAS)

| Module | What it owns |
|---|---|
| `conf.d/bash/` | Cross-platform Bash, `[env]`, `[shell_alias]`, Starship, Atuin (local-only), `fnox` activation, Readline `inputrc` |
| `conf.d/fnox/` | jdx `fnox` secrets manager (`packslip:`) + global 1Password (`op`) provider scaffold (`~/.config/fnox/config.toml`) |
| `conf.d/git/` | Templated `~/.config/git/config` (`delta`, `main`, 1Password SSH signing), native Git 2.54+ global commit-style soft-warn hook (`committed` + 50/72 & 1–2 paragraph bias), global `hk` (`packslip:`) hook shim + `~/.config/hk/config.pkl`, `gitleaks`, global ignore, SSH config |
| `conf.d/neovim/` | LazyVim base (leaves `theme.lua` to Omarchy on Linux; sets Tokyo Night on macOS & NAS) |
| `conf.d/tui/` | Mise-first CLI/TUI tools & linters (`ripgrep`, `fd`, `bat`, `eza`, `jq`, `gh`, `starship`, `zoxide`, `fzf`, `delta`, `lazygit`, `yazi`, `btop`, `atuin`, `shellcheck`, `shfmt`, `taplo`, `stylua`, `actionlint`, `typos`) and configs |

### Toggleable modules (composed via `[env_sets]` in `miserc.toml`)

| Module | Toggle name | What it owns |
|---|---|---|
| `conf.d/dev/` | `dev` | Node/pnpm/Bun, Python/uv/Ruff, Rust/cargo-binstall, Go, Docker CLI + macOS `swiftly` & OrbStack |
| `conf.d/ghostty/` | `ghostty` | Ghostty split config (`shared.conf` + OS `macos.conf`/`omarchy.conf`, Tokyo Night on macOS, live Omarchy theme/font preserved on Linux) |
| `conf.d/cursor/` | `cursor` + `cursor-{linux,macos}` | Cursor cask (macOS), shared `keybindings.json`, and non-destructive `settings.json` partial merge |
| `conf.d/agents/` | `agents` | Agent CLIs (`claude`, `codex`, `gemini`, `opencode`, `pi`), canonical `~/.agents/AGENTS.md` (+ macOS harness links), individual custom skills (`symlink-each`), and safe partial merges + `mise mcp` |
| `conf.d/omarchy/` | `omarchy` | Hyprland user overrides (excluding `monitors.lua`), `shell.json` partial merge, `uwsm/env.d/`, extra Arch/AUR packages |
| `conf.d/macos/` | `macos` | Xcode CLT, Homebrew Bash + completions + `bash-preexec`, GUI casks (1Password, Brave, Tinycast, JetBrainsMono Nerd Font), declarative `[bootstrap.settings.macos]` |
| `conf.d/hosts/` | `<hostname>` | Optional per-host overrides (e.g. `mise.amarna.toml`) |

---

## Turning Modules On & Off Per Machine

Presets are defined in `miserc.toml`:

```toml
[env_sets]
nas        = ["nas"]
omarchy    = ["omarchy", "dev", "ghostty", "cursor", "cursor-linux", "agents"]
macos      = ["macos", "dev", "ghostty", "cursor", "cursor-macos", "agents"]
macos-lite = ["macos", "dev", "ghostty"]
```

*(When adopting onto an already-initialized machine such as a stock Omarchy install, pass `--force-dotfiles` on the first run—`mise` backs up any replaced files automatically into `$MISE_STATE_DIR`.)*

To customize one machine (for example, turning off `cursor` on an older MacBook Pro or adding `dev` on the NAS), edit `~/.config/mise/miserc.local.toml` (gitignored):

```toml
env = ["macos", "dev", "ghostty", "agents"]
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
| `mise vars prompt && mise dot apply` | Set or update per-machine Git name, email, and 1Password SSH signing key |
| `mise skills sync` | Sync `mise`'s built-in skill and any declared `[skills]` into coding agent directories |

---

## Global Git Commit Rules & `hk`

- **Native Git 2.54+ config hooks** (`[hook "..."]` in `conf.d/git/config.tmpl`, paired with `brew:git` on macOS) run globally across every repository without overriding per-repo `.git/hooks/`:
  - `commit-style` (`~/.config/git/hooks/check-commit-msg`) soft-warns on non-imperative titles, titles over 50/72 chars, trailing periods, missing blank lines, body lines over 72 chars, or bodies exceeding 2 paragraphs. Set `GIT_COMMIT_STYLE_STRICT=1` to hard-reject, or `GIT_COMMIT_STYLE_SKIP=1` to skip.
  - `hk-*` (`~/.config/git/hooks/run-hk`) runs `mise x -- hk run <hook>` in any repo with an `hk.pkl` (including `~/.config/mise/hk.pkl`) and no-ops silently everywhere else.
- **`packslip` provenance**: `hk`, `fnox`, and `usage` install through `mise`'s built-in `packslip:` backend with Sigstore verification, pinned signers (`mise packslip pins`), and shell completions (`packslip.compinit = true`).

## Omarchy Linux Notes

- **System updates**: Always use `omarchy update` for Arch/Omarchy package upgrades (never `pacman -Syu` directly; Omarchy guards against it).
- **Default terminal**: On a fresh Omarchy install, run `omarchy install terminal ghostty` so Omarchy configures `xdg-terminals.list` and default Ghostty theming alongside our split `shared.conf` / `platform.conf`.
- **Bash activation**: Omarchy's `/usr/share/omarchy/default/bash/init` already activates `mise` with `_omarchy_prioritize_agent_accounts_path`, so `[bootstrap.mise_shell_activate]` is intentionally disabled on `omarchy`.
- **Theming**: `conf.d/ghostty/omarchy.conf` and `conf.d/neovim/` intentionally leave live theme/font hooks to Omarchy. On macOS, Ghostty, Neovim, and Cursor default to **Tokyo Night** as a clean baseline.
