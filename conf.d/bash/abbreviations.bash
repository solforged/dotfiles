# Personal inline Bash abbreviations (loaded after abbr.bash).
# shellcheck shell=bash

declare -F abbr >/dev/null 2>&1 || return 0

# Dynamic helpers for function/regex abbreviations
_abbr_dotdot() {
  local word=$1 dots out="cd .."
  dots=${word#..}
  while [[ -n $dots ]]; do
    out+="/.."
    dots=${dots#.}
  done
  REPLY=$out
}

_abbr_sudo_last() {
  local last=""
  last=$(fc -ln -1 2>/dev/null) || return 1
  # Trim leading and trailing whitespace
  last=${last#"${last%%[![:space:]]*}"}
  last=${last%"${last##*[![:space:]]}"}
  [[ -n $last ]] || return 1
  if [[ $last == sudo\ * ]]; then
    REPLY=$last
  else
    REPLY="sudo $last"
  fi
}

# Directory bookmark hashes (`~name` expands on Space, Enter, and `/`;
# combined with `shopt -s autocd`, bare `~dot` + Enter jumps right in).
abbr -g -- '~dot=~/.config/mise'
abbr -g -- '~cfg=~/.config'
abbr -g -- '~dl=~/Downloads'
abbr -g -- '~doc=~/Documents'
if [[ $(uname -s) == Darwin ]]; then
  abbr -g -- '~as=~/Library/Application\ Support'
  abbr -g -- '~lib=~/Library'
fi
abbr cdd='cd ~/.config/mise'
abbr -- -='cd -'
abbr -r '\.\.+' -f _abbr_dotdot -- dotdot

# Single-letter command expanders (inline so native Bash completion kicks in)
abbr g=git
abbr j=jj
abbr m=mise
abbr r=rg
abbr f=fd
abbr b=bat
abbr v=moor

# Git
abbr gg=lazygit lg=lazygit
abbr gs='git status -sb'
abbr gd='git diff'
abbr gl='git log --oneline --graph'
abbr gb='git branch'
abbr gw='git switch'
abbr ga='git add'
abbr gf='git fetch'
abbr gp='git push'
abbr --set-cursor gm='git commit -m "%"'

# Jujutsu
abbr jl='jj log'
abbr js='jj status'
abbr jsq='jj squash'
abbr jp='jj git push'
abbr --set-cursor jd='jj describe -m "%"'

# GitHub CLI
abbr gho='gh browse'
abbr ghp='gh pr create --fill'
abbr ghv='gh pr view --web'
abbr ghco='gh pr checkout'
abbr ghw='gh run watch'

# Mise, fnox & quick utilities
abbr mr='mise run'
abbr ml='mise run lint'
abbr mc='mise run check'
abbr mbs='mise bootstrap'
abbr mup='mise run update'
abbr fx='fnox exec --'
abbr sz='du -sh'
abbr tl='tldr --no-auto-update'

# Laziness specials
abbr -f _abbr_sudo_last -- please
abbr -f _abbr_sudo_last -- '!!'

# Global anywhere pipe/redirect suffixes (uppercase avoids filename collisions)
abbr -g C='| clip'
abbr -g L='| moor'
abbr -g J='| jq'
abbr -g G='| rg'
abbr -g W='| wc -l'
abbr -g N='>/dev/null 2>&1'
