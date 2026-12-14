#!/usr/bin/env bash
set -euo pipefail

# ── Usage ────────────────────────────────────────────────────────────────
usage()
{
  cat <<EOF
Usage: $(basename "$0") [--check]

Applies the GitHub settings this script declares for this repository, such as
the merge policy, Dependabot, which actions may run, approval for fork pull
requests, and the 'main' ruleset.

  --check  Compare the live settings with the declared ones and change
           nothing. Exits 1 on any difference.

Without --check it sets every value without reading the current one, so
re-running it puts back anything changed in the UI. Run --check first when a
change in the UI might have been deliberate.

Without --check it also exits 1 when drift remains that it can't fix:
  - GitHub refused secret scanning
  - a ruleset other than 'main' exists (the script never deletes one)
  - an Actions or Dependabot secret the bot workflows need is missing
    (the script never stores a secret)
Any other refused setting stops the run with gh's error.

It configures agilenut/homebrew-tap and stops with an error when run from any
other checkout. One setting cannot be scripted and is printed as a reminder
at the end.

Prerequisites:
  - gh CLI authenticated with admin rights on this repository
    ('gh auth status' to check)
  - jq
EOF
}

MODE=apply
case "${1:-}" in
  "") ;;
  --check) MODE=check ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    printf 'Unexpected argument: %s\n\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac
[[ $# -le 1 ]] || {
  printf 'Unexpected argument: %s\n\n' "$2" >&2
  usage >&2
  exit 2
}

# ── Helpers ──────────────────────────────────────────────────────────────
error()
{
  printf '\033[0;31m[ERROR]\033[0m %s\n' "$1" >&2
  exit 1
}

# The repository this script is written for. The required check names and
# action patterns below name this repo's workflows, so running it elsewhere
# would apply the wrong ones.
readonly EXPECTED_REPO="agilenut/homebrew-tap"

# Status checks required on main. These are check-run names, which for Actions
# is a job's `name:` if it sets one and otherwise the job key, with any matrix
# value in parentheses. GitHub does not discover them: it stores exactly what
# is listed here, and only when this script runs.
#
# Renaming or removing a required job, or giving it a matrix, changes the
# check names main requires. Change this list in the same commit. The pull
# request with that commit stays blocked until the ruleset holds the new
# list. Run these steps only from a branch you control: the script applies
# whatever the branch declares with your admin token, and someone else can
# push to their branch after you read it.
#   1. Read the branch's changes to this script and setup-github-repo.jq.
#   2. From the branch, run --check and confirm that every drifted setting is
#      one the branch changes.
#   3. Run the script from the branch, then merge the pull request.
# For someone else's pull request, start a branch of your own from its head
# commit, add the list change if it is missing, open a pull request from it,
# and follow these steps for that pull request. Close theirs once yours merges.
#
# A new job is required only once it is listed here; run the script after the
# pull request that lists it merges.
#
# After either change, other open pull requests wait on any newly required
# check until each is updated from main.
readonly REQUIRED_CHECKS=(test)

# The GitHub Actions app. Each required check must come from it, so no other
# app or token that can write check runs can report a passing one.
readonly ACTIONS_APP_ID=15368

# The agilenut-automerge App's client ID and key. autobump.yml reads them from
# the Actions secrets, and automerge.yml from the Dependabot secrets, so each
# store needs both. Without them, bumps stop and bot pull requests stop
# merging themselves.
readonly AUTOMERGE_SECRETS=(AUTOMERGE_APP_CLIENT_ID AUTOMERGE_APP_PRIVATE_KEY)

# ── Reporting ────────────────────────────────────────────────────────────
DRIFT=0
ok() { printf '  ok      %s\n' "$1"; }
applied() { printf '  set     %s\n' "$1"; }
drifted()
{
  printf '  DRIFT   %s\n' "$1"
  DRIFT=1
}
show_diff()
{
  diff -u --label declared --label live <(printf '%s\n' "$1") <(printf '%s\n' "$2") |
    sed 's/^/          /' || true
}

# The folder holding setup-github-repo.jq, the jq filters that compare the
# declared and live settings.
JQ_LIB=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
readonly JQ_LIB

# setting <label> <method> <path> <payload> [<refused>]
# Applies the payload, or with --check compares it with the live object read
# from the same path. An empty path is the repository itself. When GitHub
# refuses the payload, the run stops with gh's error, unless <refused> (a
# message) is given: then it reports drift with that message and carries on.
setting()
{
  local label="$1" method="$2" path="$3" want="$4" refused="${5:-}" live
  if [[ "${MODE}" == apply ]]
  then
    if gh api --method "${method}" "repos/${REPO}${path:+/${path}}" --silent --input - <<<"${want}"
    then
      applied "${label}"
    elif [[ -n "${refused}" ]]
    then
      drifted "${label}: ${refused}"
    else
      exit 1
    fi
    return
  fi
  want=$(jq -S -L "${JQ_LIB}" 'include "setup-github-repo"; sort_unordered' <<<"${want}")
  if ! live=$(gh api --method GET "repos/${REPO}${path:+/${path}}" 2>&1)
  then
    # The selected-actions endpoint returns HTTP 409 while every action is
    # allowed, because the allowlist isn't in effect then.
    if grep -Eq 'HTTP 409|"status":"409"' <<<"${live}"
    then
      drifted "${label}: not in effect"
      return
    fi
    error "Cannot read ${label}: ${live}"
  fi
  live=$(jq -S -L "${JQ_LIB}" --argjson want "${want}" \
    'include "setup-github-repo"; live_view($want)' <<<"${live}")
  if [[ "${live}" == "${want}" ]]
  then
    ok "${label}"
  else
    drifted "${label}"
    show_diff "${want}" "${live}"
  fi
}

# ── Prerequisites ────────────────────────────────────────────────────────
check_prerequisites()
{
  command -v gh >/dev/null 2>&1 ||
    error "GitHub CLI not found. Install: https://cli.github.com"

  command -v jq >/dev/null 2>&1 ||
    error "jq not found. Install: brew install jq"

  gh auth status >/dev/null 2>&1 ||
    error "Not logged in to GitHub. Run: gh auth login"

  REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)
  [[ "${REPO}" == "${EXPECTED_REPO}" ]] ||
    error "This script configures ${EXPECTED_REPO}, but the checkout is ${REPO}."

  VISIBILITY=$(gh repo view --json visibility -q .visibility)
  echo "${REPO} (${VISIBILITY}, ${MODE})"
}

