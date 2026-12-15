# Filters setup-github-repo.sh uses to compare declared settings with the live
# ones GitHub returns. Tested in tools/tests/setup-github-repo.bats.
# Load with:
#   jq -L tools 'include "setup-github-repo"; ...'

# Sorts the lists whose order GitHub doesn't keep: a ruleset's rules by type,
# its required checks by name, and the allowed action patterns. Applied to both
# sides before they are compared, so the order can't show as drift.
def sort_unordered:
  walk(
    if type == "object" and has("rules") then .rules |= sort_by(.type)
    elif type == "object" and has("required_status_checks") then .required_status_checks |= sort_by(.context)
    elif type == "object" and has("patterns_allowed") then .patterns_allowed |= sort
    else . end);

# Keeps only the fields of the input that $w names, so fields GitHub adds don't
# count as drift. An array the same length as $w is trimmed element by element;
# any other value is kept whole, so a different length shows as drift.
def pick($w):
  if ($w | type) == "object" and type == "object" then
    . as $l | reduce ($w | keys[]) as $k ({}; .[$k] = ($l[$k] | pick($w[$k])))
  elif ($w | type) == "array" and type == "array" and length == ($w | length) then
    . as $l | [range(length) as $i | $l[$i] | pick($w[$i])]
  else . end;

# The live object reduced to what --check compares with the sorted $want.
def live_view($want): sort_unordered | pick($want);

# Reads live secret names as raw input, one per line (run with -Rn), and prints
# "ok <name>" or "missing <name>" for each name in $want, in $want's order.
def secret_status($want):
  [inputs | select(. != "")] as $live
  | $want[] | if IN($live[]) then "ok \(.)" else "missing \(.)" end;
