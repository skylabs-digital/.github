# 🔁 skylabs-digital/.github

> The reusable release, security and docs pipelines every repo calls.

| | |
|---|---|
| 🧱 **Repo type** | Org reusable workflows and the new-machine bootstrap (public) |
| 🏷️ **Version** | Consumed at `@main` |
| 🚦 **Status** | 🟢 Stable — every app and library in the org releases through it |
| 📚 **Docs** | [docs.skylabs.digital/workflows](https://docs.skylabs.digital/workflows/) |

## ✨ What it does

Each Skylabs repo has a thin `.github/workflows/release.yml` that declares its triggers and
permissions and hands the pipeline to one of these reusables:

| Workflow | For | Stages |
|---|---|---|
| `app-release.yml` | apps | static checks · security · version bump · image build · `sl deploy` · config as code · secret rotation |
| `lib-release.yml` | libraries | CI · mutation (informative) · security · semantic-release to GitHub Packages |
| `security.yml` | everyone (called by the two above) | OSV-Scanner · Gitleaks · Grype · weekly rolling issue |
| `docs-publish.yml` | every repo with `docs/public/` | announce the section (`sl cac apply`) · publish the pages (`sl docs sync`), with its own pinned `sl` and the job's OIDC token |
| `deploy-manual.yml` | apps, on demand | the Actions button: typed prod gate · one `sl deploy <env> [servicio] --tag <tag>` · rollback on failure |
| `foreign-timezone.yml` | repos whose tests do not pin `TZ` yet | the whole suite once more under `Asia/Tokyo`, after checking the clock really moved |
| `regression-pr.yml` · `regression-full.yml` | apps on `regression-kit` | select by diff · matrix · merge · one fail-closed verdict behind the caller's `regression-gate`; the full run for the nightly, `ci:full` and prod (`regression-nightly-report.yml` keeps the nightly's rolling issue) |

The **FULL / REDUCED** fork lives inside each reusable: pull requests get checks and security;
a push to `main` also versions, publishes or builds, and deploys. Third-party actions are
SHA-pinned here, so every caller inherits the hardening.

Two traps worth knowing before you touch a reusable:

- **A reusable job that requests a permission its caller did not grant makes the whole run fail
  at startup**, on every event. Reusables declare no workflow-level `permissions:` and only ever
  reduce at job level: every job names the subset it needs (`contents: read` for anything that
  runs pull-request code), and `scripts/tests/check_workflows.py` keeps it that way.
- **An app caller must declare `repository_dispatch: skylabs-operators-changed`** and split its
  `concurrency.group` for that event, or it never re-encrypts its secrets when an operator
  leaves — and nothing warns you.

## 🚀 Quick start

A new machine, once:

```bash
curl -fsSL https://raw.githubusercontent.com/skylabs-digital/.github/main/bootstrap.sh | bash
```

It runs on macOS and Linux. Read it first (`… | less`): it checks node, gh, sops and age and asks
before installing anything — with brew on macOS; on Linux by downloading each tool's official
release, pinned and verified against a sha256 written in the script, into `~/.local` (no `sudo`) —
adds the `read:packages` and `admin:public_key` scopes to your `gh` token, installs a **pinned**
version of the `sl` CLI, and then, by your GitHub team, offers `sl auth init` (operators) or
`sl auth key --ttl 12h` (everyone else, after checking that one of your SSH keys is on your GitHub
account). It also checks for `psql`, which `sl setup` needs, and since installing it takes `sudo`
it only prints the command for your system. It writes no secret and touches no shell profile (on
Linux it tells you the `PATH` line to add if `~/.local/bin` is missing from it).

A library's caller:

```yaml
jobs:
  release:
    uses: skylabs-digital/.github/.github/workflows/lib-release.yml@main
    with:
      node-version: "24"
      run-mutation: true
    secrets: inherit
```

An app's caller:

```yaml
jobs:
  release:
    uses: skylabs-digital/.github/.github/workflows/app-release.yml@main
    with:
      deploy-env: qa
      node-version: "24"
    secrets: inherit
```

Full callers (triggers, concurrency, permissions), every input and the stage-by-stage
walkthrough are on the [docs site](https://docs.skylabs.digital/workflows/).

## 🧑‍💻 Development

- Workflows live in `.github/workflows/`; `scripts/sync-dependabot.sh` generates each repo's
  security-only `dependabot.yml`; `bootstrap.sh` is served raw from `main`.
- `ci.yml` runs on pull requests touching workflows, scripts or `bootstrap.sh`: actionlint, a
  check for empty YAML mappings (they parse locally but GitHub rejects them as a "workflow file
  issue"), and shellcheck.
- A change to a reusable lands on every consumer at once (they track `@main`). Try it from a
  branch first by pointing one caller at `@<branch>`.
- A change to `bootstrap.sh` keeps its rules: readable header, pinned CLI, no secrets, no profile
  edits, nothing installed without asking, no `sudo`. Bumping a Linux tool means its version
  **and** both sha256 (amd64, arm64), taken from the release's own checksums file.

## 🚢 Releases

There is no release pipeline: merging to `main` publishes every reusable (release, docs and
`security.yml`) to the whole fleet immediately, so `main` is the stable line — it only moves
through a reviewed PR that passes the actionlint and parser checks. The `v1` tag is frozen at
2026-09-02 and no longer consumed by the fleet.
