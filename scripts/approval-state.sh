#!/usr/bin/env bash
# Says whether the owner's approval of an issue still stands. Reads on stdin:
#   {"events": <GET /repos/{owner}/{repo}/issues/{n}/events>,
#    "edits":  <the issue's userContentEdits nodes from GraphQL: edits to its text>}
# OWNER is the only person whose label counts. Prints one line:
#   ok            the owner added "ready-for-agent", and nobody else has changed the
#                 title or text since
#   unlabelled    the owner never added the label
#   edited <who>  someone else changed the title or text after the owner's latest label
set -euo pipefail

jq -r --arg owner "${OWNER:?}" '
  ([ .events[]
     | select(.event == "labeled" and .label.name == "ready-for-agent" and .actor.login == $owner)
     | .created_at ] | max) as $at
  | if $at == null then "unlabelled"
    else
      ([ (.events[] | select(.event == "renamed") | {at: .created_at, who: (.actor.login // "someone")}),
         (.edits[] | {at: .editedAt, who: (.editor.login // "someone")}) ]
       | map(select(.who != $owner and .at >= $at))) as $later
      | if ($later | length) > 0 then "edited \($later[0].who)" else "ok" end
    end
'
