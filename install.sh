#!/bin/sh
# One-shot workstation bootstrapper for mise dotfiles.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/YOUR_GITHUB_USER/dotfiles/main/install.sh | sh
#
# Overrides:
#   DOTFILES_REPO="owner/repo"   GitHub owner/repo or Git URL (default: YOUR_GITHUB_USER/dotfiles)
#   DOTFILES_PROFILE="macos"     Force a mise env/env_set (auto-detected if unset)
#   DOTFILES_HOST="amarna"       Optional host profile under conf.d/hosts/mise.<host>.toml
#   DOTFILES_DRY_RUN="1"         Preview changes without applying
#   DOTFILES_FORCE="1"           Pass --force-dotfiles (backs up conflicting stock files)

set -eu

DOTFILES_REPO="${DOTFILES_REPO:-YOUR_GITHUB_USER/dotfiles}"
DOTFILES_PROFILE="${DOTFILES_PROFILE:-}"
DOTFILES_HOST="${DOTFILES_HOST:-}"
DOTFILES_DRY_RUN="${DOTFILES_DRY_RUN:-0}"
DOTFILES_FORCE="${DOTFILES_FORCE:-0}"

log() {
  printf '\n==> %s\n' "$1"
}

die() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

detect_profile() {
  if [ -n "$DOTFILES_PROFILE" ]; then
    printf '%s' "$DOTFILES_PROFILE"
    return
  fi

  case "$(uname -s)" in
    Darwin)
      printf '%s' "macos"
      ;;
    Linux)
      if [ -d /usr/share/omarchy ]; then
        printf '%s' "omarchy"
      else
        printf '%s' "nas"
      fi
      ;;
    *)
      die "Unsupported operating system: $(uname -s)"
      ;;
  esac
}

ensure_mise() {
  if command -v mise >/dev/null 2>&1; then
    MISE_BIN="$(command -v mise)"
    return
  fi

  if [ -x "$HOME/.local/bin/mise" ]; then
    MISE_BIN="$HOME/.local/bin/mise"
    return
  fi

  log "Installing mise..."
  command -v curl >/dev/null 2>&1 || die "curl is required to install mise"
  curl -fsSL https://mise.run | sh

  if [ -x "$HOME/.local/bin/mise" ]; then
    MISE_BIN="$HOME/.local/bin/mise"
  elif command -v mise >/dev/null 2>&1; then
    MISE_BIN="$(command -v mise)"
  else
    die "mise installation succeeded, but binary was not found on PATH or in ~/.local/bin/mise"
  fi
}

main() {
  if [ "$DOTFILES_REPO" = "YOUR_GITHUB_USER/dotfiles" ]; then
    die "Set DOTFILES_REPO='owner/repo' (or update the default in install.sh) before bootstrapping."
  fi

  ensure_mise

  profile="$(detect_profile)"
  env_arg="$profile"

  if [ -n "$DOTFILES_HOST" ]; then
    env_arg="${env_arg},${DOTFILES_HOST}"
  fi

  log "Bootstrapping '${DOTFILES_REPO}' with profile '${env_arg}'"

  force_flag=""
  if [ "$DOTFILES_FORCE" = "1" ]; then
    force_flag="--force-dotfiles"
  fi

  if [ "$DOTFILES_DRY_RUN" = "1" ]; then
    # shellcheck disable=SC2086
    "$MISE_BIN" -E "$env_arg" bootstrap --adopt "$DOTFILES_REPO" --dry-run $force_flag
  elif [ -t 0 ]; then
    # shellcheck disable=SC2086
    "$MISE_BIN" -E "$env_arg" bootstrap --adopt "$DOTFILES_REPO" --save-env --prompt-vars $force_flag
  else
    # shellcheck disable=SC2086
    "$MISE_BIN" -E "$env_arg" bootstrap --adopt "$DOTFILES_REPO" --save-env $force_flag
    printf '\nNote: non-interactive stdin detected. Run "mise vars prompt && mise dot apply" to set Git identity.\n'
  fi

  log "Bootstrap complete. Start a new login shell to pick up all changes."
}

main "$@"
