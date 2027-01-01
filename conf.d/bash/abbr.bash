# Fish-style inline abbreviations for Bash 5 (ported from Zsh abbr.zsh).
# shellcheck shell=bash
#
# A word expands to its definition when Space or Enter follows it, and a
# `~bookmark` also expands when `/` follows it so native Bash Tab completion
# works inside bookmarked paths (`e ~dot/` -> `e ~/.config/mise/`).
# Ctrl-Space inserts a literal space without expanding.
#
# Usage:
#   abbr gs='git status -sb'                 first word of a command
#   abbr -g C='| clip'                       any word (--position anywhere)
#   abbr -g '~dot=~/.config/mise'            bookmark hash (expands on Space/Enter/`/`)
#   abbr -c git co=checkout                  argument of git (--command git)
#   abbr --set-cursor gm='git commit -m "%"' place cursor at %, skip trailing space
#   abbr -f _abbr_sudo_last -- '!!'          function sets REPLY; non-zero leaves word
#   abbr -r '\.\.\.+' -f _abbr_dotdot dotdot regex matches full word, not NAME
#
# Performance: a Space or `/` whose word names no abbreviation takes a single
# associative-array lookup (zero forks, zero subshells). Only candidate hits
# enter the pure-Bash command-position lexer.

if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4))); then
  return 0
fi

# Prefix commands whose following word is still in command position, mapped to
# short option letters that consume a separate argument.
if ! declare -p ABBR_PREFIXES >/dev/null 2>&1; then
  declare -gA ABBR_PREFIXES=(
    [sudo]='CDghpRrTtUu'
    [doas]='Cu'
    [env]='CPSu'
    [exec]='a'
    [nohup]=''
    [time]=''
    [builtin]=''
    [command]=''
  )
fi

if ! declare -p _abbr_exp >/dev/null 2>&1; then
  declare -gA _abbr_exp=()
  declare -gA _abbr_any=()
  declare -gA _abbr_fn=()
  declare -gA _abbr_mark=()
  declare -gA _abbr_re=()
  declare -gA _abbr_hot=()
  declare -gA _abbr_tilde=()
  declare -ga _abbr_res=()
fi

_abbr_usage() {
  cat <<'EOF'
usage: abbr [-a] [options] NAME EXPANSION...
       abbr [-a] [options] NAME=EXPANSION...
       abbr [-a] [options] -f FUNCTION NAME
       abbr -e|--erase [-c COMMAND]... NAME...
       abbr --rename [-c COMMAND] OLD NEW
       abbr [-s|--show] | -l|--list | -q|--query NAME...
options:
  -p, --position command|anywhere   where the word must be (default command)
  -g                                same as --position anywhere
  -c, --command COMMAND             only as an argument of COMMAND; repeatable
  -r, --regex REGEX                 words matching REGEX expand, not NAME
  -f, --function FUNCTION           FUNCTION WORD sets REPLY to the expansion
      --set-cursor[=MARKER]         leave the cursor at MARKER (default %)
EOF
}

