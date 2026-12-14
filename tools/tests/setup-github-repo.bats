#!/usr/bin/env bats
# Tests for the jq filters setup-github-repo.sh uses to decide whether a live
# setting matches the declared one. Each case uses fixture data, so no network
# or gh login is needed.

# `run -0` (checks the exit status) needs bats 1.5.0.
bats_require_minimum_version 1.5.0

TOOLS="${BATS_TEST_DIRNAME:?}/.."

# declared_view <want>: the declared payload as --check compares it.
declared_view()
{
  jq -S -L "${TOOLS}" 'include "setup-github-repo"; sort_unordered' <<<"$1"
}

# live_view <want> <live>: the live object as --check compares it.
live_view()
{
  jq -S -L "${TOOLS}" --argjson want "$1" 'include "setup-github-repo"; live_view($want)' <<<"$2"
}

# matches <want> <live>: succeeds when --check would report ok, returns 1 when
# it would report drift, and 2 when jq fails, so a drift case can't pass on a
# broken filter.
matches()
{
  local want got
  want=$(declared_view "$1") || return 2
  got=$(live_view "${want}" "$2") || return 2
  [[ "${got}" == "${want}" ]]
}

@test "fields GitHub adds to the live object don't count as drift" {
  # Arrange
  local want='{"allow_squash_merge":true,"has_wiki":false}'
  local live='{"id":1,"allow_squash_merge":true,"has_wiki":false,"owner":{"login":"x"}}'

  # Act / Assert
  matches "${want}" "${live}"
}

@test "fields GitHub adds inside nested objects and array elements don't count as drift" {
  # Arrange
  local want='{"rules":[{"type":"deletion"},{"type":"pull_request","parameters":{"required_approving_review_count":0}}]}'
  local live='{"id":7,"rules":[{"type":"deletion"},{"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":false}}]}'

  # Act / Assert
  matches "${want}" "${live}"
}

@test "rules GitHub returns in another order still match" {
  # Arrange
  local want='{"rules":[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request"}]}'
  local live='{"rules":[{"type":"pull_request"},{"type":"deletion"},{"type":"non_fast_forward"}]}'

  # Act / Assert
  matches "${want}" "${live}"
}

@test "required checks GitHub returns in another order still match" {
  # Arrange
  local want='{"rules":[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"lint","integration_id":15368},{"context":"test","integration_id":15368}]}}]}'
  local live='{"rules":[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"test","integration_id":15368},{"context":"lint","integration_id":15368}]}}]}'

  # Act / Assert
  matches "${want}" "${live}"
}

@test "action patterns GitHub returns in another order still match" {
  # Arrange
  local want='{"patterns_allowed":["actions/*","Homebrew/*"]}'
  local live='{"patterns_allowed":["Homebrew/*","actions/*"]}'

  # Act / Assert
  matches "${want}" "${live}"
}

@test "a missing action pattern is drift" {
  # Arrange
  local want='{"patterns_allowed":["actions/*","Homebrew/*"]}'
  local live='{"patterns_allowed":["actions/*"]}'

  # Act / Assert
  run matches "${want}" "${live}"
  [[ "${status}" -eq 1 ]]
}

@test "a declared field missing from the live object is drift" {
  # Arrange
  local want='{"allow_squash_merge":true,"delete_branch_on_merge":true}'
  local live='{"allow_squash_merge":true}'

  # Act / Assert
  run matches "${want}" "${live}"
  [[ "${status}" -eq 1 ]]
}

@test "a live value that differs from the declared one is drift" {
  # Arrange
  local want='{"allow_merge_commit":false}'
  local live='{"allow_merge_commit":true}'

  # Act / Assert
  run matches "${want}" "${live}"
  [[ "${status}" -eq 1 ]]
}

@test "an extra live rule is drift" {
  # Arrange
  local want='{"rules":[{"type":"deletion"}]}'
  local live='{"rules":[{"type":"deletion"},{"type":"creation"}]}'

  # Act / Assert
  run matches "${want}" "${live}"
  [[ "${status}" -eq 1 ]]
}

@test "a missing required check is drift" {
  # Arrange
  local want='{"rules":[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"lint","integration_id":15368},{"context":"test","integration_id":15368}]}}]}'
  local live='{"rules":[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"lint","integration_id":15368}]}}]}'

  # Act / Assert
  run matches "${want}" "${live}"
  [[ "${status}" -eq 1 ]]
}

# secret_status <want> <live-names>: runs the secret_status filter on
# <live-names> (one name per line, as gh prints them) and prints its
# "ok <name>" / "missing <name>" lines.
secret_status()
{
  jq -Rnr -L "${TOOLS}" --argjson want "$1" 'include "setup-github-repo"; secret_status($want)' <<<"$2"
}

@test "every declared secret is ok when it exists" {
  # Arrange
  local want='["AUTOMERGE_APP_CLIENT_ID","AUTOMERGE_APP_PRIVATE_KEY"]'
  local live
  live=$(printf 'OTHER\nAUTOMERGE_APP_PRIVATE_KEY\nAUTOMERGE_APP_CLIENT_ID')

  # Act
  run -0 secret_status "${want}" "${live}"

  # Assert
  [[ "${output}" == "$(printf 'ok AUTOMERGE_APP_CLIENT_ID\nok AUTOMERGE_APP_PRIVATE_KEY')" ]]
}

@test "a declared secret that doesn't exist is missing" {
  # Arrange
  local want='["AUTOMERGE_APP_CLIENT_ID","AUTOMERGE_APP_PRIVATE_KEY"]'
  local live='AUTOMERGE_APP_CLIENT_ID'

  # Act
  run -0 secret_status "${want}" "${live}"

  # Assert
  [[ "${output}" == "$(printf 'ok AUTOMERGE_APP_CLIENT_ID\nmissing AUTOMERGE_APP_PRIVATE_KEY')" ]]
}

@test "every declared secret is missing when the repo has none" {
  # Arrange: gh prints nothing, which reaches jq as one empty line
  local want='["AUTOMERGE_APP_CLIENT_ID","AUTOMERGE_APP_PRIVATE_KEY"]'
  local live=''

  # Act
  run -0 secret_status "${want}" "${live}"

  # Assert
  [[ "${output}" == "$(printf 'missing AUTOMERGE_APP_CLIENT_ID\nmissing AUTOMERGE_APP_PRIVATE_KEY')" ]]
}
