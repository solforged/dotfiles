#!/usr/bin/env bash
# Behavioral tests for conf.d/git/hooks/check-commit-msg (wrapping & style checks).
# shellcheck shell=bash

set -uo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
hook="$script_dir/check-commit-msg"

pass=0
fail=0

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/check-commit-msg-test.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

assert_eq() {
  local label=$1 got=$2 want=$3
  if [[ "$got" == "$want" ]]; then
    ((pass++))
  else
    printf 'FAIL: %s\n--- got ---\n%s\n--- want ---\n%s\n' "$label" "$got" "$want" >&2
    ((fail++))
  fi
}

assert_contains() {
  local label=$1 haystack=$2 needle=$3
  if [[ "$haystack" == *"$needle"* ]]; then
    ((pass++))
  else
    printf 'FAIL: %s\n  missing: <%s>\n  in:      <%s>\n' "$label" "$needle" "$haystack" >&2
    ((fail++))
  fi
}

assert_not_contains() {
  local label=$1 haystack=$2 needle=$3
  if [[ "$haystack" != *"$needle"* ]]; then
    ((pass++))
  else
    printf 'FAIL: %s\n  unexpected: <%s>\n  in:         <%s>\n' "$label" "$needle" "$haystack" >&2
    ((fail++))
  fi
}

run_hook() {
  local file=$1
  shift
  env "$@" bash "$hook" "$file" 2>&1
}

# 1. Wraps unwrapped LLM prose paragraphs (like T3 Code JSON output) to <= 72 chars with zero warnings
f="$tmp_dir/unwrapped.txt"
cat <<'EOF' >"$f"
Add T3 Code settings dotfile merges

Ship default settings.json and client-settings.json for ~/.t3/userdata with merge=true so bootstrap can apply preferences without wiping local timestamps, migration state, or keys like voiceMicrophones.

Wire both files through mise.t3code.toml dotfiles (0600) and document the module in README alongside other partial-merge configs.
EOF

out="$(run_hook "$f")"
assert_eq "unwrapped prose produces no warnings after wrap" "$out" ""
assert_eq "unwrapped prose wrapped cleanly at 72 cols" "$(cat "$f")" "$(
  cat <<'EOF'
Add T3 Code settings dotfile merges

Ship default settings.json and client-settings.json for ~/.t3/userdata
with merge=true so bootstrap can apply preferences without wiping local
timestamps, migration state, or keys like voiceMicrophones.

Wire both files through mise.t3code.toml dotfiles (0600) and document
the module in README alongside other partial-merge configs.
EOF
)"

# 2. Already-wrapped prose with intentional short lines is preserved verbatim
f="$tmp_dir/already-wrapped.txt"
orig="$(
  cat <<'EOF'
Tighten SSH host matching

Keep short line one
and short line two untouched.
EOF
)"
printf '%s\n' "$orig" >"$f"
out="$(run_hook "$f")"
assert_eq "already-wrapped produces no warnings" "$out" ""
assert_eq "already-wrapped stays byte-identical" "$(cat "$f")" "$orig"

# 3. Preserves code fences, indented blocks, URLs, trailers, comments, and scissors diff
f="$tmp_dir/protected.txt"
cat <<'EOF' >"$f"
Preserve special commit message blocks

This prose line is intentionally much longer than seventy-two characters so the hook wraps it cleanly while leaving everything below intact.

```bash
echo "this fenced code line is deliberately way longer than seventy-two characters and must never be wrapped"
```

  indented_command --flag-one --flag-two --flag-three --flag-four --flag-five --flag-six

https://example.com/some/very/long/url/that/exceeds/seventy/two/characters/and/must/not/break

Signed-off-by: Example User With A Very Long Name <example.user.with.long.name@example.com>
# Please enter the commit message for your changes.
# ------------------------ >8 ------------------------
# Do not modify or remove the line above.
+this verbose diff line is deliberately way longer than seventy-two characters and must remain verbatim
EOF

out="$(run_hook "$f")"
assert_not_contains "protected blocks produce no line-length warnings" "$out" "exceed 72 chars"
assert_eq "protected blocks preserved verbatim while prose wrapped" "$(cat "$f")" "$(
  cat <<'EOF'
