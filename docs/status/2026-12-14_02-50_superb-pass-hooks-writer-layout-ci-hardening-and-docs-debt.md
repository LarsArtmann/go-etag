# Status 2026-12-14 02:50 CET: the pass after v0.6.3 and v0.7.2: two hooks, a smaller writer, harder CI, and the docs debt paid

**Scope.** This report covers the session that began after the report `2026-12-13_20-59` with the
request "Make sure this repo is superb!", then "Also review gh issues", then "Break this down into
multiple actionable steps. Execute and Verify them one step at the time. Repeat until done." It
reports only what that session did and noticed. The code it produced is unreleased; the release of
v0.6.3 and v0.7.2 is the previous report's.

- **Verified at report time, by command:** `docs-gates run .` exit 0 with all ten gates passing,
  51 reports replayed and 0 unharvested open items (run after every batch of edits, the last one
  after this report was written); `docs-gates rows --strict` and `docs-gates rows --bare` clean on
  each of the five archived reports before the move; `dprint check` exit 0 over the repository;
  `erraudit nolint-audit .` in the root module twice, two directives stale without the error audit's
  strictness flags and none stale with them; both negative-test harnesses on a PATH without
  `trash` (`test-check-ci-toolchain: OK`, `test-check-ci-run: OK`, exit 0 each); the tests and
  benchmarks named in a8. `erraudit` in the root module and in `server` reported no violations
  earlier in the session; the release gate repeats it (b2).
- **Verified earlier in the session, durable in the tree:** every commit in sections a2 to a6, each
  named with the file it changed (`git show --stat` for the range `34c4779..f2de0f7`). The benchmark
  and gate logs under `reports/bench/` and in the scratch directory are local evidence.
- **Verified after this report was written:** the release gate, exit 0 (b2); BuildFlow full mode,
  exit 69 on one step that the release clears (b3); the server module once more after the last test
  edit: format clean, lint 0 issues, race tests pass.
- **Not verified:** CI on GitHub for the last three commits, because they are not pushed (b1); every
  consumer repository (rows 1, 26, 48 and 57); the declarations on the pkg.go.dev pages (the pages
  render, the symbol lists were not read); anything under `/tmp` that the stopped subagent left
  (nothing of it was used without a check).
- **Pin:** `git rev-parse --short HEAD` = `f2de0f7`, three commits ahead of origin. The working tree
  carries this report and about twenty uncommitted files: the daemon swept last at 01:52.

**Decisions of the session, taken without asking (veto any of them):**

