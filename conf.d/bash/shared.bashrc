# Shared interactive Bash layer sourced across Omarchy, macOS, and Linux hosts.
# shellcheck shell=bash

[[ $- != *i* ]] && return

# Ensure user-local binaries are reachable without reordering Omarchy's agent-accounts/bin
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$PATH:$HOME/.local/bin" ;;
esac

# On Linux workstations (e.g. Omarchy), point SSH_AUTH_SOCK at the local
# ssh-tpm-agent socket when unset — including in inbound SSH sessions where
# ForwardAgent is disabled and each host signs with its own TPM key.
if [[ -z ${SSH_AUTH_SOCK:-} && -n ${XDG_RUNTIME_DIR:-} && -S "${XDG_RUNTIME_DIR}/ssh-tpm-agent.sock" ]]; then
  export SSH_AUTH_SOCK="${XDG_RUNTIME_DIR}/ssh-tpm-agent.sock"
fi

# Let bare paths (including expanded `~dot` bookmark hashes) cd directly
shopt -s autocd 2>/dev/null || true

# Reclaim Omarchy's Rails alias (`r='rails'`) so `r` expands to `rg`, and ensure
# no stale alias shadows the smart `n()` function below.
unalias r n 2>/dev/null || true

# Create a directory and immediately cd into it (`mk` calls `mkcd`)
mkcd() {
  mkdir -p -- "$1" && cd -- "$1" || return
}
mk() {
  mkcd "$@"
}

