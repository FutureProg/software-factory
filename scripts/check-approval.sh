#!/usr/bin/env bash
# Saves a copy of an issue and checks that the owner's approval covers that copy.
# Usage: check-approval.sh <output folder>. Needs GH_TOKEN, REPO, ISSUE and OWNER.
# Writes issue.md (title and text) and comments.md (comments by the owner and the
# factory's bots only). They are separate files, so an issue's text can't pose as
# one of those comments. Prints what approval-state.sh says.
set -euo pipefail

dir=$(cd "$(dirname "$0")" && pwd)
out=$1
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# The title, text and edit history come from one query, so they match each other.
# The events are read afterwards, so a rename made in between is still seen.
# shellcheck disable=SC2016 # GraphQL variables, not shell ones
query='query($owner: String!, $name: String!, $number: Int!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    issue(number: $number) {
      title
      body
      userContentEdits(first: 100, after: $endCursor) {
        nodes { editedAt editor { login } }
        pageInfo { hasNextPage endCursor }
      }
    }
  }
}'
gh api graphql --paginate -f query="$query" -f owner="${REPO%/*}" -f name="${REPO#*/}" -F number="$ISSUE" >"$tmp/issue.json"
gh api --paginate "repos/$REPO/issues/$ISSUE/events" >"$tmp/events.json"
gh api --paginate "repos/$REPO/issues/$ISSUE/comments" >"$tmp/comments.json"

jq -rs '.[0].data.repository.issue | "# \(.title)\n\n\(.body // "")"' "$tmp/issue.json" >"$out/issue.md"
jq -rs --arg owner "$OWNER" '
  (add // [])[]
  | select(.user.login as $who | [$owner, "claude[bot]", "github-actions[bot]"] | index($who))
  | "## \(.user.login), \(.created_at)\n\n\(.body // "")\n"
' "$tmp/comments.json" >"$out/comments.md"

jq -n --slurpfile issue "$tmp/issue.json" --slurpfile events "$tmp/events.json" '
  {events: ($events | add // []),
   edits: [$issue[].data.repository.issue.userContentEdits.nodes[]]}
' | "$dir/approval-state.sh"