| Id | Decision                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| -- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D1 | Old report items got **NOT-DO** where nothing is left to carry: the commit-verify check of `2026-11-17_21-46` (session-local), an index file for `docs/status/archived/` (this repository records a bulk archive in the sweep's report), the owner-optional reviews named on 2026-09-24 (optional, nobody asked for them in 51 days), the re-run of billing-blocked CI runs (moot after 26 days), a CI-status appendix to report `2026-11-18_20-02` (stale the day after), and browser-history's hermetic build (that repository's own documented debt). |
| D2 | The item "Add `.buildflow.yml` (or decide against)" of report `2026-09-18_19-49` is **decided against** on three months of green full runs without the file.                                                                                                                                                                                                                                                                                                                                                                                             |
| D3 | "Daemon go-directive root-cause upstream" (report `2026-11-17_22-16`, §f 8) is **Won't implement** for this repository: the owner's ruling of 2026-11-18 made the daemon's rewrite the wanted form.                                                                                                                                                                                                                                                                                                                                                      |
| D4 | Thirteen TODO rows left the list as done: 17, 20, 19, 27, 28, 29, 30, 32, 34, 35, 41, 43 and 44. Each arrow that named one of them was resolved in the same change.                                                                                                                                                                                                                                                                                                                                                                                      |
| D5 | Nineteen rows were added, 45 to 63, each with its evidence; four of them carry work of other repositories that no row owned (56 to 59).                                                                                                                                                                                                                                                                                                                                                                                                                  |
| D6 | The toolchain harness deletes a planted file with `rm -f --` when `trash` is not on the PATH, and only inside its own throwaway clone (commit `a4a793e`). The rule "never `rm`" holds for this machine; a GitHub runner has no `trash`.                                                                                                                                                                                                                                                                                                                  |
| D7 | `.config/metadata.yaml` was put through `dprint fmt`: one list line, four spaces of indentation to two, nothing else. It was the only file outside this session's edits that `dprint check` listed.                                                                                                                                                                                                                                                                                                                                                      |
| D8 | The README benchmark table was left as it is (it describes a released version and its times cannot be re-measured on a loaded machine); row 60 owns the re-measurement.                                                                                                                                                                                                                                                                                                                                                                                  |

## a) FULLY DONE

1. **The three open GitHub issues were read and triaged (no write on GitHub).**
   - #2, "handler Flush abandons ETag generation silently": fixed in the tree by a2; it ships with
     the next release (row 61).
   - #5, "v0.7.0: CHANGELOG section never cut": repaired on 2026-11-18 (retroactive `[0.7.0]`
     section, Release body rebuilt from it); the page still carries its pre-release flag (g3).
   - #6, "Submodule tags missing from the v0.7.0 wave": resolved by the staircases of 2026-11-18 and
     2026-12-13; `entitytag/v0.6.3`, `server/v0.6.3`, `client/v0.6.3`, `metrics/v0.6.3` and `v0.7.2`
     exist. The issue can be closed (g3).
2. **Two hooks for issue #2, with counters.** `ETagConfig.OnFlush func(*http.Request)` fires at most
   once per response when a `Flush` drops the ETag; `ETagConfig.OnHijack func(*http.Request)` fires
   when the handler takes the connection over. Code at `61a0ce1` (`server/config.go`,
   `server/etag.go`), tests at `fd57609` and `301d550` (`server/hooks_streaming_test.go`), example at
   `ee0fe48`, `metrics.Counters` gained `Flushed` and `Hijacked` outside `HitRatio()` at `8f216b7`,
   notes at `8d2a2a9` (`CHANGELOG.md` `[Unreleased]` Added, `FEATURES.md`, `README.md`) and
   `7605919` (`docs/DOMAIN_LANGUAGE.md`). Server lint: 0 issues. Server race tests: pass.
3. **CI is harder to pass by accident** (`0ca384e` and `45ceafb`, `.github/workflows/ci.yml`).
   Every job that uses `setup-go` ends with a step that compares `go env GOVERSION` with the
   workflow's `GO_TOOLCHAIN`; the Vulnerabilities job runs on the exact pin and govulncheck is pinned
   to v1.11.0; the policy job runs the negative tests of both CI checks. The scripts:
   `scripts/check-ci-toolchain.sh` (`9384930`), `scripts/check-ci-run.sh` (`a731c48`, `6c57386`),
   their harnesses (`3ec62d7`, `a4a793e`, `f33a771`). A CI badge and a release badge are at the top
   of the README (`862ef4c`).
4. **The release gate reads CI.** `scripts/pre-release-check.sh` calls `scripts/check-ci-run.sh`
   (`d128e77`): the newest CI run of the commit must have succeeded; a commit with no run yet is a
   notice there and a failure with `CI_RUN_REQUIRED=1`.
5. **Release tooling.** `scripts/consumer-smoke.sh` runs the consumer gates of a release as one
   command (`47cd5a7`, `1e80b47`); `docs/release-playbook.md` names the tag message format and the
   signing key (`4c5cd02`).
6. **The server's per-request writer is smaller than at v0.7.2.** `New` resolves an `ETagConfig`
   once per middleware into `resolvedConfig` (`server/config.go`); `etagWriter` holds per-request
   state only (`server/etag.go`): 80 bytes per request, against 128 at v0.7.2 and the 152 bytes the
   two hooks cost while they were copied into every writer (sizes measured with a temporary test in
   scratch clones of the three trees). `BenchmarkETag` allocates 6.4 percent fewer bytes per request
   than before the change, with the same allocations: 13 for a plain GET, 15 for a 304 match
   (`reports/bench/2026-12-13_benchstat-shared-config.txt`, n=16 each, interleaved; the times moved
   with the machine load and are not evidence). Commits `e93a8b6`, `d0d1f73`, `8385076`, `f2de0f7`;
   `AGENTS.md` and the CHANGELOG say so (`b53d93c`, `9b9463d`, `1c2910e`).
7. **The docs debt is paid.** Five reports moved to `docs/status/archived/` after both row gates
   passed on each; every open item of the five carries a verdict or a route or is an owner question,
   and each file ends with a banner that names what is still open. The old items that the audit counted as harvested only
   because their words appeared on some living line were read too: 18 items in `2026-11-17_21-46`,
   21 in `2026-11-17_22-16`, 12 in `2026-11-18_06-58`, 26 in `2026-11-18_14-26` and 39 in
   `2026-11-18_20-02`, plus the open items of seven archived reports annotated earlier in this
   session and 3 in archived reports that lost their word-overlap when TODO rows left.
   `docs-gates run .`: all ten gates pass, 0 unharvested open items over 50 reports before this one
   existed; cadence from ten live reports to five before this one was written.
   Archive manifest (one line per file):

   | File, now in `docs/status/archived/`                      | Still open, and where it lives                                                                                                                                          |
   | --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
   | `2026-11-17_21-46_buildflow-red-to-green-splits-agents-…` | §f 16 and 17: TODO rows 25 and 8. Everything else has its verdict.                                                                                                      |
   | `2026-11-17_22-16_buildflow-red-to-green-finish-latent-…` | Nine routed items: TODO rows 46, 47, 3, 9, 25 and rows 1 to 8. Two owner questions are unstruck: the parity-gate generalization and three decisions of 2026-11-17 (g4). |
   | `2026-11-18_06-58_dedup-extraction-and-location-pinned-…` | §b, §f and §g: TODO rows 16, 45, 46, 47, 9. Its §f heading is not in the canon shape, so the freshness gate does not read it (e6).                                      |
   | `2026-11-18_14-26_release-v062-v071-staircase.md`         | Nothing. Both tables and all nine items are resolved.                                                                                                                   |
   | `2026-11-18_20-02_release-v062-v071-completion-and-…`     | 28 routed items: TODO rows 1, 57, 58, 48, 9, 4, 26, 56, 3, 59. One owner question is unstruck: patch-form `go` directives fleet-wide (g4).                              |

8. **Small items of archived reports were closed with code.** `TestSpec_MiddlewareUnderConcurrentRequests`
   (`server/concurrency_test.go`): 100 goroutines through one middleware, three kinds of
   `If-None-Match`, passes under the race detector. `BenchmarkParseETag` (5.96 ns/op, 0 allocations)
   and `BenchmarkParseETagList` (227 ns/op, 232 B/op, 4 allocations) in `entitytag/bench_test.go`;
   `BenchmarkHexEncodeUint64` (30.5 ns/op, 16 B/op, 1 allocation) in `server/bench_test.go`.
   `TestNewInvalidConfig_ReturnsFreshInstances` in `server/errors_test.go`. A note in
   `deprecated_test.go` says why `Code` and `Domain` have no shim. These five files were uncommitted
   at report time.
9. **The TODO list is a list of open work again.** 50 rows: 1 to 16, 18, 21 to 26, 31, 33, 36 to 40,
   42, 45 to 63.

## b) PARTIALLY DONE

1. **CI on master is red at origin, and green only by inference locally.** Run 49174972742 on
   `8385076` failed in two jobs: Lint (`server/etag.go`, a gci alignment that was fixed locally
   minutes later) and Workflow Policy (`scripts/test-check-ci-toolchain.sh: line 248: trash: command
   not found`). Both causes are fixed in the tree (`1c2910e`, `a4a793e`, `f2de0f7`), and the
   harnesses pass on a PATH without `trash`. The three commits are not pushed, so GitHub has not
   proven it. ~~Remaining: a push and one read of the run (g2). Effort: S.~~ done — pushed on 2026-12-14 after the second harness got its own fix (`d0674a0`: `HEAD^` does not exist on a one-commit-deep CI checkout); run 49219211099 on `049bb76` concluded success.
2. **The release gate is green on this tree.** `GOTOOLCHAIN=auto bash scripts/pre-release-check.sh`
   from 03:22:51 to 03:25:20 on `f2de0f7` plus the working tree: `ALL LOCAL GATES GREEN.`, exit 0.
   Build, vet and race tests in all five modules; lint 0 issues five times; format clean; the error
   audit with no violation; every `//nolint:erraudit` directive needed; modules verified; the
   toolchain check (`go1.27.5` in 6 of 6 `setup-go` jobs, directive 1.27); the train in sync; the
   Lean oracle (lake build, axiom audit over 504 constants, corpus of 10,489 rows current, 11
   conformance tests); the art-dupl baseline. One notice: "no CI run for f2de0f7 yet: push it, and
   tag only after its run is green" (b1). A first run of the same gate (02:48 to 03:22) exited 1 on
   the server lint step: it read `server/concurrency_test.go` while I was rewriting it (d6).
3. **BuildFlow full mode on the final tree exits 69 on one step that only the release can clear.**
   Second run, 03:27 to 03:28, without the result cache: 131 steps succeeded, 1 failed. The failed
   step is `cqrs-lint`: it loads `metrics` without the workspace, the module resolves `server` at
   v0.6.3, and v0.6.3 has no `OnFlush` or `OnHijack` (`GOWORK=off go build ./...` in `metrics/`:
   `cfg.OnFlush undefined`; `server` and the root module build that way). The hooks put `metrics`
   into this state on 2026-12-13; the staircase clears it when it tags `server/v0.7.0` (row 61),
   and `AGENTS.md` says so now (d9). A first run (03:02 to 03:14) failed two lint steps as well:
   the root module's lint ran into its own timeout on the loaded host, and the new concurrency test
   carried a `makezero` and a `waitgroupgo` warning (fixed; lint is 0 issues in all five modules
   since). Every other line is a standing warning class: 34 `art-dupl` findings,
   `branching-flow` on the hex encoder's index arithmetic, three `lo.*` suggestions (rejected by
   the dependency policy), the two `go-structure-linter` non-fixes, and the three stdlib advisories
   of go1.27.4 (row 9). BuildFlow also logs `unknown flag: --format` from its golangci-lint
   version probe on every run; no step fails on it (row 62). ~~Remaining: one green full run after the release. Effort: S.~~ done — `buildflow --build-mode full` exits 0 on `081c84b` (2026-12-14): 115 of 135 steps, warnings only.

