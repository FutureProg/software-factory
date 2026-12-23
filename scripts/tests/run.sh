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

if [ "$fails" -gt 0 ]; then echo "$fails failed"; exit 1; fi
echo "All passed"
