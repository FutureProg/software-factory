# software-factory

Shared GitHub Actions workflows for an agentic software factory: issues become specs, Claude
builds them, then pull requests are reviewed and merged. A person keeps the spec, review and
product gates.

Each project keeps short caller files (triggers, permissions, settings and secrets) and names
a released version of this repo. The steps live here.

## Workflows

| Workflow             | What it does                                    |
| -------------------- | ----------------------------------------------- |
| `claude-build.yml`   | Turns a `ready-for-agent` issue into a pull request |
| `claude-review.yml`  | Sorts PRs into lanes, reviews, fixes and auto-merges |
| `claude-unblock.yml` | Starts a held build when its last blocker closes |
| `claude-mention.yml` | Answers the owner's `@claude` on pull requests   |
| `labels.yml`         | Creates or updates the factory's labels          |

More are moving here one at a time.

## Using a workflow

In the project, `.github/workflows/claude-unblock.yml`:

```yaml
name: Claude unblock
on:
  issues:
    types: [closed]
  workflow_run:
    workflows: ["Claude build"]
    types: [completed]
  schedule:
    - cron: "17 14 * * *"
  workflow_dispatch:

concurrency:
  group: claude-unblock
  cancel-in-progress: false

jobs:
  release:
    permissions:
      contents: read
      issues: write
      actions: read
      id-token: write
    uses: FutureProg/software-factory/.github/workflows/claude-unblock.yml@v1.0.0
    secrets:
      claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

Claude only runs when the caller file is on the project's default branch. From another branch
the Claude step is skipped while the job stays green, so check that step, not just the job.

### Labels

In the project, `.github/workflows/labels.yml`. It syncs when the file changes on `main`, which
includes moving to a new version, or when run by hand:

```yaml
name: Sync labels
on:
  workflow_dispatch:
  push:
    branches: [main]
    paths: [.github/workflows/labels.yml]

jobs:
  labels:
    permissions:
      issues: write
    uses: FutureProg/software-factory/.github/workflows/labels.yml@v1.1.0
```

### @claude on pull requests

In the project, `.github/workflows/claude-mention.yml`. Only the repository owner's comments
start a run.

```yaml
name: Claude mention
on:
  issue_comment:
    types: [created]
  pull_request_review_comment:
    types: [created]
  pull_request_review:
    types: [submitted]

concurrency:
  group: claude-mention-${{ github.event.issue.number || github.event.pull_request.number }}
  cancel-in-progress: false

jobs:
  claude:
    permissions:
      contents: write
      pull-requests: write
      issues: write
      id-token: write
      actions: read
    uses: FutureProg/software-factory/.github/workflows/claude-mention.yml@v1.2.0
    with:
      project: a short sentence about the project, without double quotes
      node_version: "24"
      check_commands: pnpm run check, pnpm test
    secrets:
      claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

`context_docs` names the files Claude reads first, and `allow_dependency_changes: true` lets it
add or upgrade packages (it then needs `gh pr-artifact` rules in the project's `CLAUDE.md`).
The project needs pnpm.

### Build

In the project, `.github/workflows/claude-build.yml`. Keep that file name and `name:`, because
unblock looks for both.

```yaml
name: Claude build
on:
  issues:
    types: [labeled]

jobs:
  build:
    permissions:
      contents: write
      pull-requests: write
      issues: write
      id-token: write
      actions: read
    uses: FutureProg/software-factory/.github/workflows/claude-build.yml@v1.3.0
    with:
      project: a short sentence about the project
      node_version: "24"
      check_commands: pnpm run check, pnpm test
    secrets:
      claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

Any issue the repository owner labels `ready-for-agent` is built, whoever wrote it. The label is
the approval. If someone else edits the title or text afterwards, the build stops and asks the
owner to remove and re-add the label. Claude builds from a saved copy of the issue, and reads
only comments by the owner and the factory's bots.

`context_docs`, `allow_dependency_changes` and `check_note` (anything about the checks Claude
should know) are optional. The project needs pnpm and a pull request template.

### Review, fix rounds and auto-merge

In the project, `.github/workflows/claude-review.yml`. Keep that file name.

```yaml
name: Claude code review
on:
  pull_request:
    types: [opened, reopened, ready_for_review, synchronize, labeled, unlabeled]

concurrency:
  group: claude-review-${{ github.event.pull_request.number }}
  # A push from Claude's fix job waits for the run that made it instead of cancelling it.
  cancel-in-progress: ${{ github.actor != 'claude[bot]' }}

jobs:
  review:
    permissions:
      contents: write
      pull-requests: write
      issues: write
      id-token: write
      actions: read
    uses: FutureProg/software-factory/.github/workflows/claude-review.yml@v1.4.0
    with:
      project: a short sentence about the project
      node_version: "24"
      check_commands: pnpm run check, pnpm test
    secrets:
      claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

The project also keeps two lists under `.github/factory/`, one glob per line, where `*` also
matches `/`:

- `deep-paths`: paths that always need close review. Workflows, agent instructions, package
  files and `.env` files are always included.
- `low-risk-paths`: docs and tests, the only paths that can auto-merge.

Both are read from the base branch, so a PR can't loosen the rules it's judged by. Until they're
there, every PR is Deep review.

A PR auto-merges only if it changes low-risk paths alone, is under 150 lines, comes from the
owner or Claude's build, the review says "Looks good", and the base branch requires status
checks. If it removes or renames a file that isn't Markdown, the review also has to say why
that's safe.

Optional inputs: `context_docs`, `owner_name`, `risky_areas`, `review_focus`,
`after_merge_check`, `allow_dependency_changes` and `max_fix_rounds`.

## Releasing

Releases are immutable, so a version tag can't be moved or deleted. Publish a new version
(`v1.0.1`, `v1.1.0`) for every change, and never a moving `v1` tag. Dependabot proposes the
new version in each project.

## Checks

`scripts/tests/run.sh` tests the shell scripts. CI also runs actionlint and shellcheck.