4. **The working tree is uncommitted.** About twenty files, among them the five renames into
   `docs/status/archived/`, `TODO_LIST.md` and the five files of a8. The daemon sweeps on its own;
   I do not commit. done — the daemon committed them as `1c1d141`.

## c) NOT STARTED

1. ~~**The release of the two hooks** (row 61): waits for the owner's go, then for a green CI run on the pushed tree.~~ done — released on 2026-12-14 after the owner's go: `entitytag/v0.7.0` at `c989ae6`, `server/v0.7.0` at `3ac8aff`, `client/v0.7.0` at `628b6ef`, `metrics/v0.7.0` at `3b8dbec`, root `v0.8.0` at `005b794`; every tagged commit had a green CI run, and the consumer gates passed (`docs/release-playbook.md`).
2. **The consumer sweep to v0.6.3 and v0.7.2** (row 26): 21 direct consumers; not touched. Since the release of 2026-12-14 the sweep targets v0.7.0 and v0.8.0: 14 of the 21 direct consumers are bumped and gated locally (TODO row 26 names the seven that are not), and GitHub Actions billing blocked most of their CI runs, so the local gates are the proof.
3. ~~**Writes on GitHub** (g3): closing #6, commenting on #2 and #5.~~ done — #6, #2 and #5 are closed with their evidence; the v0.7.0 Release lost its pre-release flag; the v0.7.1 notes carry a correction line.
4. **The other 48 TODO rows**, the top twenty-one ranked in section f. None was started; the list says why each is open.
5. ~~**The README benchmark table** (row 60): its middleware rows predate v0.7.2.~~ done — measured again on 2026-12-14 on the quiet machine, with the date in the table.

