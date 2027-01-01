#!/usr/bin/env bash
# Behavioral tests and keystroke-latency benchmark for abbr.bash,
# abbreviations.bash, and readline.bash.
# shellcheck shell=bash

set -uo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

source "$script_dir/abbr.bash"
source "$script_dir/abbreviations.bash"
source "$script_dir/readline.bash"

pass=0
fail=0

assert_eq() {
  local label=$1 got=$2 want=$3
  if [[ $got == "$want" ]]; then
    ((pass++))
  else
    printf 'FAIL: %s\n  got:  <%s>\n  want: <%s>\n' "$label" "$got" "$want" >&2
    ((fail++))
  fi
}

assert_status() {
  local label=$1 got=$2 want=$3
  if ((got == want)); then
    ((pass++))
  else
    printf 'FAIL: %s (exit %d, want %d)\n' "$label" "$got" "$want" >&2
    ((fail++))
  fi
}

# Helpers that simulate Space, Enter, and `/` keystrokes on READLINE_LINE/POINT.
sim_space() {
  READLINE_LINE=$1
  READLINE_POINT=${2:-${#1}}
  _abbr_expand_space
}

sim_accept() {
  READLINE_LINE=$1
  READLINE_POINT=${2:-${#1}}
  _abbr_expand_accept
}

sim_slash() {
  READLINE_LINE=$1
  READLINE_POINT=${2:-${#1}}
  _abbr_expand_slash
}

# --- Command-position expansions ---
sim_space "gs"
assert_eq "command position gs + space" "$READLINE_LINE" "git status -sb "
assert_eq "command position gs point" "$READLINE_POINT" "15"

sim_accept "gs"
assert_eq "command position gs + enter" "$READLINE_LINE" "git status -sb"

sim_space "echo hi && gs"
assert_eq "after && separator" "$READLINE_LINE" "echo hi && git status -sb "

sim_space "FOO=1 BAR=2 gs"
assert_eq "after env assignments" "$READLINE_LINE" "FOO=1 BAR=2 git status -sb "

sim_space "sudo -u root gs"
assert_eq "after prefix cmd with option arg" "$READLINE_LINE" "sudo -u root git status -sb "

sim_space "echo \$(gs"
assert_eq "inside command substitution" "$READLINE_LINE" "echo \$(git status -sb "

sim_space "echo gs"
assert_eq "argument position does not expand cmd-only" "$READLINE_LINE" "echo gs "

sim_space "cat > gs"
assert_eq "redirection target does not expand" "$READLINE_LINE" "cat > gs "

sim_space "cat 2>gs"
assert_eq "fd redirection target does not expand" "$READLINE_LINE" "cat 2>gs "

sim_space 'echo "hello gs'
assert_eq "unclosed double quote does not expand" "$READLINE_LINE" 'echo "hello gs '

sim_space "echo 'hello ~dot"
assert_eq "unclosed single quote does not expand" "$READLINE_LINE" "echo 'hello ~dot "

sim_space "# gs"
assert_eq "comment does not expand" "$READLINE_LINE" "# gs "

# Subscript-injection safety check: must never execute or error.
sentinel="${TMPDIR:-/tmp}/abbr-inject-$$"
rm -f -- "$sentinel"
sim_space "echo arr[\$(touch $sentinel)]"
assert_eq "subscript-unsafe token does not execute" "$([[ -e $sentinel ]] && echo bad || echo ok)" "ok"

# --- Global (-g) and command-scoped (-c) ---
sim_space "echo hi C"
assert_eq "global pipe suffix C" "$READLINE_LINE" "echo hi | clip "

sim_space "cat data.json J"
assert_eq "global pipe suffix J" "$READLINE_LINE" "cat data.json | jq "

abbr -c git co=checkout
sim_space "git co"
assert_eq "command-scoped git co" "$READLINE_LINE" "git checkout "
sim_space "echo co"
assert_eq "command-scoped git co ignores echo" "$READLINE_LINE" "echo co "
abbr -e -c git co

# --- Bookmark hashes (`~name`) + `/` trigger ---
sim_accept "~dot"
# shellcheck disable=SC2088
assert_eq "bare ~dot + enter" "$READLINE_LINE" "~/.config/mise"

sim_slash "e ~dot"
# shellcheck disable=SC2088
assert_eq "e ~dot + slash expands for Tab completion" "$READLINE_LINE" "e ~/.config/mise/"
assert_eq "e ~dot + slash cursor at end" "$READLINE_POINT" "17"

sim_slash "e ~"
assert_eq "plain ~ + slash untouched" "$READLINE_LINE" "e ~/"

sim_slash 'echo "~dot'
assert_eq "quoted ~dot + slash untouched" "$READLINE_LINE" 'echo "~dot/'

sim_slash "e ~dotfoo" 6
assert_eq "mid-word ~dot + slash untouched" "$READLINE_LINE" "e ~dot/foo"

# --- Cursor placement (`--set-cursor`) ---
sim_space "gm"
assert_eq "gm expands without trailing space" "$READLINE_LINE" 'git commit -m ""'
assert_eq "gm places cursor inside quotes" "$READLINE_POINT" "15"

sim_space "jd"
assert_eq "jd expands without trailing space" "$READLINE_LINE" 'jj describe -m ""'
assert_eq "jd places cursor inside quotes" "$READLINE_POINT" "16"

# --- Regex, `-`, and function abbreviations ---
sim_accept ".."
assert_eq ".. expands to cd .." "$READLINE_LINE" "cd .."

sim_accept "...."
assert_eq ".... expands to cd ../../.." "$READLINE_LINE" "cd ../../.."

sim_space "ls .."
assert_eq "ls .. untouched in arg position" "$READLINE_LINE" "ls .. "

sim_slash ".."
assert_eq ".. + slash untouched (for ../path)" "$READLINE_LINE" "../"

sim_accept "-"
assert_eq "single dash expands to cd -" "$READLINE_LINE" "cd -"

# Mock fc to verify `please` and `!!` without relying on interactive history.
# shellcheck disable=SC2329
fc() { printf '  %s\n' "$_mock_last_cmd"; }
_mock_last_cmd="pacman -Syu"
sim_accept "please"
assert_eq "please prepends sudo" "$READLINE_LINE" "sudo pacman -Syu"

sim_accept "!!"
assert_eq "!! prepends sudo" "$READLINE_LINE" "sudo pacman -Syu"

_mock_last_cmd="sudo pacman -Syu"
sim_accept "please"
assert_eq "please avoids double sudo" "$READLINE_LINE" "sudo pacman -Syu"
unset -f fc

# --- Management CLI (--query, --rename, --erase, validation) ---
abbr -g -- '~tmp_test=/tmp'
abbr -q '~tmp_test'
assert_status "abbr -q finds registered bookmark" "$?" 0

abbr --rename '~tmp_test' '~tmp_renamed'
sim_slash "ls ~tmp_renamed"
assert_eq "renamed bookmark expands on slash" "$READLINE_LINE" "ls /tmp/"

abbr -e '~tmp_renamed'
abbr -q '~tmp_renamed'
assert_status "abbr -q returns 1 after erase" "$?" 1
sim_slash "ls ~tmp_renamed"
assert_eq "erased bookmark no longer expands on slash" "$READLINE_LINE" "ls ~tmp_renamed/"

abbr -r '[unclosed' -f _abbr_dotdot badre 2>/dev/null
assert_status "invalid regex rejected with exit 2" "$?" 2

# --- Readline widget pure cores (Alt-S, Alt-T extractor) ---
READLINE_LINE="systemctl restart foo"
READLINE_POINT=10
_rl_toggle_sudo
assert_eq "Alt-S prepends sudo" "$READLINE_LINE" "sudo systemctl restart foo"
assert_eq "Alt-S shifts point +5" "$READLINE_POINT" "15"

_rl_toggle_sudo
assert_eq "Alt-S strips sudo" "$READLINE_LINE" "systemctl restart foo"
assert_eq "Alt-S shifts point -5" "$READLINE_POINT" "10"

_rl_lookup_reply=()
_rl_lookup_extract "sudo -u root git commit -m hi"
assert_eq "Alt-T extracts cmd+sub after sudo" "${_rl_lookup_reply[*]}" "git commit"

_rl_lookup_reply=()
_rl_lookup_extract "echo hi | rg foo"
assert_eq "Alt-T extracts last pipeline cmd" "${_rl_lookup_reply[*]}" "rg foo"

_rl_lookup_reply=()
_rl_lookup_extract "gs"
assert_eq "Alt-T resolves unexpanded abbr gs" "${_rl_lookup_reply[*]}" "git status"

_rl_lookup_reply=()
_rl_lookup_extract "   "
assert_eq "Alt-T blank line returns empty reply" "${#_rl_lookup_reply[@]}" "0"

# --- Fast-path keystroke-latency benchmark ---
_bench_us() {
  local fn=$1 line=$2 iters=$3
  local start end i
  start=$EPOCHREALTIME
  for ((i = 0; i < iters; i++)); do
    READLINE_LINE=$line
    READLINE_POINT=${#line}
    "$fn"
  done
  end=$EPOCHREALTIME
  awk -v s="$start" -v e="$end" -v n="$iters" 'BEGIN { printf "%.1f", ((e - s) * 1000000) / n }'
}

iters=500
space_miss_us=$(_bench_us _abbr_expand_space "echo hello world normalword" "$iters")
slash_miss_us=$(_bench_us _abbr_expand_slash "cd /usr/local/share/doc" "$iters")
space_hit_us=$(_bench_us _abbr_expand_space "sudo -u root gs" "$iters")

printf 'abbr.test.bash: %d passed, %d failed | bench (%d iters): space-miss=%sus slash-miss=%sus space-hit=%sus\n' \
  "$pass" "$fail" "$iters" "$space_miss_us" "$slash_miss_us" "$space_hit_us"

# Guard against accidental subshell/fork regressions on fast-path misses (< 2ms/key).
if ! awk -v sm="$space_miss_us" -v sl="$slash_miss_us" 'BEGIN { exit !(sm < 2000 && sl < 2000) }'; then
  printf 'FAIL: fast-path latency exceeded 2000us/key (space-miss=%sus, slash-miss=%sus)\n' \
    "$space_miss_us" "$slash_miss_us" >&2
  ((fail++))
fi

((fail == 0))
