# macOS login shell bridge — sets up Homebrew, ~/.local/bin, and ~/.bashrc
# shellcheck shell=bash

if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$PATH:$HOME/.local/bin" ;;
esac

if [[ -z ${SSH_CONNECTION:-} ]]; then
  export SSH_AUTH_SOCK="$HOME/.bitwarden-ssh-agent.sock"
fi

for _env_f in "$HOME/.config/bash/env.d/"*.bash; do
  [[ -r $_env_f ]] && source "$_env_f"
done
unset _env_f

if [[ $- == *i* ]]; then
  [[ -r "$HOME/.bashrc" ]] && source "$HOME/.bashrc"
elif command -v mise >/dev/null 2>&1; then
  eval "$(mise activate bash --shims)"
fi