## d) TOTALLY FUCKED UP!

1. **The pushed master fails CI since 2026-12-13 22:50** (run 49174972742). Severity: medium, the
   tree builds and the tests pass; what is red is a formatting check and a policy job. Root cause:
   both faults were written on a machine that has `trash` and a formatter state that was ahead of
   the commit. Mitigation: the fixes exist in `1c2910e`, `a4a793e` and `f2de0f7`; the gap is the
   push.
2. **A negative test assumed this machine.** `scripts/test-check-ci-toolchain.sh` used `trash` to
   delete a planted workflow file; a GitHub runner has no `trash`, so the job that was added to
   prove the check failed on its first run. Fixed at `a4a793e` (D6); proven on a PATH without
   `trash`, not on GitHub (b1).
3. **The audit called 116 open items harvested.** Of the 104 numbered items and 17 table rows that
   were open in the five archived reports, five were on its list; the other 116 passed
   `docs-gates --audit-all` because two or more of their words appeared on one living line (row 21).
   Today each was read: 59 are done (17 of them table rows), 49 are routed to a row, 8 are closed as
   NOT-DO or Won't implement (D1, D3) and 5 carry four owner questions that stay unstruck. An audit
   that passes on word overlap is a green light for work nobody owns.
4. **The host is saturated by other sessions** (load average 140 to 185, 120 of 123 GB in use).
   Link steps took 10 to 25 minutes, a `go run` of the annotation writer hung in
   `futex_do_wait` for 50 minutes next to the same command of another session, and the benchmarks
   moved by 10 to 38 percent between runs. So the annotations were written by hand, one item at a
   time, with the gates run after every batch, and no time is claimed from a benchmark.
