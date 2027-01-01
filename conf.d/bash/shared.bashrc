# Shared interactive Bash layer sourced across Omarchy, macOS, and Linux hosts.
# shellcheck shell=bash

[[ $- != *i* ]] && return

# Ensure user-local binaries are reachable without reordering Omarchy's agent-accounts/bin
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$PATH:$HOME/.local/bin" ;;
esac

# Create a directory and immediately cd into it
mkcd() {
  mkdir -p -- "$1" && cd -- "$1" || return
}

# Fallback zoxide cd helper when not already provided by Omarchy
if ! declare -F zd >/dev/null 2>&1 && command -v zoxide >/dev/null 2>&1; then
  zd() {
    if [ $# -eq 0 ]; then
      builtin cd ~ && return
    elif [ -d "$1" ]; then
      builtin cd "$1" || return
    else
      z "$@" && printf "\U000F17A9 " && pwd || echo "Error: Directory not found"
    fi
  }
  alias cd="zd"
fi

# Fallback fzf file preview helper when not already provided by Omarchy
if ! alias ff >/dev/null 2>&1 && command -v fzf >/dev/null 2>&1 && command -v bat >/dev/null 2>&1; then
  alias ff="fzf --preview 'bat --style=numbers --color=always {}'"
fi

# Atuin searchable shell history (local-only by default; requires bash-preexec in Bash)
if command -v atuin >/dev/null 2>&1 && [[ -z "${_DOTFILES_ATUIN_INIT:-}" ]]; then
  for _preexec in \
    /opt/homebrew/etc/profile.d/bash-preexec.sh \
    /usr/local/etc/profile.d/bash-preexec.sh \
    /usr/share/bash-preexec/bash-preexec.sh \
    "$HOME/.bash-preexec.sh"; do
    if [[ -r "$_preexec" ]]; then
      source "$_preexec"
      break
    fi
  done
  unset _preexec

  if declare -F __bp_install_after_session_init >/dev/null 2>&1 || [[ -n "${bash_preexec_imported:-}" ]]; then
    eval "$(atuin init bash)"
    _DOTFILES_ATUIN_INIT=1
  fi
fi

# fnox directory-aware secret loading (no-op outside directories containing fnox.toml)
if command -v fnox >/dev/null 2>&1 && [[ -z "${_DOTFILES_FNOX_INIT:-}" ]]; then
  eval "$(fnox activate bash)"
  _DOTFILES_FNOX_INIT=1
fi

# Prefer moor as interactive pager once installed
if command -v moor >/dev/null 2>&1; then
  export PAGER="moor"
  export MANPAGER="moor"
fi

# Navi interactive cheatsheet widget (Ctrl-G)
if command -v navi >/dev/null 2>&1 && [[ -z "${_DOTFILES_NAVI_INIT:-}" ]]; then
  eval "$(navi widget bash)"
  _DOTFILES_NAVI_INIT=1
fi

# Machine-local untracked Bash experiments
[[ -r "$HOME/.bashrc.local" ]] && source "$HOME/.bashrc.local"