# ── Security ─────────────────────────────────────────────────────────────
configure_security()
{
  echo "Security"
  local out

  # Alerts first: security updates need them, and the security-updates
  # endpoint accepts the call either way, so the reverse order leaves
  # updates off with no error.
  if [[ "${MODE}" == apply ]]
  then
    gh api --method PUT "repos/${REPO}/vulnerability-alerts" --silent
    applied "Dependabot alerts"
    gh api --method PUT "repos/${REPO}/automated-security-fixes" --silent
    applied "Dependabot security updates"
  else
    # Alerts answer 204 when on and 404 when off.
    if out=$(gh api --method GET "repos/${REPO}/vulnerability-alerts" 2>&1)
    then
      ok "Dependabot alerts"
    elif grep -q "HTTP 404" <<<"${out}"
    then
      drifted "Dependabot alerts: off"
    else
      error "Cannot read Dependabot alerts: ${out}"
    fi
    if out=$(gh api --method GET "repos/${REPO}/automated-security-fixes" \
      -q '.enabled and (.paused | not)' 2>&1)
    then
      if [[ "${out}" == true ]]
      then
        ok "Dependabot security updates"
      else
        drifted "Dependabot security updates: off or paused"
      fi
    elif grep -q "HTTP 404" <<<"${out}"
    then
      drifted "Dependabot security updates: off"
    else
      error "Cannot read Dependabot security updates: ${out}"
    fi
  fi

  # Secret scanning is free only on public repositories. Push protection
  # refuses a push that contains a secret, instead of reporting it after it
  # reaches the remote.
  if [[ "${VISIBILITY}" == "PUBLIC" ]]
  then
    setting "secret scanning + push protection" PATCH "" '{
      "security_and_analysis": {
        "secret_scanning": { "status": "enabled" },
        "secret_scanning_push_protection": { "status": "enabled" }
      }
    }' "GitHub refused them; turn both on under Settings -> Advanced Security"
  fi
}