5. **The subagent for the docs debt died on the provider's five-hour limit**, after leaving claims
   under `/tmp/work` that were not trusted; one of them (a red DiscordSync CI) was false: its
   latest runs are Dependabot updates, not CI. No provider switch was made.
6. **My own faults in this stretch.** The first version of the shared-configuration writer lost
   context on one error path (`context_loss`, caught by erraudit, fixed before any commit was
   read as green). Three annotation scripts assumed the wrong line shape and stopped on their own
   assertion before writing; one verdict named a CI run as proof of a policy job before the run was
   looked up (it was right). Two commands of mine were blocked by guards (`rm -rf`,
   `git checkout`); both had an allowed form. Then, at the end: a scripted rewrite of the new
   concurrency test left two braces behind, and I started the release gate before I had looked at
   the file; the gate linted it half-rewritten and exited 1 after 33 minutes (b2). The second run
   is the one that counts.
7. **The README benchmark table is stale and was stale before today** (row 60): 1192 and 1232
   bytes for the two middleware rows, where the tree allocates 1160 and 1200. Fixed on 2026-12-14 (c5).
8. **The release of 2026-12-13 is 18 commits named `chore: auto-commit N changed file(s)`** (row
   38), and the daemon's message endpoint still refuses (row 39).
9. **The hooks made `metrics` unbuildable without the workspace, and a day passed before anything
   said so.** Severity: low for consumers (nothing published changed), higher for the process: the
   release gate and CI build in workspace mode, so the only step that loads packages hermetically,
   BuildFlow's `cqrs-lint`, was the one to find it, and only because the full mode ran at the end.
   Root cause: an API that a dependent uses lands in the tree before the staircase tags its module.
   Mitigation: the fact is in `AGENTS.md` now; row 63 would make the release gate announce it. Cleared by the v0.7.0 staircase on 2026-12-14.

10. **A scripted edit put one report's text into another report's file (2026-12-14, the release
    session).** done — while this report's arrows were re-pointed to a renamed backlog row, this
    file briefly held the text of the report `2026-12-13_20-59` (commit `3fdfcf2`, local only at
    the time). Restored from `7c2f4d7` before the push. The docs gates caught it: the wrong file
    failed on items it never held, and its first line named the other report. Root cause not
    found; the same script form, run on scratch copies, behaved. Lesson: one file per script, and
    read the first line back after every write.

## e) WHAT WE SHOULD IMPROVE! (what I forgot, what I could have done better)

