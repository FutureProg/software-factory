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

# --- pr-lane-rules.sh -------------------------------------------------------
lists=$(mktemp -d)
printf '%s\n' '# a comment' '' 'src/db/*' 'db-migration/*' 'src/worker.ts' 'src/http_handler_helpers.ts' \
  '*.config.ts' 'tsconfig.json' 'CONTEXT.md' 'adrs/*' >"$lists/deep"
printf '%s\n' '*.md' 'src/*.test.ts' >"$lists/low"
rules() { # rules <files on stdin> [author] [same repo]
  printf '%b' "$1" | OWNER=owner PR_AUTHOR="${2:-owner}" SAME_REPO="${3:-true}" \
    DEEP_PATHS="$lists/deep" LOW_RISK_PATHS="$lists/low" ./pr-lane-rules.sh
}
lane() { # lane <name> <expected lane> <files> [author] [same repo]
  expect "$1" "lane=$2" "$(rules "$3" "${4:-}" "${5:-}")"
}
lane "small docs change auto-merges" auto-merge 'README.md\t10\n'
lane "tests from Claude's build auto-merge" auto-merge 'src/slices.test.ts\t10\n' 'claude[bot]'
lane "docs from someone else are a quick look" quick-look 'README.md\t10\n' stranger
lane "docs from a fork are a quick look" quick-look 'README.md\t10\n' owner false
lane "long docs change is a quick look" quick-look 'README.md\t150\n'
lane "database tests are deep review" deep-review 'src/db/client.integration.test.ts\t2\n'
lane "a removed test can auto-merge" auto-merge 'src/slices.test.ts\t40\tremoved\n'
lane "code renamed to docs is a quick look" quick-look 'notes.md\t0\trenamed\nsrc/slices.ts\t0\trenamed\n'
lane "risky file renamed away is deep review" deep-review 'notes.md\t0\trenamed\nsrc/worker.ts\t0\trenamed\n'
lane "domain docs are deep review" deep-review 'CONTEXT.md\t2\n'
lane "nested agent instructions are deep review" deep-review 'src/CLAUDE.md\t2\n'
lane "small app change is a quick look" quick-look 'src/slices.ts\t20\n'
lane "database code is deep review" deep-review 'src/db/client.ts\t2\n'
lane "admin auth is deep review" deep-review 'src/http_handler_helpers.ts\t2\n'
lane "workflow change is deep review" deep-review '.github/workflows/ci.yml\t1\n'
lane "factory script change is deep review" deep-review '.github/scripts/pr-lane-rules.sh\t3\n'
lane ".github markdown is deep review, not docs" deep-review '.github/pull_request_template.md\t3\n'
lane "dependency change is deep review" deep-review 'package.json\t2\n'
lane "one risky file is enough" deep-review 'README.md\t1\ncloudflare.config.ts\t1\n'
lane "large change is deep review" deep-review 'src/slices.ts\t600\n'
expect "a removed test needs a reason" "removals=true" "$(rules 'src/slices.test.ts\t40\tremoved\n')"
expect "a renamed test needs a reason" "removals=true" "$(rules 'src/a.test.ts\t0\trenamed\nsrc/b.test.ts\t0\trenamed\n')"
expect "removed docs need no reason" "removals=false" "$(rules 'notes.md\t4\tremoved\n')"
expect "an edited test needs no reason" "removals=false" "$(rules 'src/a.test.ts\t4\tmodified\n')"
rm -rf "$lists"

if [ "$fails" -gt 0 ]; then echo "$fails failed"; exit 1; fi
echo "All passed"
