# macOS Bash setup — ports Omarchy's Bash ergonomics cleanly to Homebrew Bash.
# shellcheck shell=bash

# Ensure Homebrew and ~/.local/bin are on PATH even in non-login interactive shells
if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$PATH:$HOME/.local/bin" ;;
esac

# Point local macOS shells and Git ssh-keygen at Bitwarden Desktop's SSH agent
# without clobbering forwarded agents over inbound SSH sessions.
if [[ -z ${SSH_CONNECTION:-} ]]; then
  export SSH_AUTH_SOCK="$HOME/.bitwarden-ssh-agent.sock"
fi

for _env_f in "$HOME/.config/bash/env.d/"*.bash; do
  [[ -r $_env_f ]] && source "$_env_f"
done
unset _env_f

[[ $- != *i* ]] && return

# Activate mise before initializing mise-installed tools (starship, zoxide, fzf, atuin, fnox, eza, bat)
if command -v mise >/dev/null 2>&1 && [[ -z ${_DOTFILES_MISE_INIT:-} ]]; then
  eval "$(mise activate bash)"
  _DOTFILES_MISE_INIT=1
fi

# Silence macOS legacy zsh notice when /bin/bash is ever invoked
export BASH_SILENCE_DEPRECATION_WARNING=1

# History & shell behavior matching Omarchy defaults
shopt -s histappend checkwinsize globstar 2>/dev/null || true
export HISTCONTROL="ignoreboth:erasedups"
export HISTSIZE=32768
export HISTFILESIZE=32768
# Disable command hashing so mise shims & version switches resolve immediately
set +h

# Modern Homebrew bash-completion@2 (mise's native brew pour installs under opt/<pkg>)
for _bc in \
  /opt/homebrew/etc/profile.d/bash_completion.sh \
  /opt/homebrew/opt/bash-completion@2/etc/profile.d/bash_completion.sh \
  /usr/local/etc/profile.d/bash_completion.sh \
  /usr/local/opt/bash-completion@2/etc/profile.d/bash_completion.sh; do
  if [[ -r $_bc ]]; then
    source "$_bc"
    break
  fi
done
unset _bc

# Colorized man pages via bat
if command -v bat >/dev/null 2>&1; then
  export MANPAGER="sh -c 'col -bx | bat -l man -p'"
  export MANROFFOPT="-c"
fi

# Core Omarchy-style eza aliases
if command -v eza >/dev/null 2>&1; then
  alias ls="eza -lh --group-directories-first --icons=auto"
  alias lsa="ls -a"
  alias lta="lt -a"
fi

# Starship prompt, Zoxide navigation, and FZF keybindings
if command -v starship >/dev/null 2>&1; then
  eval "$(starship init bash)"
fi

if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init bash)"
fi

if command -v fzf >/dev/null 2>&1; then
  eval "$(fzf --bash 2>/dev/null || true)"
fi