1. **Push-worthy fixes must not wait hours behind an unpushed tree.** The session continued for
   three hours on commits that fixed a red CI without saying so to the owner at once. The fix is
   behavior, not code: say it in the same turn (g2).
2. **A negative test runs where its subject runs.** A harness that proves a CI job belongs in that
   job, and its first local run should be on the runner's tool set, not the developer's.
3. **audit-all's word-overlap harvest** (row 21) is the reason 116 items looked owned.
4. **`docs-gates purge` collects partly struck rows** (row 55): rows 4 and 6 would have been dropped
   by `--apply` with a "SAFE to land" line. Rows were removed one by one instead.
5. **A status report older than three weeks is archived on the day the cadence gate says so**, not
   with the next big session: five reports waited 27 days and cost 116 verdicts in one stretch (the
   cadence gate exists; the session that saw it red went for the release instead).
6. **Heading shape decides visibility.** Report `2026-11-18_06-58` spells its section `## §f Next
   candidates`; the freshness gate reads `## f)` only, so twelve items of that report were invisible
   to every audit until today. The tool warns; nobody read the warning (the battery prints 19 such
   lines for archived files).
7. **erraudit rule worth a line where the next writer looks:** a local variable that is read on the
   way to an error return becomes context and must appear in the error; read the struct field
   directly in such a branch. It is in this report only; `AGENTS.md` is two lines from its cap
   (row 24).
8. **The README table should carry the date of its measurement**, so that a reader can tell a stale
   number from a current one (row 60).
9. **A running gate freezes the tree.** No Go edit between the start of the release gate and its
   exit; edits wait, or the run is thrown away. d6 is what it costs.
10. **The release gate should say what only a full run says now** (row 63): a hermetic build per
    module, as a notice that names the module.

## f) Top things to get done next (ranked; each has its row)

