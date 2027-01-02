#!/usr/bin/env bash
# Enforce a low-friction, linear-history GitHub baseline across one or more repositories:
#   - Default-branch Ruleset ("main-guardrails"):
#       * Block branch deletion
#       * Block force-pushes / non-fast-forward rewrites
#       * Require linear history (no merge commits)
#       * Optional --require-pr to require pull requests before merging
#       * Allows direct fast-forward pushes to main by default
#   - Repository merge settings:
#       * Rebase merge only (allow_merge_commit=false, allow_squash_merge=false, allow_rebase_merge=true)
#       * Auto-delete head branches on PR merge (delete_branch_on_merge=true)
#   - Security settings (when supported by repo visibility/plan):
#       * Enable secret scanning and push protection
#
# Usage:
#   mise run gh:enforce-repo [--dry-run] [--require-pr] [--all | <owner/repo> ...]

set -euo pipefail

dry_run=0
require_pr=0
all_repos=0
repos=()

while (($# > 0)); do
  case "$1" in
    -n | --dry-run)
      dry_run=1
      shift
      ;;
    --require-pr)
      require_pr=1
      shift
      ;;
    --all)
      all_repos=1
      shift
      ;;
    -h | --help)
      sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*)
      printf 'gh-enforce-repo: unknown option: %s\n' "$1" >&2
      exit 2
      ;;
    *)
      repos+=("$1")
      shift
      ;;
  esac
done

if ! command -v gh >/dev/null 2>&1; then
  printf 'gh-enforce-repo: gh CLI not found\n' >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  printf 'gh-enforce-repo: jq not found\n' >&2
  exit 1
fi

if ! GH_PAGER="" gh auth status >/dev/null 2>&1; then
  printf 'gh-enforce-repo: gh is not authenticated (run "gh auth login")\n' >&2
  exit 1
fi

