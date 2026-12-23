---
title: regression-pr.yml, regression-full.yml
sidebar_position: 9
description: The regression of an app on regression-kit — selected on a pull request, whole at night, behind one check.
---

# Regression reusables

The CI half of `@skylabs-digital/regression-kit`: a pull request runs the part of the regression
its diff selects, the nightly runs all of it, and **one** check, `regression-gate`, says whether
what had to run ran and passed.

| Workflow | Called by the repo's | Does |
|---|---|---|
| `regression-pr.yml` | `regression.yml` | select, run in parallel jobs, merge, verdict. With the `ci:full` label, the full run instead |
| `regression-full.yml` | `regression-full.yml` | every catalogued file (but the opt-in ones), and the measured timings |
| `regression-nightly-report.yml` | `ci-nightly.yml` | the rolling `ci:nightly` issue: opened by a red or flaky night, closed by a clean one |
| `regression-run.yml` | nobody: internal | the matrix and the merge the first two share |

```mermaid
flowchart LR
    PR["regression.yml"] --> P["regression-pr.yml"]
    P --> S["select"]
    S -->|"selected jobs"| R["regression-run.yml"]
    S -->|"ci:full"| F["regression-full.yml"]
    F --> R
    P --> V["verdict"]
    V --> G["regression-gate<br/>(in the caller)"]
    N["ci-nightly.yml"] --> LF["the repo's<br/>regression-full.yml"] --> F
```

## What is green

The verdict runs `if: always()` and is green in three cases only:

- the diff is **exempt** (docs, beads) and no job ran;
- the pull request carries **`ci:full`** and the full run passed;
- every **selected** job and the merge passed.

A failed, cancelled, skipped or unreported job is red. No input turns any of it off.

## Requirements

The repo is on the kit: `regression.config.(m)ts`, the `yarn regression` script and its
`testlab/regression*` data files.

## Callers

`.github/workflows/regression.yml`:

```yaml
name: Regression — PR
on:
  pull_request:
    types: [opened, synchronize, reopened, labeled] # labeled: ci:full is read when added
    branches: [main] # and no `paths:`: a required check that never reports blocks the PR
permissions: {}
concurrency:
  group: regression-${{ github.event.pull_request.number }}
  cancel-in-progress: true
jobs:
  regression:
    uses: skylabs-digital/.github/.github/workflows/regression-pr.yml@main
    permissions:
      contents: read
      actions: read # the nightly's measured timings
    with:
      redis-image: valkey/valkey:8-alpine
    secrets: inherit

  regression-gate:
    name: regression-gate
    needs: [regression]
    if: always() && github.actor != 'dependabot[bot]'
    runs-on: ubuntu-latest
    timeout-minutes: 5
    permissions: {}
    steps:
      - name: Decide
        env:
          RESULT: ${{ needs.regression.result }}
        run: |
          echo "regression=$RESULT"
          [ "$RESULT" = success ] || { echo "::error::the regression did not pass ($RESULT)"; exit 1; }
```

`.github/workflows/regression-full.yml` (keep the name: the prod gate looks for its runs):

```yaml
name: Regression — full run
on:
  workflow_dispatch:
  workflow_call:
permissions: {}
jobs:
  full:
    uses: skylabs-digital/.github/.github/workflows/regression-full.yml@main
    permissions:
      contents: read
    with:
      redis-image: valkey/valkey:8-alpine # the same `with:` as regression.yml
    secrets: inherit
```

`.github/workflows/ci-nightly.yml`:

```yaml
name: CI — Nightly (full regression)
on:
  schedule:
    - cron: "0 3 * * *"
  workflow_dispatch:
permissions: {}
concurrency:
  group: ci-nightly-${{ github.ref }}
  cancel-in-progress: false
jobs:
  regression:
    uses: ./.github/workflows/regression-full.yml
    permissions:
      contents: read
    secrets: inherit
  report:
    needs: [regression]
    if: always() && github.ref == 'refs/heads/main'
    uses: skylabs-digital/.github/.github/workflows/regression-nightly-report.yml@main
    permissions:
      issues: write
    with:
      result: ${{ needs.regression.result }}
```

### Why the gate is a job of the caller

A job inside a reusable reports its check as `<caller job> / <job>`. The required context is
`regression-gate`, so a job of the caller has to carry that name.

- It needs `if: always()`. GitHub counts a **skipped** required check as passed, and without it a
  red regression would skip the gate.
- It compares with `success`, so a skipped or cancelled regression is red.
- Dependabot is the one exception: it gets no package token, and the nightly covers the bump.

## Inputs

Of both `regression-pr.yml` and `regression-full.yml`:

| Input | Default | Meaning |
|---|---|---|
| `redis-image` | `''` | Redis-protocol service, e.g. `valkey/valkey:8-alpine`. Empty = none |
| `postgres-initdb-args` | `''` | `POSTGRES_INITDB_ARGS` of the Postgres 16 service. With an ICU provider, the run checks the cluster really has it |
| `setup-command` | `''` | Shell after the install, before the tests. Reads `REGRESSION_SCOPE` (`pr` or `full`) and `REGRESSION_JOB_INDEX`; may append to `$GITHUB_ENV` |
| `playwright-install-command` | `yarn playwright install --with-deps chromium` | Runs only in jobs that hold a browser layer |
| `env-json` | `{}` | Non-secret variables for the setup and the tests. String values; `REGRESSION_*`, `GITHUB_*` and the like are refused |
| `failure-artifacts` | `''` | Paths, one per line, uploaded when a job fails |
| `full-ui` | `true` | `false` leaves the browser layers out of the full run. Only for a repo whose required static checks already run them |
| `run-timeout-minutes` | `40` | Ceiling of one job |
| `node-version` | `24` | Node for every job |
| `runner-labels` | `["self-hosted","linux","x64","skylabs"]` | Runner of the jobs that install the repo |

Of `regression-pr.yml` only: `timings-workflow` (default `ci-nightly.yml`), the workflow of `main`
whose latest green run measured the timings the jobs are packed with.

Every job gets its own Postgres 16, tuned for tests (300 connections, no durability), on a port
the runner picks. The harness finds it through `REGRESSION_PG_URL` and, with `redis-image`,
`REGRESSION_REDIS_URL`.

Secret, through `secrets: inherit`: `NPM_READ_TOKEN` or `GHCR_TOKEN`, for the
`@skylabs-digital/*` install. No other secret is read.
