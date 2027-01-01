---
name: dotfiles-conventions
description: >
  Conventions for editing this machine's modular mise dotfiles repository under ~/.config/mise/.
  Use when adding tools, packages, dotfiles, host overrides, or macOS/Omarchy settings.
---

# Dotfiles conventions (`~/.config/mise`)

- The repository root IS `~/.config/mise`.
- Modules are 1-level co-located folders under `conf.d/<module>/` with their TOML and source files side-by-side.
- Always-on modules (`bash`, `git`, `neovim`, `tui`) use `mise.toml` plus optional OS overlays (`mise.omarchy.toml`, `mise.macos.toml`, `mise.nas.toml`).
- Toggleable modules (`dev`, `ghostty`, `cursor`, `agents`, `media`, `omarchy`, `macos`) use `mise.<module>.toml` and are composed in `miserc.toml` `[env_sets]` or overridden per machine in `miserc.local.toml`.
- Host-specific tweaks belong in `conf.d/hosts/mise.<hostname>.toml`.
- Never commit secrets or `*.local.toml` files; use interactive `[vars]` (`--prompt-vars`) or `fnox` (`age` / Bitwarden `rbw`).
- Validate every change with `mise run lint` and `mise run check` before applying.
