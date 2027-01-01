# High-leverage Readline widgets, inline `tldr`/`man` lookup, `hlp`, and
# live `shortcuts` cheatsheet (ported from nix-config's rc.zsh & lookup.zsh).
# shellcheck shell=bash

if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4))); then
  return 0
fi

_rl_pager() {
  if [[ ! -t 1 ]]; then
    command cat
  elif command -v moor >/dev/null 2>&1; then
    command moor -quit-if-one-screen
  else
    # shellcheck disable=SC2086
    ${PAGER:-less}
  fi
}

# Print a live reference of your personal shortcuts, bookmarks, and Readline keys.
shortcuts() {
  {
    cat <<'EOF'
=== Readline keys ===
  Alt-E        Edit current command line in $EDITOR (returns to prompt)
  Alt-S        Toggle `sudo ` prefix (or recall last command with `sudo `)
  Alt-T        Inline `tldr`/`man` lookup for active command (blank: this sheet)
  Alt-Y        Copy current command line to system clipboard (`clip`)
  Ctrl-Space   Insert literal space without expanding an abbreviation
  Ctrl-G       Navi interactive cheatsheets
  Ctrl-R/T     History / file search (Atuin / fzf)

=== Single-letter actions ===
  e / n        Smart $EDITOR / nvim (opens `.` when bare); `ef` fzf, `er` live rg+fzf
  l / ll / lt  eza listing (`-lh`, `-la`, `--tree`)
  y            Yazi with cd-on-exit
  p            Fuzzy jump into ~/Projects/*, ~/Work/*, ~/.config/mise
  g / j / m    git / jj / mise (expand inline for native Bash completion)
  r / f / b /v rg / fd / bat / moor
  -            `cd -` (bounce to previous directory)
  a/c/d/h/o/t  Kept Omarchy defaults (`c` opencode, `cx` claude, `cy` codex, `ca` agy, `cg` gemini)

=== Bookmarks & navigation ===
  ~dot  ~/.config/mise (and `cdd`)     ~cfg  ~/.config
  ~dl   ~/Downloads                    ~doc  ~/Documents
  ~as   ~/Library/Application Support  ~lib  ~/Library   (macOS)
  Tip:  `~name` expands on Space, Enter (with autocd!), and `/` for Tab completion.
  .. / ... / ....  cd up N-1 levels    gr    cd to git/jj repo root
  cdt   cd into throwaway mktemp dir   mk    mkdir -p && cd

=== Helpers & global pipe suffixes (-g) ===
  ex    Universal archive extractor    cpwd  Copy $PWD to clipboard
  oo    Cross-platform open/xdg-open   hlp   `<cmd> --help` highlighted in moor
  tl    Offline `tldr`                 please / !!   `sudo <last command>`
  C  | clip     L  | moor     J  | jq     G  | rg     W  | wc -l     N  >/dev/null 2>&1
EOF
    if declare -F abbr >/dev/null 2>&1; then
      # shellcheck disable=SC2016
      printf '\n=== Active abbreviations (`abbr`) ===\n'
      abbr --show | sed 's/^/  /'
    fi
  } | _rl_pager
}

# Display `<cmd> [subcommand...] --help` with bat highlighting in moor.
hlp() {
  if (($# == 0)); then
    printf 'usage: hlp <command> [subcommand...]\n' >&2
    return 2
  fi
  if command -v bat >/dev/null 2>&1 && [[ -t 1 ]]; then
    "$@" --help 2>&1 | command bat --language=help --color=always --style=plain | _rl_pager
  else
    "$@" --help 2>&1 | _rl_pager
  fi
}

# Pure extractor: parses a Bash command line and sets `_rl_lookup_reply` to
# `(cmd)` or `(cmd sub)` for the last simple command in `$1`.
_rl_lookup_extract() {
  local src=$1
  _rl_lookup_reply=()

  local -a _abbr_tokens=()
  if declare -F _abbr_tokenize >/dev/null 2>&1; then
    _abbr_tokenize "$src" || true
  else
    read -r -a _abbr_tokens <<<"$src"
  fi
  ((${#_abbr_tokens[@]} > 0)) || return 0

  local state=cmd cmd="" sub="" opts=""
  local skip=0 prefixed=0 seen_arg=0 tok
  local redir_re='^[0-9]*&?(<<-|<<<|<<|<>|<&|<|>>|>&|>)(\||!)?$'
  local assign_re='^[A-Za-z_][A-Za-z0-9_]*(\[.*\])?\+?='
  local sub_re='^[[:alnum:]][[:alnum:]_-]*$'

  for tok in "${_abbr_tokens[@]}"; do
    if ((skip)); then
      skip=0
      continue
    fi
    if [[ $tok =~ $redir_re ]]; then
      skip=1
      continue
    fi

    # shellcheck disable=SC2016
    case $tok in
      ';' | ';;' | ';&' | '&' | '&&' | '||' | '|' | '|&' | '(' | '{' | '$(' | $'\n' | then | else | do | if | elif | while | until | '!')
        state=cmd
        cmd=""
        sub=""
        opts=""
        prefixed=0
        seen_arg=0
        continue
        ;;
    esac

    if [[ $state == cmd ]]; then
      if [[ $tok =~ $assign_re ]]; then
        continue
      fi
      if ((prefixed)) && [[ $tok == -[^-]* ]]; then
        local last_flag=${tok: -1}
        if [[ -n $opts && $opts == *"$last_flag"* ]]; then
          skip=1
        fi
        continue
      fi
      if ((prefixed)) && [[ $tok == --* ]]; then
        continue
      fi
      if [[ $tok != *[\[\]\$\`\"\']* && -n ${ABBR_PREFIXES[$tok]+x} ]]; then
        prefixed=1
        opts=${ABBR_PREFIXES[$tok]}
        continue
      fi
      cmd=${tok##*/}
      cmd=${cmd,,}
      state=arg
    elif ((! seen_arg)); then
      seen_arg=1
      if [[ $tok =~ $sub_re ]]; then
        sub=$tok
      fi
    fi
  done

  # Resolve unexpanded command-position abbreviations (e.g. `gs` -> `git status`).
  if [[ -n $cmd && $cmd != *[\[\]\$\`\"\']* ]] &&
    [[ -n ${_abbr_exp[" $cmd"]+x} && -z ${_abbr_fn[" $cmd"]+x} && -z ${_abbr_re[" $cmd"]+x} ]]; then
    local -a exp_words=()
    read -r -a exp_words <<<"${_abbr_exp[" $cmd"]}"
    if ((${#exp_words[@]} > 0)); then
      cmd=${exp_words[0]##*/}
      cmd=${cmd,,}
      if [[ -z $sub && ${#exp_words[@]} -gt 1 && ${exp_words[1]} =~ $sub_re ]]; then
        sub=${exp_words[1]}
      fi
    fi
  fi

  if [[ -n $cmd && -n $sub ]]; then
    _rl_lookup_reply=("$cmd" "$sub")
  elif [[ -n $cmd ]]; then
    _rl_lookup_reply=("$cmd")
  fi
}

# Read-only lookup: tries offline tldr (subcommand then base command) and falls
# back to man without ever executing the target binary.
_rl_lookup_show() {
  local cmd=${1:-} sub=${2:-}
  if [[ -z $cmd ]]; then
    shortcuts
    return 0
  fi

  local out="" color=never
  [[ -t 1 ]] && color=always

  if command -v tldr >/dev/null 2>&1; then
    if [[ -n $sub ]] && out=$(command tldr --no-auto-update --color="$color" -- "$cmd" "$sub" 2>/dev/null); then
      :
    elif out=$(command tldr --no-auto-update --color="$color" -- "$cmd" 2>/dev/null); then
      :
    else
      out=""
    fi
  fi

  if [[ -n $out ]]; then
    printf '%s\n' "$out" | _rl_pager
    return 0
  fi

  if command man -w "$cmd" >/dev/null 2>&1; then
    command man "$cmd"
    return $?
  fi

  printf "lookup: no tldr or man page for '%s'\n" "$cmd" >&2
  return 1
}

# Alt-E: edit READLINE_LINE in $EDITOR and drop it back onto the prompt without executing.
_rl_edit_command_line() {
  local tmp="" editor="${VISUAL:-${EDITOR:-nvim}}"
  tmp=$(mktemp "${TMPDIR:-/tmp}/bash-cmd.XXXXXX") || return 1
  printf '%s\n' "$READLINE_LINE" >"$tmp"

  if "$editor" "$tmp" </dev/tty >/dev/tty; then
    local edited=""
    edited=$(<"$tmp")
    READLINE_LINE=$edited
    READLINE_POINT=${#READLINE_LINE}
  fi

  rm -f -- "$tmp"
}

# Alt-S: toggle `sudo ` prefix on READLINE_LINE (or recall last command if blank).
_rl_toggle_sudo() {
  local trimmed=${READLINE_LINE#"${READLINE_LINE%%[![:space:]]*}"}
  if [[ -z $trimmed ]]; then
    local last=""
    last=$(fc -ln -1 2>/dev/null) || return 0
    last=${last#"${last%%[![:space:]]*}"}
    last=${last%"${last##*[![:space:]]}"}
    [[ -n $last ]] || return 0
    READLINE_LINE=$last
    READLINE_POINT=${#READLINE_LINE}
  fi

  if [[ $READLINE_LINE == sudo\ * ]]; then
    READLINE_LINE=${READLINE_LINE#sudo }
    if ((READLINE_POINT >= 5)); then
      ((READLINE_POINT -= 5))
    else
      READLINE_POINT=0
    fi
  else
    READLINE_LINE="sudo $READLINE_LINE"
    ((READLINE_POINT += 5))
  fi
}

# Alt-T: inline `tldr`/`man` lookup (or personal shortcuts sheet on an empty prompt)
# without clearing READLINE_LINE.
_rl_tldr_widget() {
  local src=${READLINE_LINE:0:READLINE_POINT}
  if [[ -z ${src//[[:space:]]/} ]]; then
    src=$READLINE_LINE
  fi
  local -a _rl_lookup_reply=()
  _rl_lookup_extract "$src"
  printf '\n' >/dev/tty
  _rl_lookup_show "${_rl_lookup_reply[@]}" </dev/tty >/dev/tty
}

# Alt-Y: copy current command line to system clipboard via `clip`.
_rl_yank_line() {
  [[ -n $READLINE_LINE ]] || return 0
  if declare -F clip >/dev/null 2>&1; then
    printf '%s' "$READLINE_LINE" | clip
  fi
}

if [[ $- == *i* ]]; then
  # Preserve fzf's Alt-C macro (which invokes `\ey` for `yank-pop`) before binding Alt-Y.
  if declare -F __fzf_cd__ >/dev/null 2>&1; then
    bind -m emacs-standard '"\e[993~": yank-pop'
    # shellcheck disable=SC2016
    bind -m emacs-standard '"\ec": " \C-b\C-k \C-u`__fzf_cd__`\e\C-e\e(\C-m\C-y\C-h\e \C-y\e[993~\C-x\C-x\C-d\C-y\e[993~\C-_"'
  fi

  for _rl_km in emacs-standard vi-insert; do
    bind -m "$_rl_km" -x '"\ee":_rl_edit_command_line'
    bind -m "$_rl_km" -x '"\es":_rl_toggle_sudo'
    bind -m "$_rl_km" -x '"\et":_rl_tldr_widget'
    bind -m "$_rl_km" -x '"\ey":_rl_yank_line'
  done
  unset _rl_km
fi
