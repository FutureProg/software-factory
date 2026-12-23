# software-factory

Shared GitHub Actions workflows for an agentic software factory: issues become specs, Claude
builds them, then pull requests are reviewed and merged. A person keeps the spec, review and
product gates.

Each project keeps short caller files (triggers, permissions, settings and secrets) and names
a released version of this repo. The steps live here.

## Workflows

| Workflow             | What it does                                    |
| -------------------- | ----------------------------------------------- |
| `claude-unblock.yml` | Starts a held build when its last blocker closes |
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

## Releasing

Releases are immutable, so a version tag can't be moved or deleted. Publish a new version
(`v1.0.1`, `v1.1.0`) for every change, and never a moving `v1` tag. Dependabot proposes the
new version in each project.

## Checks

`scripts/tests/run.sh` tests the shell scripts. CI also runs actionlint and shellcheck.