# Reject names that cannot be typed as a single safe word or would need
# special associative-array quoting (`[`, `]`, `$`, backtick, quotes).
_abbr_good_name() {
  local name=$1
  [[ -n $name && $name != *[[:space:]\;\|\&\<\>\(\)\`=\'\"\[\]\$]* ]]
}

# Remove the definition stored under key "$scope $name".
_abbr_del() {
  local key=$1
  [[ -n ${_abbr_exp[$key]+x} ]] || return 1

  if [[ -n ${_abbr_re[$key]+x} ]]; then
    local -a next=()
    local item
    for item in "${_abbr_res[@]}"; do
      [[ $item == "$key" ]] || next+=("$item")
    done
    _abbr_res=("${next[@]}")
  else
    local name=${key#* }
    if ((${_abbr_hot[$name]:-0} > 1)); then
      _abbr_hot[$name]=$((_abbr_hot[$name] - 1))
    else
      unset "_abbr_hot[$name]"
    fi
    if [[ $name == ~* ]]; then
      if ((${_abbr_tilde[$name]:-0} > 1)); then
        _abbr_tilde[$name]=$((_abbr_tilde[$name] - 1))
      else
        unset "_abbr_tilde[$name]"
      fi
    fi
  fi

  unset "_abbr_exp[$key]" "_abbr_any[$key]" "_abbr_fn[$key]" "_abbr_mark[$key]" "_abbr_re[$key]"
}

# Store key "$scope $name" with expansion and metadata flags.
_abbr_put() {
  local key=$1 exp=$2 any=$3 fn=$4 mark=$5 re=$6
  _abbr_del "$key" || true

  _abbr_exp[$key]=$exp
  [[ -n $any ]] && _abbr_any[$key]=1
  [[ -n $fn ]] && _abbr_fn[$key]=1
  [[ -n $mark ]] && _abbr_mark[$key]=$mark

  if [[ -n $re ]]; then
    _abbr_re[$key]=$re
    _abbr_res+=("$key")
  else
    local name=${key#* }
    _abbr_hot[$name]=$((${_abbr_hot[$name]:-0} + 1))
    if [[ $name == ~* ]]; then
      _abbr_tilde[$name]=$((${_abbr_tilde[$name]:-0} + 1))
    fi
  fi
}

# Print one key as a reusable `abbr` command.
_abbr_show_key() {
  local key=$1
  local scope=${key%% *}
  local name=${key#* }
  local -a parts=(abbr)

  if [[ -n $scope ]]; then
    parts+=(-c "$scope")
  elif [[ -n ${_abbr_any[$key]+x} ]]; then
    parts+=(-g)
  fi
  [[ -n ${_abbr_mark[$key]+x} ]] && parts+=("--set-cursor=${_abbr_mark[$key]}")
  [[ -n ${_abbr_re[$key]+x} ]] && parts+=(-r "${_abbr_re[$key]}")
  if [[ -n ${_abbr_fn[$key]+x} ]]; then
    parts+=(-f "${_abbr_exp[$key]}" -- "$name")
  else
    parts+=(-- "$name" "${_abbr_exp[$key]}")
  fi

  local out="" part
  for part in "${parts[@]}"; do
    if [[ -n $out ]]; then
      out+=" "
    fi
    if [[ $part == -- || $part == -* || $part =~ ^[A-Za-z0-9._/~:+-]+$ ]]; then
      out+=$part
    else
      printf -v part '%q' "$part"
      out+=$part
    fi
  done
  printf '%s\n' "$out"
}

abbr() {
  local o_erase=0 o_rename=0 o_show=0 o_list=0 o_query=0 o_help=0
  local o_pos="" o_g=0 o_re="" o_fn="" o_mark="" o_mark_set=0
  local -a o_cmds=()

  while (($# > 0)); do
    case $1 in
      -a | --add)
        shift
        ;;
      -p | --position)
        if (($# < 2)); then
          printf 'abbr: %s needs an argument\n' "$1" >&2
          return 2
        fi
        o_pos=$2
        shift 2
        ;;
      --position=*)
        o_pos=${1#--position=}
        shift
        ;;
      -g)
        o_g=1
        shift
        ;;
      -c | --command)
        if (($# < 2)); then
          printf 'abbr: %s needs an argument\n' "$1" >&2
          return 2
        fi
        o_cmds+=("$2")
        shift 2
        ;;
      --command=*)
        o_cmds+=("${1#--command=}")
        shift
        ;;
      -r | --regex)
        if (($# < 2)); then
          printf 'abbr: %s needs an argument\n' "$1" >&2
          return 2
        fi
        o_re=$2
        shift 2
        ;;
      --regex=*)
        o_re=${1#--regex=}
        shift
        ;;
      -f | --function)
        if (($# < 2)); then
          printf 'abbr: %s needs an argument\n' "$1" >&2
          return 2
        fi
        o_fn=$2
        shift 2
        ;;
      --function=*)
        o_fn=${1#--function=}
        shift
        ;;
      --set-cursor)
        o_mark='%'
        o_mark_set=1
        shift
        ;;
      --set-cursor=*)
        o_mark=${1#--set-cursor=}
        o_mark_set=1
        shift
        ;;
      -e | --erase)
        o_erase=1
        shift
        ;;
      --rename)
        o_rename=1
        shift
        ;;
      -s | --show)
        o_show=1
        shift
        ;;
      -l | --list)
        o_list=1
        shift
        ;;
      -q | --query)
        o_query=1
        shift
        ;;
      -h | --help)
        o_help=1
        shift
        ;;
      --)
        shift
        break
        ;;
      -?*)
        printf 'abbr: unknown option: %s\n' "$1" >&2
        return 2
        ;;
      *)
        break
        ;;
    esac
  done

  if ((o_help)); then
    _abbr_usage
    return 0
  fi

  local c
  for c in "${o_cmds[@]}"; do
    if [[ -z $c || $c == *[[:space:]]* ]]; then
      printf 'abbr: invalid command: %s\n' "$c" >&2
      return 2
    fi
  done

  if ((o_list)); then
    local -A seen=()
    local key name
    for key in "${!_abbr_exp[@]}"; do
      name=${key#* }
      seen[$name]=1
    done
    if ((${#seen[@]} > 0)); then
      printf '%s\n' "${!seen[@]}" | LC_ALL=C sort
    fi
    return 0
  fi

  if ((o_query)); then
    local q key
    for q in "$@"; do
      for key in "${!_abbr_exp[@]}"; do
        if [[ ${key#* } == "$q" ]]; then
          return 0
        fi
      done
    done
    return 1
  fi

  if ((o_erase)); then
    if (($# == 0)); then
      printf 'abbr: --erase needs a NAME\n' >&2
      return 2
    fi
    local ret=0 v key found
    for v in "$@"; do
      found=0
      if ((${#o_cmds[@]} > 0)); then
        for c in "${o_cmds[@]}"; do
          if _abbr_del "$c $v"; then
            found=1
          fi
        done
      else
        local -a del_keys=()
        for key in "${!_abbr_exp[@]}"; do
          [[ ${key#* } == "$v" ]] && del_keys+=("$key")
        done
        for key in "${del_keys[@]}"; do
          if _abbr_del "$key"; then
            found=1
          fi
        done
      fi
      if ((! found)); then
        printf 'abbr: no abbreviation named %s\n' "$v" >&2
        ret=1
      fi
    done
    return "$ret"
  fi

  local -a scopes=("${o_cmds[@]}")
  ((${#scopes[@]} > 0)) || scopes=("")

  if ((o_rename)); then
    if (($# != 2)) || ! _abbr_good_name "$2"; then
      printf 'abbr: --rename needs OLD and a valid NEW\n' >&2
      return 2
    fi
    local scope
    for scope in "${scopes[@]}"; do
      if [[ -z ${_abbr_exp["$scope $1"]+x} ]]; then
        printf 'abbr: no abbreviation named %s%s\n' "$1" "${scope:+ for $scope}" >&2
        return 1
      fi
      if [[ -n ${_abbr_exp["$scope $2"]+x} ]]; then
        printf 'abbr: %s%s already exists\n' "$2" "${scope:+ for $scope}" >&2
        return 1
      fi
    done
    local key
    for scope in "${scopes[@]}"; do
      key="$scope $1"
      _abbr_put "$scope $2" "${_abbr_exp[$key]}" "${_abbr_any[$key]-}" \
        "${_abbr_fn[$key]-}" "${_abbr_mark[$key]-}" "${_abbr_re[$key]-}"
      _abbr_del "$key"
    done
    return 0
  fi

  if ((o_show || $# == 0)); then
    local -a sorted_keys=()
    local key
    if ((${#_abbr_exp[@]} > 0)); then
      mapfile -t sorted_keys < <(printf '%s\n' "${!_abbr_exp[@]}" | LC_ALL=C sort)
    fi
    for key in "${sorted_keys[@]}"; do
      [[ -n ${_abbr_re[$key]+x} ]] || _abbr_show_key "$key"
    done
    for key in "${_abbr_res[@]}"; do
      _abbr_show_key "$key"
    done
    return 0
  fi

  local any=""
  if [[ -n $o_pos ]]; then
    case $o_pos in
      command) ;;
      anywhere) any=1 ;;
      *)
        printf 'abbr: --position must be command or anywhere\n' >&2
        return 2
        ;;
    esac
    if ((${#o_cmds[@]} > 0)) && [[ -z $any ]]; then
      printf 'abbr: --command abbreviations expand in argument position\n' >&2
      return 2
    fi
  fi
  ((o_g)) && any=1

  if ((o_mark_set)) && [[ -z $o_mark ]]; then
    printf 'abbr: --set-cursor marker is empty\n' >&2
    return 2
  fi

  if [[ -n $o_re ]]; then
    [[ "" =~ $o_re ]]
    if (($? == 2)); then
      printf 'abbr: invalid regex: %s\n' "$o_re" >&2
      return 2
    fi
  fi

  local -a names=() exps=()
  local v
  if [[ -n $o_fn ]]; then
    if (($# != 1)); then
      printf 'abbr: --function takes only a NAME\n' >&2
      return 2
    fi
    names=("$1")
    exps=("$o_fn")
  elif [[ $1 == *=* ]]; then
    for v in "$@"; do
      if [[ $v != ?*=?* ]]; then
        printf 'abbr: expected NAME=EXPANSION: %s\n' "$v" >&2
        return 2
      fi
      names+=("${v%%=*}")
      exps+=("${v#*=}")
    done
  else
    if (($# < 2)); then
      printf 'abbr: %s needs an expansion\n' "$1" >&2
      return 2
    fi
    names=("$1")
    shift
    exps=("$*")
  fi

  for v in "${names[@]}"; do
    if ! _abbr_good_name "$v"; then
      printf 'abbr: invalid name: %s\n' "$v" >&2
      return 2
    fi
  done

  local i scope
  for ((i = 0; i < ${#names[@]}; i++)); do
    for scope in "${scopes[@]}"; do
      _abbr_put "$scope ${names[i]}" "${exps[i]}" "${any:-$scope}" "$o_fn" "$o_mark" "$o_re"
    done
  done
}

# Pure-Bash tokenizer for command-position analysis (zero forks).
# Populates `_abbr_tokens`; returns 1 if the prefix ends inside an unclosed
# quote, comment, arithmetic expansion, or trailing backslash escape.
_abbr_tokenize() {
  local src=$1
  local len=${#src} i=0 ch ch2 tok=""
  _abbr_tokens=()

  while ((i < len)); do
    ch=${src:i:1}

    # Skip spaces and tabs; preserve newlines as command separators.
    if [[ $ch == ' ' || $ch == $'\t' ]]; then
      ((i++))
      continue
    fi
    if [[ $ch == $'\n' ]]; then
      _abbr_tokens+=($'\n')
      ((i++))
      continue
    fi

    # Unquoted comment to end of line.
    if [[ $ch == '#' ]]; then
      while ((i < len)) && [[ ${src:i:1} != $'\n' ]]; do
        ((i++))
      done
      if ((i >= len)); then
        return 1
      fi
      continue
    fi

    # Command substitution `$(` vs arithmetic `$((`.
    # shellcheck disable=SC2016
    if [[ $ch == '$' && ${src:i:2} == '$(' ]]; then
      if [[ ${src:i:3} == '$((' ]]; then
        _abbr_tokens+=('$((')
        ((i += 3))
      else
        _abbr_tokens+=('$(')
        ((i += 2))
      fi
      continue
    fi

    # Multi-character and single-character shell operators / redirections.
    ch2=${src:i:2}
    case ${src:i:3} in
      '<<-' | '<<<')
        _abbr_tokens+=("${src:i:3}")
        ((i += 3))
        continue
        ;;
    esac
    case $ch2 in
      '&&' | '||' | ';;' | ';&' | '|&' | '<<' | '>>' | '<&' | '>&' | '<>' | '>|')
        _abbr_tokens+=("$ch2")
        ((i += 2))
        continue
        ;;
    esac
    case $ch in
      ';' | '|' | '&' | '<' | '>' | '(' | ')')
        _abbr_tokens+=("$ch")
        ((i++))
        continue
        ;;
    esac

    # Word token (may include quoted pieces and backslash escapes).
    tok=""
    while ((i < len)); do
      ch=${src:i:1}
      case $ch in
        ' ' | $'\t' | $'\n' | ';' | '|' | '&' | '<' | '>' | '(' | ')')
          break
          ;;
        \\)
          if ((i + 1 >= len)); then
            return 1
          fi
          tok+=${src:i:2}
          ((i += 2))
          ;;
        "'")
          tok+="'"
          ((i++))
          while ((i < len)) && [[ ${src:i:1} != "'" ]]; do
            tok+=${src:i:1}
            ((i++))
          done
          if ((i >= len)); then
            return 1
          fi
          tok+="'"
          ((i++))
          ;;
        '"')
          tok+='"'
          ((i++))
          while ((i < len)) && [[ ${src:i:1} != '"' ]]; do
            if [[ ${src:i:1} == \\ ]] && ((i + 1 < len)); then
              tok+=${src:i:2}
              ((i += 2))
            else
              tok+=${src:i:1}
              ((i++))
            fi
          done
          if ((i >= len)); then
            return 1
          fi
          tok+='"'
          ((i++))
          ;;
        *)
          tok+=$ch
          ((i++))
          ;;
      esac
    done

    # Keep numeric fd redirections like `2>` attached as a single redirection token.
    if [[ $tok =~ ^[0-9]+$ ]] && ((i < len)) && [[ ${src:i:1} == '<' || ${src:i:1} == '>' ]]; then
      local redir_op=${src:i:1}
      case ${src:i:3} in
        '<<-' | '<<<')
          redir_op=${src:i:3}
          ((i += 3))
          ;;
        *)
          case ${src:i:2} in
            '<<' | '>>' | '<&' | '>&' | '<>' | '>|')
              redir_op=${src:i:2}
              ((i += 2))
              ;;
            *)
              ((i++))
              ;;
          esac
          ;;
      esac
      _abbr_tokens+=("$tok$redir_op")
    else
      _abbr_tokens+=("$tok")
    fi
  done

  return 0
}

# Determine whether `$2` at the end of `$1` is expandable.
# Sets REPLY='' in command position, REPLY=<cmd> in argument position, or
# returns 1 when inside quotes, comments, redirections, case/for heads, etc.
_abbr_where() {
  local prefix=$1 word=$2
  local -a _abbr_tokens=()
  if ! _abbr_tokenize "$prefix"; then
    return 1
  fi

  local n=${#_abbr_tokens[@]}
  ((n > 0)) || return 1
  [[ ${_abbr_tokens[n - 1]} == "$word" ]] || return 1

  local state=cmd cmd="" opts="" cases=""
  local skip=0 prefixed=0 i=0 tok
  local redir_re='^[0-9]*&?(<<-|<<<|<<|<>|<&|<|>>|>&|>)(\||!)?$'
  local assign_re='^[A-Za-z_][A-Za-z0-9_]*(\[.*\])?\+?='

  while ((i < n - 1)); do
    tok=${_abbr_tokens[i]}
    ((i++))

    if ((skip)); then
      skip=0
      continue
    fi
    if [[ $tok =~ $redir_re ]]; then
      skip=1
      continue
    fi

    case $state in
      head)
        [[ $tok == 'do' || $tok == '{' || $tok == ')' ]] && state=cmd
        continue
        ;;
      word)
        if [[ $tok == 'in' ]]; then
          cases="c$cases"
          state=pat
        fi
        continue
        ;;
      pat)
        if [[ $tok == 'esac' ]]; then
          cases=${cases#c}
          state=arg
          cmd=$tok
        elif [[ $tok == ')' || $tok == *')' ]]; then
          state=cmd
        fi
        continue
        ;;
      arith)
        [[ $tok == '))' ]] && state=arg
        continue
        ;;
    esac

    # shellcheck disable=SC2016
    case $tok in
      ';;' | ';&')
        if [[ -n $cases ]]; then
          state=pat
        else
          state=cmd
        fi
        prefixed=0
        continue
        ;;
      ';' | '&' | '&&' | '||' | '|' | '|&' | $'\n' | '$(')
        state=cmd
        cmd=""
        prefixed=0
        continue
        ;;
      '$((')
        state=arith
        continue
        ;;
      'esac')
        cases=${cases#c}
        ;;
    esac

    if [[ $state == arg ]]; then
      if [[ $tok == '{' ]]; then
        state=cmd
        cmd=""
        prefixed=0
      fi
      continue
    fi

    case $tok in
      '!' | '{' | '(' | then | else | do | if | elif | while | until | coproc)
        continue
        ;;
      for | select)
        state='head'
        continue
        ;;
      case)
        state=word
        continue
        ;;
    esac

    if [[ $tok =~ $assign_re ]]; then
      continue
    fi

    if ((prefixed)) && [[ $tok == -[^-]* ]]; then
      local last_flag=${tok: -1}
      if [[ -n $opts && $opts == *"$last_flag"* ]]; then
        skip=1
      fi
    elif [[ $tok != *[\[\]\$\`\"\']* && -n ${ABBR_PREFIXES[$tok]+x} ]]; then
      prefixed=1
      opts=${ABBR_PREFIXES[$tok]}
    elif ((! prefixed)) || [[ $tok != --* ]]; then
      state=arg
      cmd=$tok
    fi
  done

  ((! skip)) || return 1
  case $state in
    cmd)
      REPLY=""
      return 0
      ;;
    arg)
      REPLY=$cmd
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

# Core expansion engine operating on READLINE_LINE / READLINE_POINT.
# Optional mode `$1`: "tilde" restricts lookup to `~bookmark` keys (for `/`).
# Returns: 0 = expanded normally, 2 = expanded & placed cursor at marker,
#          1 = no expansion performed.
_abbr_expand() {
  local mode=${1:-}
  local lbuf=${READLINE_LINE:0:READLINE_POINT}
  local rbuf=${READLINE_LINE:READLINE_POINT}

  # Only expand at end of a word (empty right buffer or followed by delimiter).
  if [[ -n $rbuf && $rbuf != [[:space:]\;\|\&\<\>\)]* ]]; then
    return 1
  fi

  local word=${lbuf##*[[:space:]\;\|\&\<\>\(\)\`]}
  [[ -n $word ]] || return 1

  # Reject subscript-unsafe tokens before any associative lookup.
  if [[ $word == *[\[\]\$\`\"\']* ]]; then
    return 1
  fi

  local -a hits=()
  local key=""
  if [[ $mode == tilde ]]; then
    [[ $word == ~* && -n ${_abbr_tilde[$word]+x} ]] || return 1
  else
    local hot=${_abbr_hot[$word]+x}
    if ((${#_abbr_res[@]} > 0)); then
      local pat
      for key in "${_abbr_res[@]}"; do
        pat="^(${_abbr_re[$key]})$"
        if [[ $word =~ $pat ]]; then
          hits+=("$key")
        fi
      done
    fi
    if [[ -z $hot ]] && ((${#hits[@]} == 0)); then
      return 1
    fi
  fi

  local REPLY=""
  _abbr_where "$lbuf" "$word" || return 1
  local cmd=$REPLY

  key=""
  if [[ -n $cmd && $cmd != *[\[\]\$\`\"\']* ]] &&
    [[ -n ${_abbr_exp["$cmd $word"]+x} && -z ${_abbr_re["$cmd $word"]+x} ]]; then
    key="$cmd $word"
  elif [[ -n ${_abbr_exp[" $word"]+x} && -z ${_abbr_re[" $word"]+x} ]] &&
    [[ -z $cmd || -n ${_abbr_any[" $word"]+x} ]]; then
    key=" $word"
  elif ((${#hits[@]} > 0)); then
    local i cand scope
    for ((i = ${#hits[@]} - 1; i >= 0; i--)); do
      cand=${hits[i]}
      scope=${cand%% *}
      if [[ ($scope == "$cmd" && -n $scope) || (-z $scope && (-z $cmd || -n ${_abbr_any[$cand]+x})) ]]; then
        key=$cand
        break
      fi
    done
  fi
  [[ -n $key ]] || return 1

  local exp=${_abbr_exp[$key]}
  if [[ -n ${_abbr_fn[$key]+x} ]]; then
    REPLY=""
    "$exp" "$word" || return 1
    exp=$REPLY
  fi

  local head=${lbuf:0:${#lbuf}-${#word}}
  local mark=${_abbr_mark[$key]-}
  if [[ -n $mark && $exp == *"$mark"* ]]; then
    local before=${exp%%"$mark"*}
    local after=${exp#*"$mark"}
    READLINE_LINE="${head}${before}${after}${rbuf}"
    READLINE_POINT=$((${#head} + ${#before}))
    return 2
  fi

  READLINE_LINE="${head}${exp}${rbuf}"
  READLINE_POINT=$((${#head} + ${#exp}))
  return 0
}

_abbr_expand_space() {
  _abbr_expand
  local rc=$?
  if ((rc != 2)); then
    READLINE_LINE="${READLINE_LINE:0:READLINE_POINT} ${READLINE_LINE:READLINE_POINT}"
    ((READLINE_POINT += 1))
  fi
}

_abbr_expand_slash() {
  [[ $READLINE_LINE == *~* ]] && _abbr_expand tilde
  READLINE_LINE="${READLINE_LINE:0:READLINE_POINT}/${READLINE_LINE:READLINE_POINT}"
  ((READLINE_POINT += 1))
}

_abbr_expand_accept() {
  _abbr_expand || true
}

_abbr_insert_space() {
  READLINE_LINE="${READLINE_LINE:0:READLINE_POINT} ${READLINE_LINE:READLINE_POINT}"
  ((READLINE_POINT += 1))
}

if [[ $- == *i* ]]; then
  for _abbr_km in emacs-standard vi-insert; do
    bind -m "$_abbr_km" -x '" ":_abbr_expand_space'
    bind -m "$_abbr_km" -x '"/":_abbr_expand_slash'
    bind -m "$_abbr_km" -x '"\C-@":_abbr_insert_space'
    bind -m "$_abbr_km" -x '"\e[991~":_abbr_expand_accept'
    bind -m "$_abbr_km" '"\e[992~": accept-line'
    bind -m "$_abbr_km" '"\C-m": "\e[991~\e[992~"'
    bind -m "$_abbr_km" '"\C-j": "\e[991~\e[992~"'
  done
  unset _abbr_km
fi