Preserve special commit message blocks

This prose line is intentionally much longer than seventy-two characters
so the hook wraps it cleanly while leaving everything below intact.

```bash
echo "this fenced code line is deliberately way longer than seventy-two characters and must never be wrapped"
```

  indented_command --flag-one --flag-two --flag-three --flag-four --flag-five --flag-six

https://example.com/some/very/long/url/that/exceeds/seventy/two/characters/and/must/not/break

Signed-off-by: Example User With A Very Long Name <example.user.with.long.name@example.com>
# Please enter the commit message for your changes.
# ------------------------ >8 ------------------------
# Do not modify or remove the line above.
+this verbose diff line is deliberately way longer than seventy-two characters and must remain verbatim
EOF
)"

# 4. Bullet list items wrap with hanging indent without joining neighbors
f="$tmp_dir/bullets.txt"
cat <<'EOF' >"$f"
Wrap long bullet items cleanly

- First bullet item is deliberately longer than seventy-two characters to verify hanging indentation works properly.
- Second short bullet stays on one line.
EOF

out="$(run_hook "$f")"
assert_eq "wrapped bullet items produce no warnings" "$out" ""
assert_eq "wrapped bullet items use hanging indent" "$(cat "$f")" "$(
  cat <<'EOF'
Wrap long bullet items cleanly

- First bullet item is deliberately longer than seventy-two characters
  to verify hanging indentation works properly.
- Second short bullet stays on one line.
EOF
)"

# 5. GIT_COMMIT_WRAP_SKIP=1 disables wrapping while keeping style warnings active
f="$tmp_dir/skip-wrap.txt"
long_body="This single body line is deliberately longer than seventy-two characters and must remain untouched when wrap is skipped."
printf 'Keep long line when wrap skipped\n\n%s\n' "$long_body" >"$f"
out="$(run_hook "$f" GIT_COMMIT_WRAP_SKIP=1)"
assert_contains "wrap skip still warns on long body" "$out" "1 body line(s) exceed 72 chars"
assert_eq "wrap skip leaves file unmodified" "$(cat "$f")" "$(printf 'Keep long line when wrap skipped\n\n%s' "$long_body")"

# 6. Merge commits are skipped completely (neither wrapped nor warned)
f="$tmp_dir/merge.txt"
merge_msg="$(printf "Merge branch 'feature' into main\n\n%s" "$long_body")"
printf '%s\n' "$merge_msg" >"$f"
out="$(run_hook "$f")"
assert_eq "merge commit produces no warnings" "$out" ""
assert_eq "merge commit stays unmodified" "$(cat "$f")" "$merge_msg"

# 7. Subject line is never wrapped even if > 50 chars, and still warns
f="$tmp_dir/long-subject.txt"
subj="Add non-destructive T3 Code settings dotfile merges"
printf '%s\n' "$subj" >"$f"
out="$(run_hook "$f")"
assert_contains "51-char subject still warns" "$out" "Title is 51 chars"
assert_eq "subject line is not wrapped" "$(cat "$f")" "$subj"

# 8. Multi-line paragraph where one line spilled over 72 chars reflows cleanly without orphans
f="$tmp_dir/reflow.txt"
cat <<'EOF' >"$f"
Reflow edited commit paragraphs cleanly

Add an extra phrase to an already-wrapped line so this first line spills past seventy-two columns
while the second line stays short.
EOF
out="$(run_hook "$f")"
assert_eq "reflowed paragraph produces no warnings" "$out" ""
assert_eq "reflowed paragraph avoids orphan words" "$(cat "$f")" "$(
  cat <<'EOF'
Reflow edited commit paragraphs cleanly

Add an extra phrase to an already-wrapped line so this first line spills
past seventy-two columns while the second line stays short.
EOF
)"

# 9. Running hook a second time is a no-op (idempotent)
before="$(cat "$f")"
out="$(run_hook "$f")"
assert_eq "second run produces no warnings" "$out" ""
assert_eq "second run leaves wrapped file byte-identical" "$(cat "$f")" "$before"

printf 'check-commit-msg.test.bash: %d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