# ── Merge settings ───────────────────────────────────────────────────────
configure_merge_settings()
{
  echo "Merge settings"

  setting "squash merge only, auto-merge, update branch, delete on merge, no wiki" PATCH "" '{
    "allow_squash_merge": true,
    "allow_merge_commit": false,
    "allow_rebase_merge": false,
    "allow_auto_merge": true,
    "allow_update_branch": true,
    "delete_branch_on_merge": true,
    "has_wiki": false
  }'

  # Default token permission is read, so a compromised action cannot push.
  # Each workflow also declares its own permissions; this is the repository
  # default behind them.
  setting "workflow token: read, can't open or approve pull requests" PUT "actions/permissions/workflow" '{
    "default_workflow_permissions": "read",
    "can_approve_pull_request_reviews": false
  }'
}

# ── Allowed actions ──────────────────────────────────────────────────────
configure_allowed_actions()
{
  echo "Actions"

  # SHA pinning refuses any action not locked to a commit. Workflows keep
  # readable version tags because actions.lock records the commit for each one,
  # and GitHub counts that as pinned.
  setting "selected actions only, SHA pinning required" PUT "actions/permissions" '{
    "enabled": true,
    "allowed_actions": "selected",
    "sha_pinning_required": true
  }'

  # This allowlist limits which publishers' actions may run at all.
  #
  # The workflows use GitHub's own actions and Homebrew's.
  # github_owned_allowed is false because it would also admit the `github`
  # org, while the `actions/*` pattern admits only actions under `actions/`.
  # Every field is set because GitHub fills in a default for an omitted one,
  # and that default would be applied each time this script runs, without
  # being recorded here.
  setting "allowlist: actions/*, Homebrew/*" PUT "actions/permissions/selected-actions" '{
    "github_owned_allowed": false,
    "verified_allowed": false,
    "patterns_allowed": ["actions/*", "Homebrew/*"]
  }'

  # A fork pull request from anyone without write access waits for approval
  # before its workflows run. GitHub's default asks only until a contributor's
  # first PR is merged; after that, the macOS test job runs their fork's code
  # unapproved.
  setting "fork PR approval: all external contributors" PUT \
    "actions/permissions/fork-pr-contributor-approval" '{
    "approval_policy": "all_external_contributors"
  }'
}

# ── main ruleset ─────────────────────────────────────────────────────────
configure_ruleset()
{
  echo "Rulesets"

  local contexts payload
  contexts=$(printf '%s\n' "${REQUIRED_CHECKS[@]}" |
    jq -Rn --argjson app "${ACTIONS_APP_ID}" '[inputs | {context: ., integration_id: $app}]')

  payload=$(jq -n --argjson checks "${contexts}" '{
    name: "main",
    target: "branch",
    enforcement: "active",
    bypass_actors: [],
    conditions: { ref_name: { include: ["refs/heads/main"], exclude: [] } },
    rules: [
      { type: "deletion" },
      { type: "non_fast_forward" },
      {
        type: "pull_request",
        parameters: {
          required_approving_review_count: 0,
          dismiss_stale_reviews_on_push: false,
          require_code_owner_review: false,
          require_last_push_approval: false,
          required_review_thread_resolution: true,
          allowed_merge_methods: ["squash"],
          require_extra_approval_for_unattributed_changes: false
        }
      },
      {
        type: "required_status_checks",
        parameters: {
          strict_required_status_checks_policy: false,
          do_not_enforce_on_create: true,
          required_status_checks: $checks
        }
      }
    ]
  }')

  # One "<id> <name>" line per ruleset. includes_parents=false: by default
  # the response also lists rulesets inherited from the account, so an
  # account ruleset named "main" could match, and the script would PUT
  # its id under this repo's path.
  local rulesets
  rulesets=$(gh api --method GET --paginate "repos/${REPO}/rulesets?includes_parents=false" \
    -q '.[] | "\(.id) \(.name)"')

  ruleset "main" "${payload}" "${rulesets}"

  # A ruleset added in the UI is drift too, in either mode: this script never
  # deletes one, so it would otherwise stay unnoticed.
  local others="" id name
  while read -r id name
  do
    if [[ -n "${id}" && "${name}" != main ]]
    then
      others+="${others:+, }${name}"
    fi
  done <<<"${rulesets}"
  if [[ -z "${others}" ]]
  then
    ok "no other rulesets"
  else
    drifted "rulesets other than main: ${others}"
  fi
}

