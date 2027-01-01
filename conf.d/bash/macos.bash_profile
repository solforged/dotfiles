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

if [[ $- == *i* ]]; then
  [[ -r "$HOME/.bashrc" ]] && source "$HOME/.bashrc"
elif command -v mise >/dev/null 2>&1; then
  eval "$(mise activate bash --shims)"
fi