~~1. **Release the two hooks** as nested v0.7.0 and root v0.8.0, after a green CI run on the pushed tree.~~ Impact: High. Effort: S. Category: Release. Done on 2026-12-14.
**→ routed to TODO_LIST, the "Release the two new hooks" row**
2. **Sweep the consumers to v0.6.3 and v0.7.2.** The parser fix is in every consumer's interest. Since the release of 2026-12-14 the sweep targets v0.7.0 and v0.8.0.
Impact: High. Effort: L. Category: Bug.
**→ routed to TODO_LIST, the "Consumer sweep to v0.7.0 and v0.8.0" row** (re-pointed on 2026-12-14, when the row's title changed with the new release)
3. **Fix the daemon's message endpoint.** Every commit is a heuristic one until then.
Impact: High. Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "(repo: pma) LLM endpoint refused: every commit is a heuristic one" row**
4. **Record the fleet lesson about train bumps under a build-gated daemon.**
Impact: High. Effort: S. Category: Documentation.
**→ routed to TODO_LIST, the "(repo: crush-config) Fleet lesson: train bumps under a build-gated daemon" row**
5. **Decide whether the parser leniencies D2 and D3 are contract or debt.** Owner decision.
Impact: High. Effort: S. Category: Feature.
**→ routed to TODO_LIST, the "are the parser leniencies D2 and D3 contract or debt" row**
6. **Protect the tags with a ruleset.** Impact: Medium. Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "Tag protection ruleset" row**
7. **Close GO-2026-6859 beyond the CI pin.** Impact: Medium. Effort: M. Category: Bug.
**→ routed to TODO_LIST, the "GO-2026-6859 / CVE-2026-97054" row**
8. **Add a CI job for the art-dupl clone gate.** The gate was red for a day and only a full run
found it. Impact: Medium. Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "CI job for the art-dupl clone gate" row**
9. **Add a CI job for the Lean oracle.** Impact: Medium. Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "CI job for the Lean oracle" row**
10. **Settle the commit message policy for releases under the daemon.** Impact: Medium. Effort: S.
Category: Quality.
**→ routed to TODO_LIST, the "Commit message policy for releases under the daemon" row**
11. **Update the go-release skill for a build-gated commit daemon.** Impact: Medium. Effort: S.
Category: Documentation.
**→ routed to TODO_LIST, the "(repo: SKILLS) Update the go-release skill for a build-gated commit daemon" row**
12. **Commit a script for one staircase step.** Impact: Medium. Effort: M. Category: Quality.
**→ routed to TODO_LIST, the "A script for one staircase step" row**
13. **Commit a list of the direct consumers.** Impact: Medium. Effort: M. Category: Documentation.
**→ routed to TODO_LIST, the "A committed list of the direct consumers" row**
14. **Finish the consumer follow-ups of the v0.6.0 sweep.** Impact: High. Effort: M. Category: Bug.
**→ routed to TODO_LIST, the "Consumer follow-ups from the v0.6.0 sweep" row**
15. **Root-cause the GOMODCACHE read-only-dir corruption.** Impact: Medium. Effort: M. Category: Bug.
**→ routed to TODO_LIST, the "Root-cause the GOMODCACHE read-only-dir corruption" row**
16. **File the two tool findings upstream:** the flagless nolint-audit verdict and dprint's code-span
spacing. Impact: Low. Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "File the flagless nolint-audit false-stale verdict upstream" row and the "File the code-span spacing behaviour upstream" row**
17. **Fix audit-all's word-overlap harvest and purge's partly struck rows** in the docs-gates
repository. Impact: Low. Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "audit-all counts an old item" row and the "`purge` collects rows that are only partly struck" row**
18. **Track the evidence files the repository cites.** The gate and the CHANGELOG name files that
git ignores. Impact: Low. Effort: S. Category: Cleanup.
**→ routed to TODO_LIST, the "Track the evidence files the repo cites" row**
19. **Decide what leaves `AGENTS.md` before the next line breaks the gate.** Impact: Low. Effort: S.
Category: Documentation.
**→ routed to TODO_LIST, the "AGENTS.md at 219 of 220 lines" row**
~~20. **Re-measure the README benchmark table on a quiet machine.**~~ Impact: Low. Effort: S. Done on 2026-12-14.
Category: Documentation.
~~**→ routed to TODO_LIST, the "Re-measure the README benchmark table on a quiet machine at the next release" row**~~ (done on 2026-12-14; the row left the list)
21. **Make the release gate announce a dependent that needs an unreleased sibling.** Impact: Low.
Effort: S. Category: Quality.
**→ routed to TODO_LIST, the "Make the release gate announce a dependent that needs an unreleased sibling" row**

## g) Questions I cannot answer myself

1. **Release the hooks now?** `OnFlush` and `OnHijack` grow the server API, so the next release is
   nested v0.7.0 and root v0.8.0 (a new minor, like v0.6.0 and v0.7.0). The tree is ready apart from
   b2 and b3. I did not start a release, because a release is the owner's call. Answered on 2026-12-14 ("do all you think is right"): released.
2. **May I push?** Three commits that fix the red CI are local (`1c2910e`, `a4a793e`, `f2de0f7`), and
   the daemon's sweep of this report will add more. I do not push unless asked. Say "push" and I
   push and read the run; otherwise the daemon's next push is the proof. Answered on 2026-12-14: pushed.
3. **May I write on GitHub?** Closing #6 (resolved by two staircases), a comment on #2 (fixed in
   the tree, ships with the next release) and one on #5 (repaired on 2026-11-18), and: should the
   v0.7.0 Release lose its pre-release flag, or stay as it was created? Answered on 2026-12-14: all three issues are closed, the v0.7.0 Release lost its pre-release flag, and the v0.7.1 notes carry a correction line.
4. **Four ratifications are carried in the banners of the archived reports:** (a) the parity gate
   lets CI pins run ahead of the `go` directive (generalized on 2026-11-17, every release since ran
   through it, nobody ratified it in words); (b) three decisions of 2026-11-17 (govulncheck routed,
   a lesson treated as landed, `SC2086` directives); (c) normalizing patch-form `go` directives
   fleet-wide to `go 1.27`; (d) my D1 to D3 above.
5. **Commit messages under the daemon** (row 38): should a release be one descriptive commit per
   change, written by hand, as `2dd4ffb` was, or are heuristic commits accepted and the release
   notes are the account?
