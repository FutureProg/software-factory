#!/usr/bin/env bash
# Table tests for the software factory's shell scripts. Run: scripts/tests/run.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

fails=0
expect() { # expect <name> <expected substring> <actual>
  if [[ "$3" == *"$2"* ]]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got: $3"; fails=$((fails + 1)); fi
}

# --- blockers-state.sh and last-factory-marker.sh ---------------------------
blk() { printf '%s' "$1" | ./blockers-state.sh | tr '\n' ' '; }
expect "no blockers is clear" "clear" "$(blk '[]')"
expect "completed blockers are clear" "clear" \
  "$(blk '[{"number":1,"state":"closed","state_reason":"completed"}]')"
expect "a closed blocker with no reason is clear" "clear" "$(blk '[{"number":1,"state":"closed"}]')"
expect "an open blocker waits" "waiting #2" \
  "$(blk '[{"number":1,"state":"closed","state_reason":"completed"},{"number":2,"state":"open"}]')"
expect "an open blocker beats a not-planned one" "waiting #2" \
  "$(blk '[{"number":1,"state":"closed","state_reason":"not_planned"},{"number":2,"state":"open"}]')"
expect "a not-planned blocker is stuck" "stuck #3" \
  "$(blk '[{"number":3,"state":"closed","state_reason":"not_planned"}]')"
expect "a duplicate blocker is stuck" "stuck #4" \
  "$(blk '[{"number":4,"state":"closed","state_reason":"duplicate"}]')"

mark() { printf '%s' "$1" | ./last-factory-marker.sh; }
bot='"user":{"login":"github-actions[bot]"}'
expect "newest bot marker wins" "released" \
  "$(mark "[{$bot,\"body\":\"<!-- factory:held-waiting -->\\nhi\"},{$bot,\"body\":\"<!-- factory:released -->\"}]")"
expect "a marker from someone else is ignored" "held-waiting" \
  "$(mark "[{$bot,\"body\":\"<!-- factory:held-waiting -->\"},{\"user\":{\"login\":\"stranger\"},\"body\":\"<!-- factory:released -->\"}]")"
none=$(mark "[{$bot,\"body\":\"just a note\"}]")
expect "a comment without a marker is ignored" "none" "${none:-none}"
none=$(mark '[]')
expect "no comments gives nothing" "none" "${none:-none}"

# --- approval-state.sh and check-approval.sh --------------------------------
label() { printf '{"event":"labeled","label":{"name":"ready-for-agent"},"actor":{"login":"%s"},"created_at":"%s"}' "$1" "$2"; }
rename() { printf '{"event":"renamed","actor":{"login":"%s"},"created_at":"%s"}' "$1" "$2"; }
edit() { printf '{"editedAt":"%s","editor":{"login":"%s"}}' "$2" "$1"; }
appr() { printf '{"events":[%s],"edits":[%s]}' "$1" "$2" | OWNER=owner ./approval-state.sh; }
t1=2026-01-01T10:00:00Z t2=2026-01-02T10:00:00Z t3=2026-01-03T10:00:00Z

expect "owner's label is approval" "ok" "$(appr "$(label owner $t2)" "")"
expect "a label from someone else is not" "unlabelled" "$(appr "$(label stranger $t2)" "")"
expect "the app's label alone is not" "unlabelled" "$(appr "$(label 'claude[bot]' $t2)" "")"
expect "the app can re-add after the owner" "ok" "$(appr "$(label owner $t1),$(label 'claude[bot]' $t2)" "")"
expect "an edit before the label is fine" "ok" "$(appr "$(label owner $t2)" "$(edit stranger $t1)")"
expect "a stranger's later edit is caught" "edited stranger" "$(appr "$(label owner $t2)" "$(edit stranger $t3)")"
expect "an edit in the same second is caught" "edited stranger" "$(appr "$(label owner $t2)" "$(edit stranger $t2)")"
expect "a later owner edit does not hide it" "edited stranger" \
  "$(appr "$(label owner $t1)" "$(edit stranger $t2),$(edit owner $t3)")"
expect "the owner's own edit is fine" "ok" "$(appr "$(label owner $t2)" "$(edit owner $t3)")"
expect "a stranger's later rename is caught" "edited stranger" "$(appr "$(label owner $t1),$(rename stranger $t2)" "")"
expect "labelling again covers the edit" "ok" \
  "$(appr "$(label owner $t1),$(label owner $t3)" "$(edit stranger $t2)")"
expect "the app re-adding does not cover an edit" "edited stranger" \
  "$(appr "$(label owner $t1),$(label 'claude[bot]' $t3)" "$(edit stranger $t2)")"

# check-approval.sh with a stand-in for gh.
stub=$(mktemp -d)
cat >"$stub/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "api graphql"*) echo '{"data":{"repository":{"issue":{"title":"A title","body":"The text","userContentEdits":{"nodes":[],"pageInfo":{"hasNextPage":false}}}}}}' ;;
  *events) echo '[{"event":"labeled","label":{"name":"ready-for-agent"},"actor":{"login":"owner"},"created_at":"2026-01-01T10:00:00Z"}]' ;;
  *comments) echo '[{"user":{"login":"owner"},"created_at":"x","body":"from the owner"},{"user":{"login":"stranger"},"created_at":"x","body":"from a stranger"}]' ;;
esac
STUB
chmod +x "$stub/gh"
state=$(PATH="$stub:$PATH" OWNER=owner REPO=o/r ISSUE=1 ./check-approval.sh "$stub/out")
expect "check-approval reports the state" "ok" "$state"
expect "check-approval saves the issue" "The text" "$(cat "$stub/out/issue.md")"
expect "check-approval keeps the owner's comments" "from the owner" "$(cat "$stub/out/comments.md")"
if grep -q "from a stranger" "$stub/out/comments.md"; then
  echo "FAIL check-approval drops other comments"; fails=$((fails + 1))
else echo "ok   check-approval drops other comments"; fi
rm -rf "$stub"

if [ "$fails" -gt 0 ]; then echo "$fails failed"; exit 1; fi
echo "All passed"