if ((all_repos == 1 && ${#repos[@]} > 0)); then
  printf 'gh-enforce-repo: pass either --all or explicit <owner/repo> arguments, not both\n' >&2
  exit 2
fi

if ((all_repos == 1)); then
  while IFS= read -r slug; do
    [[ -n "$slug" ]] && repos+=("$slug")
  done < <(
    GH_PAGER="" gh repo list --source --no-archived --limit 200 --json nameWithOwner --jq '.[].nameWithOwner'
  )
elif ((${#repos[@]} == 0)); then
  current_repo="$(GH_PAGER="" gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  if [[ -z "$current_repo" ]]; then
    printf 'gh-enforce-repo: not inside a GitHub repo; pass <owner/repo> or --all\n' >&2
    exit 2
  fi
  repos+=("$current_repo")
fi

ruleset_name="main-guardrails"

build_ruleset_payload() {
  local base_rules='[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"required_linear_history"}]'
  if ((require_pr == 1)); then
    base_rules="$(jq -cn --argjson r "$base_rules" '$r + [{
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": false
      }
    }]')"
  fi

  jq -cn \
    --arg name "$ruleset_name" \
    --argjson rules "$base_rules" \
    '{
      name: $name,
      target: "branch",
      enforcement: "active",
      bypass_actors: [],
      conditions: {
        ref_name: {
          include: ["~DEFAULT_BRANCH"],
          exclude: []
        }
      },
      rules: $rules
    }'
}

enforce_one() {
  local repo="$1"
  printf '==> %s\n' "$repo"

  local repo_json=""
  if ! repo_json="$(GH_PAGER="" gh api "repos/${repo}" 2>&1)"; then
    printf '  ERROR: failed to fetch repo metadata: %s\n' "$repo_json" >&2
    return 1
  fi

  local is_private is_archived allow_merge allow_squash allow_rebase del_branch sec_scan push_prot
  is_private="$(jq -r '.private' <<<"$repo_json")"
  is_archived="$(jq -r '.archived' <<<"$repo_json")"
  allow_merge="$(jq -r '.allow_merge_commit' <<<"$repo_json")"
  allow_squash="$(jq -r '.allow_squash_merge' <<<"$repo_json")"
  allow_rebase="$(jq -r '.allow_rebase_merge' <<<"$repo_json")"
  del_branch="$(jq -r '.delete_branch_on_merge' <<<"$repo_json")"
  sec_scan="$(jq -r '.security_and_analysis.secret_scanning.status // "unavailable"' <<<"$repo_json")"
  push_prot="$(jq -r '.security_and_analysis.secret_scanning_push_protection.status // "unavailable"' <<<"$repo_json")"

  if [[ "$is_archived" == "true" ]]; then
    printf '  skip: repository is archived\n'
    return 0
  fi

  # 1. Merge settings & auto-delete head branch
  if [[ "$allow_merge" == "false" && "$allow_squash" == "false" && "$allow_rebase" == "true" && "$del_branch" == "true" ]]; then
    printf '  merge settings: already converged (rebase-only, delete_branch_on_merge=true)\n'
  elif ((dry_run == 1)); then
    printf '  [dry-run] would set merge settings: rebase-only, delete_branch_on_merge=true (currently merge=%s squash=%s rebase=%s delete=%s)\n' \
      "$allow_merge" "$allow_squash" "$allow_rebase" "$del_branch"
  else
    GH_PAGER="" gh api -X PATCH "repos/${repo}" \
      -F allow_merge_commit=false \
      -F allow_squash_merge=false \
      -F allow_rebase_merge=true \
      -F delete_branch_on_merge=true >/dev/null
    printf '  merge settings: updated (rebase-only, delete_branch_on_merge=true)\n'
  fi

  # 2. Secret scanning & push protection (always available on public repos; plan-gated on private repos)
  if [[ "$sec_scan" == "enabled" && "$push_prot" == "enabled" ]]; then
    printf '  secret scanning: already enabled (with push protection)\n'
  elif [[ "$is_private" == "true" && "$sec_scan" == "unavailable" ]]; then
    printf '  secret scanning: unavailable on this private repo plan (local gitleaks pre-push still protects it)\n'
  elif ((dry_run == 1)); then
    printf '  [dry-run] would enable secret_scanning + secret_scanning_push_protection (currently scan=%s push_prot=%s)\n' \
      "$sec_scan" "$push_prot"
  else
    local sec_payload sec_err=""
    sec_payload='{"security_and_analysis":{"secret_scanning":{"status":"enabled"},"secret_scanning_push_protection":{"status":"enabled"}}}'
    if sec_err="$(GH_PAGER="" gh api -X PATCH "repos/${repo}" --input - <<<"$sec_payload" 2>&1 >/dev/null)"; then
      printf '  secret scanning: enabled (with push protection)\n'
    else
      printf '  secret scanning: skipped (%s)\n' "$(printf '%s' "$sec_err" | head -n 1)"
    fi
  fi

  # 3. Default-branch Ruleset ("main-guardrails")
  local rulesets_json=""
  if ! rulesets_json="$(GH_PAGER="" gh api "repos/${repo}/rulesets" 2>&1)"; then
    if grep -qiE '403|Upgrade to GitHub Pro|not enabled|plan' <<<"$rulesets_json"; then
      printf '  ruleset: unavailable on this private repo plan (local push-guard still blocks force-pushes)\n'
      return 0
    fi
    printf '  ERROR: failed to query rulesets: %s\n' "$rulesets_json" >&2
    return 1
  fi

  local existing_id=""
  existing_id="$(jq -r --arg name "$ruleset_name" '.[] | select(.name == $name) | .id' <<<"$rulesets_json" | head -n 1)"

  local payload=""
  payload="$(build_ruleset_payload)"

  local rule_summary="deletion, non_fast_forward, required_linear_history"
  ((require_pr == 1)) && rule_summary="${rule_summary}, pull_request"

  if [[ -n "$existing_id" ]]; then
    local existing_json=""
    existing_json="$(GH_PAGER="" gh api "repos/${repo}/rulesets/${existing_id}" 2>/dev/null || true)"
    local current_types desired_types
    current_types="$(jq -c '[.rules[].type] | sort' <<<"$existing_json" 2>/dev/null || printf '[]')"
    desired_types="$(jq -c '[.rules[].type] | sort' <<<"$payload")"
    local current_enf current_inc
    current_enf="$(jq -r '.enforcement // ""' <<<"$existing_json" 2>/dev/null || true)"
    current_inc="$(jq -c '.conditions.ref_name.include // []' <<<"$existing_json" 2>/dev/null || printf '[]')"

    if [[ "$current_types" == "$desired_types" && "$current_enf" == "active" && "$current_inc" == '["~DEFAULT_BRANCH"]' ]]; then
      printf '  ruleset "%s": already converged (%s)\n' "$ruleset_name" "$rule_summary"
    elif ((dry_run == 1)); then
      printf '  [dry-run] would update ruleset "%s" (id=%s) -> %s\n' "$ruleset_name" "$existing_id" "$rule_summary"
    else
      GH_PAGER="" gh api -X PUT "repos/${repo}/rulesets/${existing_id}" --input - <<<"$payload" >/dev/null
      printf '  ruleset "%s": updated (%s)\n' "$ruleset_name" "$rule_summary"
    fi
  else
    if ((dry_run == 1)); then
      printf '  [dry-run] would create ruleset "%s" on ~DEFAULT_BRANCH -> %s\n' "$ruleset_name" "$rule_summary"
    else
      local create_err=""
      if create_err="$(GH_PAGER="" gh api -X POST "repos/${repo}/rulesets" --input - <<<"$payload" 2>&1 >/dev/null)"; then
        printf '  ruleset "%s": created (%s)\n' "$ruleset_name" "$rule_summary"
      elif grep -qiE '403|Upgrade to GitHub Pro|not enabled|plan' <<<"$create_err"; then
        printf '  ruleset: unavailable on this private repo plan (local push-guard still blocks force-pushes)\n'
      else
        printf '  ERROR: failed to create ruleset: %s\n' "$create_err" >&2
        return 1
      fi
    fi
  fi
}

failures=0
for repo in "${repos[@]}"; do
  if ! enforce_one "$repo"; then
    failures=$((failures + 1))
  fi
done

if ((failures > 0)); then
  printf 'gh-enforce-repo: completed with %d failure(s)\n' "$failures" >&2
  exit 1
fi