# ruleset <name> <payload> <rulesets>
# <rulesets>: the "<id> <name>" lines configure_ruleset fetches.
ruleset()
{
  local name="$1" payload="$2" rulesets="$3" ruleset_id="" id rest

  while read -r id rest
  do
    if [[ "${rest}" == "${name}" ]]
    then
      ruleset_id="${id}"
    fi
  done <<<"${rulesets}"

  if [[ -n "${ruleset_id}" ]]
  then
    setting "ruleset ${name}" PUT "rulesets/${ruleset_id}" "${payload}"
  elif [[ "${MODE}" == apply ]]
  then
    gh api --method POST "repos/${REPO}/rulesets" --silent --input - <<<"${payload}"
    applied "ruleset ${name} (created)"
  else
    drifted "ruleset ${name}: missing"
  fi
}

# ── Automerge secrets ────────────────────────────────────────────────────
# Checks the secrets exist in both stores, in both modes. It never stores
# them: storing a secret needs its value, and this script takes no input. The
# README's "Bot pull requests" section says how to recreate them.
check_automerge_secrets()
{
  echo "Secrets"

  local want store names report status name
  want=$(printf '%s\n' "${AUTOMERGE_SECRETS[@]}" | jq -Rn '[inputs]')
  for store in actions dependabot
  do
    names=$(gh api --method GET --paginate "repos/${REPO}/${store}/secrets" \
      -q '.secrets[].name' 2>&1) ||
      error "Cannot read ${store} secrets: ${names}"
    report=$(jq -Rnr -L "${JQ_LIB}" --argjson want "${want}" \
      'include "setup-github-repo"; secret_status($want)' <<<"${names}")

    while read -r status name
    do
      case "${status}" in
        ok) ok "${store} ${name}" ;;
        missing) drifted "${store} ${name}: missing; store it as the README's \"Bot pull requests\" section says" ;;
        *) error "Unexpected secret_status line: ${status} ${name}" ;;
      esac
    done <<<"${report}"
  done
}

# ── What this script cannot set ──────────────────────────────────────────
print_manual_steps()
{
  cat <<EOF

Check by hand, under Settings -> General -> Issues:

  "Auto-close issues with merged linked pull requests" must be UNCHECKED.

An issue closes when its board item reaches Done, so a merged pull request
must not close it: an issue spanning several pull requests would close on the
first one. No API field sets or reports this.
EOF
}

# ── Main ─────────────────────────────────────────────────────────────────
main()
{
  check_prerequisites
  configure_security
  configure_merge_settings
  configure_allowed_actions
  configure_ruleset
  check_automerge_secrets
  print_manual_steps

  echo
  if [[ "${DRIFT}" -ne 0 ]]
  then
    if [[ "${MODE}" == apply ]]
    then
      echo "Settings applied, but drift remains that this script doesn't fix (DRIFT above)."
    else
      echo "Live settings differ from the declared ones (DRIFT above)."
    fi
    exit 1
  fi
  if [[ "${MODE}" == apply ]]
  then
    echo "Settings applied. Run with --check to confirm the scripted settings match."
  else
    echo "Every scripted setting matches."
  fi
}

main
