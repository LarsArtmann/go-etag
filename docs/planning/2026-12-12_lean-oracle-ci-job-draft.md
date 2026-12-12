# Lean oracle CI job: validated draft, not yet applied

**Created:** 2026-12-12 · agent session (Lean oracle landing) · backlog basis: `TODO_LIST.md` #11 and
report `docs/status/2026-12-11_18-26_lean-oracle-execution-recovery-spec-bug-and-parser-redesign.md`
(f17, f18, Q3).

`scripts/check-lean-oracle.sh` runs locally and inside `scripts/pre-release-check.sh`. CI does not
run it: the `test` job replays the committed corpus, so a Go change that breaks conformance is
caught, but nothing in CI guards the proofs. A `sorry` in `spec/lean` passes every CI job.

## The job

Paste into `.github/workflows/ci.yml`, before the `policy-vet` job:

```yaml
# The Lean oracle (spec/lean): build the spec, audit its axioms, regenerate
# the conformance corpus and replay it against the Go parser. The `test` job
# already replays the committed corpus; this job also guards the proofs.
# lean-action only installs the toolchain pinned in spec/lean/lean-toolchain
# (elan puts lake and lean on PATH); the script owns every step.
lean-oracle:
  name: Lean oracle
  runs-on: ubuntu-latest
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1

    - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
      with:
        go-version-file: go.mod

    - uses: leanprover/lean-action@ba3fdfe5c4476c925da13bf11a005ddb47e47aee # v1.7.1
      with:
        lake-package-directory: spec/lean
        build: "false"
        test: "false"
        lint: "false"
        use-github-cache: "false"

    - name: Build the spec, audit its axioms, regenerate the corpus, replay it against Go
      run: scripts/check-lean-oracle.sh
```

The job sets no `GOTOOLCHAIN` env on purpose: the script exports `GOTOOLCHAIN=auto` itself, and the
fleet policy demands an exact pin wherever that env is set.

## What was verified, and how

| Claim                                                                                       | Evidence                                                                                                                   |
| ------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| The job is syntactically valid                                                              | `actionlint` exits 0 on `ci.yml` with the job added (scratch copy)                                                         |
| The job satisfies the fleet workflow policy                                                 | `cue vet -d '#CIWorkflow' ./cue-policy .github/workflows/ci.yml` exits 0 against `LarsArtmann/cue-policy` at `f0ed5f51`    |
| The YAML is formatted the way the repo expects                                              | `dprint check .github/workflows/ci.yml` is clean on the scratch copy                                                       |
| `ba3fdfe5c4476c925da13bf11a005ddb47e47aee` is `leanprover/lean-action` v1.7.1               | `gh api repos/leanprover/lean-action/tags`, read 2026-12-12 (v1.7.1 is the latest release, 2026-11-06)                     |
| The action's inputs are spelled like this                                                   | Its `action.yml` at that SHA lists `lake-package-directory`, `build`, `test`, `lint`, `use-github-cache`                   |
| Later steps get `lake` on PATH                                                              | Its `scripts/install_elan.sh` at that SHA appends `$HOME/.elan/bin` to `$GITHUB_PATH`                                      |
| `build`, `test`, `lint` set to `"false"` stop the action from running its own lake commands | Its `scripts/config.sh` at that SHA: each `"false"` skips the corresponding step                                           |
| The action needs a `lake-manifest.json` in `lake-package-directory`                         | Same `config.sh` exits 1 without one; `spec/lean/lake-manifest.json` is tracked                                            |
| The pinned toolchain exists as a release                                                    | `leanprover/lean4` has the tag `v4.35.0` (GitHub API)                                                                      |
| The script itself passes under that toolchain                                               | `scripts/check-lean-oracle.sh` exits 0 locally with nixpkgs `lean4` 4.35.0, also from a fresh clone with no `lake` on PATH |

## What was not verified

The job was never run. No workflow runner is available on the host where it was drafted (no `act`,
no container runtime), so three things rest on the action's documented behaviour rather than on an
observed run: the elan install, the toolchain download, and the elan proxy picking the toolchain
from `spec/lean/lean-toolchain` for the script's `lean --version` check.

Before applying it, the owner decides whether a third-party action that downloads a toolchain fits
the supply-chain policy (report 18-26, Q3). After applying it, watch the first run and move this
file to `docs/planning/archived/`.