# Smart editor launchers (`e` = $EDITOR, `n` = nvim; open `.` when called bare)
e() {
  if (($# == 0)); then
    "${EDITOR:-nvim}" .
  else
    "${EDITOR:-nvim}" "$@"
  fi
}

if ! declare -F n >/dev/null 2>&1; then
  n() {
    if (($# == 0)); then
      command nvim .
    else
      command nvim "$@"
    fi
  }
fi

# Cross-platform clipboard sink: Wayland -> macOS -> X11 -> OSC 52 (over SSH/Ghostty)
clip() {
  if [[ -n ${WAYLAND_DISPLAY:-} ]] && command -v wl-copy >/dev/null 2>&1; then
    wl-copy
  elif command -v pbcopy >/dev/null 2>&1; then
    pbcopy
  elif [[ -n ${DISPLAY:-} ]] && command -v xclip >/dev/null 2>&1; then
    xclip -selection clipboard
  elif [[ -n ${DISPLAY:-} ]] && command -v xsel >/dev/null 2>&1; then
    xsel --clipboard --input
  else
    local b64=""
    b64=$(base64 | tr -d '\r\n')
    printf '\033]52;c;%s\a' "$b64" >/dev/tty
  fi
}

# Copy current working directory path to clipboard
cpwd() {
  printf '%s' "$PWD" | clip
  printf 'Copied: %s\n' "$PWD"
}

# Cross-platform open (`oo` with no args opens current directory)
oo() {
  local target="${1:-.}"
  if (($# > 1)); then
    if [[ $(uname -s) == Darwin ]]; then
      command open "$@"
    else
      (xdg-open "$@" >/dev/null 2>&1 &)
    fi
    return
  fi
  if [[ $(uname -s) == Darwin ]]; then
    command open "$target"
  else
    (xdg-open "$target" >/dev/null 2>&1 &)
  fi
}

# Jump to the current Jujutsu or Git repository root
gr() {
  local root=""
  if command -v jj >/dev/null 2>&1 && root=$(jj root 2>/dev/null); then
    cd -- "$root" || return
  elif root=$(git rev-parse --show-toplevel 2>/dev/null); then
    cd -- "$root" || return
  else
    printf 'gr: not inside a git or jj repository\n' >&2
    return 1
  fi
}

# Create and enter a throwaway temporary directory
cdt() {
  local dir=""
  dir=$(mktemp -d "${TMPDIR:-/tmp}/scratch.XXXXXX") || return 1
  cd -- "$dir" && pwd
}

# Yazi with cd-on-exit
y() {
  if ! command -v yazi >/dev/null 2>&1; then
    printf 'y: yazi is not installed\n' >&2
    return 1
  fi
  local tmp="" cwd=""
  tmp=$(mktemp "${TMPDIR:-/tmp}/yazi-cwd.XXXXXX") || return 1
  yazi "$@" --cwd-file="$tmp"
  if IFS= read -r -d '' cwd <"$tmp" && [[ -n $cwd && $cwd != "$PWD" ]]; then
    builtin cd -- "$cwd" || true
  fi
  rm -f -- "$tmp"
}

# Fuzzy-jump into ~/Projects/*, ~/Work/*, and ~/.config/mise
p() {
  if ! command -v fzf >/dev/null 2>&1; then
    printf 'p: fzf is not installed\n' >&2
    return 1
  fi
  local -a dirs=()
  local root d
  # Display compact `~`-prefixed paths in fzf, then expand `~` back to $HOME below.
  # shellcheck disable=SC2088
  [[ -d "$HOME/.config/mise" ]] && dirs+=("~/.config/mise")
  for root in "$HOME/Projects" "$HOME/Work"; do
    [[ -d $root ]] || continue
    for d in "$root"/*/; do
      [[ -d $d ]] || continue
      d=${d%/}
      # shellcheck disable=SC2088
      dirs+=("~/${d#"$HOME/"}")
    done
  done
  if ((${#dirs[@]} == 0)); then
    printf 'p: no project directories found\n' >&2
    return 1
  fi

  local choice=""
  choice=$(printf '%s\n' "${dirs[@]}" | fzf --query="$*" --select-1 --exit-0 --prompt='project> ') || return 0
  [[ -n $choice ]] || return 0
  builtin cd -- "${choice/#\~/$HOME}" || return
}

# Universal archive extractor
ex() {
  if (($# == 0)); then
    printf 'usage: ex <archive>...\n' >&2
    return 2
  fi
  local f rc=0
  for f in "$@"; do
    if [[ ! -f $f ]]; then
      printf 'ex: not a file: %s\n' "$f" >&2
      rc=1
      continue
    fi
    case $f in
      *.tar.bz2 | *.tbz2) tar -xjf "$f" ;;
      *.tar.gz | *.tgz) tar -xzf "$f" ;;
      *.tar.xz | *.txz) tar -xJf "$f" ;;
      *.tar.zst | *.tzst) tar --zstd -xf "$f" ;;
      *.tar) tar -xf "$f" ;;
      *.bz2) bunzip2 "$f" ;;
      *.gz) gunzip "$f" ;;
      *.xz) unxz "$f" ;;
      *.zst) unzstd "$f" ;;
      *.zip) unzip "$f" ;;
      *.7z) 7z x "$f" ;;
      *)
        printf 'ex: unsupported archive format: %s\n' "$f" >&2
        rc=1
        ;;
    esac || rc=1
  done
  return "$rc"
}

# Fallback zoxide cd helper when not already provided by Omarchy
if ! declare -F zd >/dev/null 2>&1 && command -v zoxide >/dev/null 2>&1; then
  zd() {
    if (($# == 0)); then
      builtin cd ~ && return
    elif [[ -d $1 ]]; then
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

# fzf file picker straight into $EDITOR
ef() {
  local file=""
  if command -v bat >/dev/null 2>&1; then
    file=$(fzf --query="$*" --preview 'bat --style=numbers --color=always {}') || return 0
  else
    file=$(fzf --query="$*") || return 0
  fi
  [[ -n $file ]] && "${EDITOR:-nvim}" "$file"
}

# Live ripgrep + fzf -> open match directly in $EDITOR at line number
er() {
  if ! command -v rg >/dev/null 2>&1 || ! command -v fzf >/dev/null 2>&1; then
    printf 'er: requires rg and fzf\n' >&2
    return 1
  fi
  local rg_prefix="rg --column --line-number --no-heading --color=always --smart-case"
  local initial_query="$*"
  local selected="" preview_cmd=""
  if command -v bat >/dev/null 2>&1; then
    preview_cmd='bat --color=always --highlight-line {2} -- {1}'
  else
    preview_cmd='sed -n "{2}p" -- {1}'
  fi
  selected=$(
    FZF_DEFAULT_COMMAND="$rg_prefix $(printf '%q' "$initial_query")" \
      fzf --ansi --disabled --delimiter : \
      --query "$initial_query" \
      --bind "change:reload:$rg_prefix {q} || true" \
      --preview "$preview_cmd" \
      --preview-window 'up,60%,border-bottom,+{2}+3/3,~3'
  ) || return 0
  [[ -n $selected ]] || return 0
  local file="" line=""
  IFS=: read -r file line _ <<<"$selected"
  [[ -n $file ]] && "${EDITOR:-nvim}" "+${line:-1}" "$file"
}

# Core eza listing aliases (opaque so verbose flags stay out of history)
if command -v eza >/dev/null 2>&1; then
  alias l="eza -lh --group-directories-first --icons=auto"
  alias ll="eza -la --icons=auto --group-directories-first"
  alias lt="eza --tree --level=2 --icons=auto"
fi

# Portable AI agent CLI aliases (respect Omarchy definitions on Linux; mirror on macOS)
if ! alias c >/dev/null 2>&1 && command -v opencode >/dev/null 2>&1; then
  alias c="opencode --auto"
fi
if ! alias cx >/dev/null 2>&1 && command -v claude >/dev/null 2>&1; then
  alias cx='printf "\033[2J\033[3J\033[H" && claude --permission-mode auto'
fi
if ! alias cy >/dev/null 2>&1 && command -v codex >/dev/null 2>&1; then
  alias cy="codex --approve-for-me"
fi
if ! alias ca >/dev/null 2>&1 && command -v agy >/dev/null 2>&1; then
  alias ca="agy --dangerously-skip-permissions"
fi
if ! alias cg >/dev/null 2>&1 && command -v gemini >/dev/null 2>&1; then
  alias cg="gemini --yolo"
fi

# Atuin searchable shell history (local-only by default; requires bash-preexec in Bash)
if command -v atuin >/dev/null 2>&1 && [[ -z ${_DOTFILES_ATUIN_INIT:-} ]]; then
  for _preexec in \
    /opt/homebrew/etc/profile.d/bash-preexec.sh \
    /opt/homebrew/opt/bash-preexec/etc/profile.d/bash-preexec.sh \
    /usr/local/etc/profile.d/bash-preexec.sh \
    /usr/local/opt/bash-preexec/etc/profile.d/bash-preexec.sh \
    /usr/share/bash-preexec/bash-preexec.sh \
    "$HOME/.bash-preexec.sh"; do
    if [[ -r $_preexec ]]; then
      source "$_preexec"
      break
    fi
  done
  unset _preexec

  if declare -F __bp_install_after_session_init >/dev/null 2>&1 || [[ -n ${bash_preexec_imported:-} ]]; then
    eval "$(atuin init bash)"
    _DOTFILES_ATUIN_INIT=1
  fi
fi

# fnox directory-aware secret loading (no-op outside directories containing fnox.toml)
if command -v fnox >/dev/null 2>&1 && [[ -z ${_DOTFILES_FNOX_INIT:-} ]]; then
  eval "$(fnox activate bash)"
  _DOTFILES_FNOX_INIT=1
fi

# Prefer moor as interactive pager once installed
if command -v moor >/dev/null 2>&1; then
  export PAGER="moor"
  export MANPAGER="moor"
fi

# Navi interactive cheatsheet widget (Ctrl-G)
if command -v navi >/dev/null 2>&1 && [[ -z ${_DOTFILES_NAVI_INIT:-} ]]; then
  eval "$(navi widget bash)"
  _DOTFILES_NAVI_INIT=1
fi

# Fish-style inline abbreviations and high-leverage Readline widgets
# (loaded after fzf/atuin/navi so keybindings compose cleanly)
[[ -r "$HOME/.config/bash/abbr.bash" ]] && source "$HOME/.config/bash/abbr.bash"
[[ -r "$HOME/.config/bash/abbreviations.bash" ]] && source "$HOME/.config/bash/abbreviations.bash"
[[ -r "$HOME/.config/bash/readline.bash" ]] && source "$HOME/.config/bash/readline.bash"

# Sub-millisecond Rust Readline syntax highlighting, ghost autosuggestions,
# and colored Tab completion (silently skipped when not installed, e.g. on NAS).
for _glint_lib in \
  "$HOME/.local/lib/bash/libbash_glint.dylib" \
  "$HOME/.local/lib/bash/libbash_glint.so"; do
  if [[ -r $_glint_lib ]]; then
    enable -f "$_glint_lib" bash_glint 2>/dev/null && bash_glint on
    break
  fi
done
unset _glint_lib

# Modular overlay Bash snippets (conf.d extensions)
for _conf_f in "$HOME/.config/bash/conf.d/"*.bash; do
  [[ -r $_conf_f ]] && source "$_conf_f"
done
unset _conf_f

# Machine-local untracked Bash experiments
[[ -r "$HOME/.bashrc.local" ]] && source "$HOME/.bashrc.local"
