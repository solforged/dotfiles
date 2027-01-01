<!-- Your instructions for every coding agent. Omarchy links this file into each agent harness (Claude Code, Codex, Pi, OpenCode, and the rest), and mise dotfiles replicate the same links on macOS. -->

# Global agent guidelines

- Prefer minimal, idiomatic changes and verify with existing tests or dry-runs before finishing.
- Never commit secrets, tokens, or `.local.toml` machine overrides to version control.
- On Omarchy Linux, treat `/usr/share/omarchy/` as read-only and never run `pacman -Syu` directly (use `omarchy update`).
- For workstation dotfiles changes, edit modules inside `~/.config/mise/conf.d/<module>/` and validate with `mise run check`.

## Git Commit Conventions

- Write commit titles in **imperative mood** ("Add ...", "Fix ...", "Update ..."), capitalized, with no trailing period.
- Aim for titles **<= 50 characters** (hard cap **72 characters**).
- Separate title and body with a blank line.
- Wrap body prose at **72 characters** and keep bodies to **1-2 concise paragraphs** explaining *why* and *what* changed.
