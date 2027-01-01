# macOS login shell bridge — sources Homebrew and ~/.bashrc
# shellcheck shell=bash

if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

[[ -r "$HOME/.bashrc" ]] && source "$HOME/.bashrc"
