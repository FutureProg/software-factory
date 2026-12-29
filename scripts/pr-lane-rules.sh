#!/usr/bin/env bash
# Plain-rule PR classifier.
#
# Reads the PR's changed files on stdin, one per line as "<path><TAB><lines changed><TAB><status>"
# (a renamed file is listed under both names), and prints:
#   lane=<auto-merge|quick-look|deep-review>
#   reason=<one sentence>
#   removals=<true|false>   a file other than Markdown was removed or renamed, so the
#                           review has to say why that's safe before the PR can auto-merge
#
# The rules set the most relaxed lane a PR may get. The AI can only make it stricter.
# Env: PR_AUTHOR, OWNER (logins), SAME_REPO ("true" when the head branch is in this repo),
# DEEP_PATHS and LOW_RISK_PATHS (the project's list files: one glob per line, where "*"
# also matches "/"; blank lines and lines starting with "#" are skipped).
set -euo pipefail

matches() { # matches <path> <list file>
  local pattern
  while IFS= read -r pattern || [ -n "$pattern" ]; do
    case "$pattern" in "" | "#"*) continue ;; esac
    # shellcheck disable=SC2053 # the pattern is meant to be a glob
    if [[ $1 == $pattern ]]; then return 0; fi
  done <"$2"
  return 1
}

# Always needs close review, whatever the project lists.
is_always_deep() {
  case "$1" in
    .github/* | .claude/* | docs/agents/*) return 0 ;;
    CLAUDE.md | */CLAUDE.md | AGENTS.md | */AGENTS.md) return 0 ;;
    package.json | */package.json | pnpm-lock.yaml | pnpm-workspace.yaml | .npmrc | .env*) return 0 ;;
  esac
  return 1
}

total=0
files=0
deep=""
all_low_risk=true
removals=false
while IFS=$'\t' read -r path changes status; do
  [ -z "$path" ] && continue
  files=$((files + 1))
  total=$((total + ${changes:-0}))
  if [ -z "$deep" ] && { is_always_deep "$path" || matches "$path" "${DEEP_PATHS:?}"; }; then deep="$path"; fi
  if ! matches "$path" "${LOW_RISK_PATHS:?}"; then all_low_risk=false; fi
  if [ "$status" = "removed" ] || [ "$status" = "renamed" ]; then
    case "$path" in *.md) ;; *) removals=true ;; esac
  fi
done

if [ "$files" -eq 1 ]; then file_word="file"; else file_word="files"; fi

case "${PR_AUTHOR:-}" in
  "${OWNER:?}" | claude\[bot\]) trusted_author=true ;;
  *) trusted_author=false ;;
esac

if [ -n "$deep" ]; then
  echo "lane=deep-review"
  echo "reason=It changes $deep, which is in a risky area."
elif [ "$total" -ge 600 ]; then
  echo "lane=deep-review"
  echo "reason=It's a large change ($total lines)."
elif $all_low_risk && [ "$total" -lt 150 ] && $trusted_author && [ "${SAME_REPO:-}" = "true" ]; then
  echo "lane=auto-merge"
  echo "reason=Only docs or tests changed ($files $file_word, $total lines)."
else
  echo "lane=quick-look"
  echo "reason=It's a contained change ($files $file_word, $total lines)."
fi
echo "removals=$removals"
