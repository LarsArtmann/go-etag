# Status 2026-12-13 20:59 CET: v0.6.3 and v0.7.2 released, the CI toolchain pin was dead for three months, self-review

**Scope.** This report covers the release session of 2026-12-13 (about 10:40 to 15:55 CET, the
request "New release?"; its first commit is the CHANGELOG cut at 14:34) and a self-review of it. It
reports only what that session did and noticed. The work before it is in the reports
`2026-12-13_01-00` and `2026-12-13_10-24`.

- **Verified at report time, by command:** everything in sections d4, e1 and a12
  (`docs-gates run .` three times, at 20:57, 21:02 and 21:09), the release and CI state in a2
  (`gh api repos/LarsArtmann/go-etag/releases/latest`, `gh run list --workflow CI --branch master`),
  the subtree equality in a5 (`git ls-tree -r <tag> -- <module> | sha1sum`), and the commit-to-file
  map behind every hash below (`git show --stat` for all 18 commits).
- **Verified earlier in the session, durable on GitHub:** the five tags, the CI run ids in a2 and
  the Release. The local log files of the gate and of the mutant runs (`gate-1` to `gate-7`,
  `ci-1` to `ci-9`) were in the scratch directory and are trashed; those claims rest on the
  session's memory, the run ids do not.
- **Not verified:** BuildFlow full mode after the release (not run since the morning); the
  pkg.go.dev pages of the new versions; every consumer repository (none was touched); the number of
  direct consumers (152 `go.mod` files were counted, the direct ones were not); whether Dependabot
  opened pull requests anywhere after the tags; anything about the Lean oracle after the release
  (the gate ran it green twice, nothing else).
- **Pin:** `git rev-parse --short HEAD` = `723981c` when this report was started (20:55), in sync
  with origin. The edits made while it was written were swept by the auto-commit daemon (`dc5cb8e`,
  `47ea25a`): the README sentence of a9, one re-pointed arrow in report `2026-12-13_10-24`,
  TODO_LIST rows 19 and 27 to 44, and ROADMAP theme 6. None of that is pushed.

**Decisions of the session, taken without asking (veto any of them):**

| Id     | Decision                                                                                                                                                                                                  |
| ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| DEC-14 | Patch versions: nested train v0.6.3, root v0.7.2. A nested v0.7.0 was rejected: it collides with the historical root `[0.7.0]` section and over-signals two bug fixes.                                    |
| DEC-15 | The release went out with one require per staircase step, not with the playbook's one cut commit, because the auto-commit daemon never commits the all-at-once tree. Playbook and `AGENTS.md` say so now. |
| DEC-16 | The CI toolchain pin was repaired inside the release: one workflow-level `GO_TOOLCHAIN` and a pin step after every `setup-go` step.                                                                       |
| DEC-17 | The pin check became its own script with negative tests after the root tag, not before, to keep the gate stable while the staircase ran.                                                                  |
| DEC-18 | I pushed master and the five tags myself, because that is the release that was asked for. No issue, pull request, workflow dispatch or Release was created or edited.                                     |
| DEC-19 | TODO_LIST rows 17 and 20 are struck in place with their done notes, not purged: purging them would stale two arrows in report `2026-12-13_01-00`.                                                         |
| DEC-20 | Eighteen new TODO_LIST rows and one ROADMAP theme hold the findings of this report.                                                                                                                       |

## a) FULLY DONE

- **a1. The release exists.** Five signed annotated tags, each created with `git tag -a` and pushed:

  | Tag                | Commit    | Tagged file change                                  | CI on that commit  | Tag run            |
  | ------------------ | --------- | --------------------------------------------------- | ------------------ | ------------------ |
  | `entitytag/v0.6.3` | `5b7596d` | none (its `go.mod` was already final)               | 49118322612, green | green              |
  | `server/v0.6.3`    | `1f9da6d` | requires entitytag v0.6.3 (`012aba9`: go.work line) | 49119222062, green | green              |
  | `client/v0.6.3`    | `e1ea884` | requires entitytag v0.6.3                           | 49119704544, green | green              |
  | `metrics/v0.6.3`   | `d901569` | requires server v0.6.3 (`7396f35`: its `go.mod`)    | 49120088546, green | green              |
  | `v0.7.2` (root)    | `a988131` | requires server v0.6.3; go.work back to one version | 49121147988, green | 49121565180, green |

  The GitHub Release v0.7.2 is Latest, not a draft, not a pre-release (`release.yml` run
  49121565122). Its body is the `[0.7.2]` section of `CHANGELOG.md`, compared line by line: 23 lines,
  three `###` sections, no difference.
- **a2. Master is green after the release.** CI runs 49121624721 (`b999106`), 49123714540
  (`fa590f3`) and 49124182080 (`723981c`, read again at report time): six jobs, all `success`.
- **a3. The Vulnerabilities job is green again.** Root cause: `actions/setup-go` exports
  `GOTOOLCHAIN=local`, which overrides any job-level value, so the job-level pins in `ci.yml` had
  never taken effect (2026-09-11 to 2026-12-13). Evidence: run 43686258708 of 2026-11-15 shows
  `GOTOOLCHAIN='local'` and `go version go1.27.4` in every job, under a job-level pin of go1.27.4
  that only coincided with what `setup-go` installed. Fix in `fb3239d`. First green run: 49117618073
  on `32ad874`, after four red ones since 2026-12-11.
- **a4. The pin check is a script with negative tests.** `scripts/check-ci-toolchain.sh` holds five
  facts per workflow file that uses `setup-go`; the release gate calls it since `6ec2bbd`.
  `scripts/test-check-ci-toolchain.sh` clones the committed HEAD, plants seven faults one at a time
  and demands the check's own failure for each: ten PASS lines on `6ec2bbd`. shfmt and shellcheck
  are clean on both.
- **a5. The module sources are identical across the staircase.** The `git ls-tree` hashes of the
  `server`, `client` and `metrics` subtrees (without `go.mod` and `go.sum`) are the same in
  `entitytag/v0.6.3` and in each module's own tag (checked at 20:57).
- **a6. Every consumer gate passed for all five versions.** The proxy `.info` hash equals the tag
  commit each time. Each version was then downloaded from git (`GOPROXY=direct`, no `go.sum`,
  `GONOSUMDB` empty) and verified against sum.golang.org: `entitytag` `h1:7hn2bYyJ…`, `server`
  `h1:WPlZkOcI…`, `client` `h1:HrCjEgyp…`, `metrics` `h1:IYQKQjKz…`, root `h1:9XpIaXSF…`. A clean
  room (fresh module cache, proxy.golang.org, sum.golang.org) ran one program per module: the
  entitytag and server programs print `true false`, where v0.6.2 prints `false true`.
- **a7. Nothing in the sibling repositories needs a migration.** 16 non-test call sites in 8
  repositories (cqrs-htmx 4, cqrs-htmx-w3 4, go-cqrs-lite 2, go-cqrs-lite-issues 2, webphone,
  pim-sync, PapDashboard, CV 1 each), all `MatchesIfNoneMatch(tag, <request header>)`, and no call
  to `MatchesIfMatch` or `ParseETagList` outside this repository. The Upgrade note of `[0.7.2]`
  says so.
- **a8. The local gate was green at both ends of the staircase.** On `5b7596d` before the first tag
  (with the `go work sync` deferral), and on `a988131` after the root step, with `go work sync`
  real. On `fa590f3` again, with the new script's OK line.
- **a9. The living docs describe the release.** `CHANGELOG.md` cut in `916db54`. `AGENTS.md` lines
  29, 63, 205, 209, 217 and 219 (`5b7596d`, `0a6357a`, `34f0efc`, `fa590f3`). `docs/release-playbook.md`
  steps 2 and 4 and the validation bullet (`a33a705`, `723981c`). The README sentence "are the same
  commit" was wrong since v0.6.2 and is corrected (report time).
- **a10. TODO_LIST and ROADMAP carry the open work.** Rows 17 and 20 struck with done notes,
  row 26 added, row 24 retitled, row 19 counted again, rows 27 to 44 new, ROADMAP theme 6.
- **a11. The scratch directory is gone.** `/home/lars/scratch/etag-release` (340 MB) and
  `~/.cache/etag` are trashed.
- **a12. The docs freshness gate is green again.** It went red at 20:57, after I retitled row 24
  without re-pointing the arrow that quotes it; the arrow in report `2026-12-13_10-24` names the
  row's current title now.

## b) PARTIALLY DONE

- **b1. Consumers.** The release is on the proxy; every consumer still requires v0.6.2 or v0.7.1.
  Open: the sweep over 152 `go.mod` files. Blocker: none, the scope is question 2. Effort: L
  (TODO_LIST row 26).
- **b2. The toolchain pin.** Its shape is checked; no CI step proves that a job really runs on the
  pinned Go. Open: one asserting step per job. Blocker: none. Effort: S (row 28).
- **b3. Negative tests.** The toolchain harness is committed and green. It runs by hand only, the
  release gate runs neither harness, and the Lean harness has no CI job. Blocker: none for rows 30
  and 11; the owner's answer for the Lean job. Effort: S (rows 30, 11).
- **b4. Release procedure docs.** Playbook and `AGENTS.md` are current. The go-release skill in the
  SKILLS repository still teaches one commit for every require, and the playbook's "Release commit
  style" line (`chore(release): cut CHANGELOG`) cannot be met under the daemon. Blocker: question 1
  for the second. Effort: S (rows 36, 38).
- **b5. TODO hygiene.** Rows 17 and 20 are done and still listed, struck. Open: resolve their
  source items in report `2026-12-13_01-00`, then purge. Blocker: none. Effort: S (row 35).
- **b6. The release's commit history.** The content is right; the 18 messages are not. Not
  repairable: master is pushed and a force push is not allowed. Effort: S for the policy (row 38).
- **b7. Release evidence.** Tags and run ids are durable. The local logs of the gate runs and of the
  seven-mutant validation of the first gate rewrite are trashed, so that validation is a remembered
  claim. Open: a release record in the repository (ROADMAP, "A release record per version").
- **b8. The toolchain on this machine.** CI runs go1.27.5; `GOTOOLCHAIN=auto` here still resolves
  go1.27.4. Unchanged, TODO_LIST row 9. Blocker: the fleet-wide toolchain bump. Effort: M.

## c) NOT STARTED

- **c1. The consumer sweep** (row 26). Not started on purpose: a cross-repository change that
  needs the owner's scope.
- **c2. CI badges in the README** (row 27). Not started: found at report time.
- **c3. An asserting toolchain step in CI** (row 28), **the govulncheck pin** (row 29), **the
  harness in CI** (row 30). Found while reading `ci.yml`; all three are small.
- **c4. A list of the direct consumers** (row 31) and **committed clean-room programs** (row 32).
- **c5. A script for one staircase step** (row 33) and **CI green as a gate input** (row 43).
- **c6. Tag format and signing key** (row 34), **a tag protection ruleset** (row 42).
- **c7. The lesson for the fleet and the go-release skill** (rows 37, 36), **the v0.7.1 notes**
  (row 40), **a BuildFlow full run** (row 41), **pkg.go.dev** (row 44).
- **c8. The older backlog**, untouched by the session: TODO_LIST rows 1 to 16, 18, 19, 21, 22, 23,
  24 and 25, and the ROADMAP themes 1 to 5.

## d) TOTALLY FUCKED UP!

- **d1. The release has no readable history.** 18 commits from `916db54` to `723981c`, every
  message `chore: auto-commit N changed file(s) (heuristic)`. Severity: no user impact; anyone who
  reads `git log` for this release learns nothing from it. Root cause: the harness forbids the agent
  to commit, and the daemon's message endpoint was refused. Mitigation: `CHANGELOG.md` and the
  playbook's hashes carry the story. Not fixable without a force push. TODO_LIST row 38.
- **d2. A gate that could not fail, for three months.** The parity gate compared job-level pins
  that had never worked, and stayed green. The v0.7.1 release note says the pin raise closed
  GO-2026-6859; that was wrong, and the Release body on GitHub still says it. Fixed on master
  (`fb3239d`, `32ad874`, `6ec2bbd`); the `[0.7.2]` note corrects the claim. TODO_LIST row 40.
- **d3. CI was red for two days and nobody saw it.** Four red runs since 2026-12-11: 48805460696,
  48839095050, 49023424377, 49092112414. I found it in the gate phase, minutes before the first
  tag. Fixed; nothing signals the next red run (rows 27, 43).
- **d4. `docs-gates run .` is red on two gates, both older than this session.** `audit-all`:
  19 unharvested lines printed at 21:02 and 21 at 21:09; the printed count moves whenever a new
  line shares words with an old item (TODO_LIST row 21), row 19 counts 23 real open items.
  `cadence`: 9 unarchived reports before this one, the oldest 26 days old against a 21-day
  threshold; this report is the tenth. `freshness`, `annotate`, `routing`, `stub`, `citations`,
  `stamps`, `vocabulary` and `agents` pass. TODO_LIST row 19.
- **d5. The tagged tree `a988131` is not master's best.** Its `AGENTS.md` still says the requires
  move "TOGETHER, in the same commit" and its gate still carries the inline pin check without
  committed negative tests. Tags are immutable; the sources consumers build are right. Cosmetic.
- **d6. `AGENTS.md` is at 219 of 220 lines.** One line of headroom (row 24).
- **d7. The daemon writes heuristic commits in every repository** while its message endpoint at
  127.0.0.1:52625 refuses connections. This is the environment, not this repository, and it keeps
  damaging history everywhere until it is fixed (row 39).

## e) WHAT WE SHOULD IMPROVE! (what I forgot, what I could have done better)

- **e1. Forgot: a retitled row stales its arrows.** I changed the title of TODO_LIST row 24 from
  218 to 219 lines without looking for arrows that quote it. The freshness gate caught it at report
  time; one arrow is re-pointed. The rule is written in the docs-health skill; I did not apply it.
- **e2. Forgot: read CI before working.** I did not read `gh run list` or the dispatch queue at the
  start of the session. CI had been red for two days; I met it in the gate phase.
- **e3. Forgot: run the repo's own gates after the release.** BuildFlow full mode and `docs-gates`
  were not run after 15:50; the README sentence stayed wrong for five hours.
- **e4. Better: amend before pushing.** I pushed each staircase commit within minutes to get its CI
  run going. With the heuristic names that made the history permanent. The right order is: amend,
  then push.
- **e5. Better: negative tests before the cut.** The pin check got its tests after the root tag. I
  chose that to keep the gate stable during the staircase; the price is d5.
- **e6. Better: do not write test programs from memory.** The five clean-room programs were wrong
  three times (one wrong expectation, two wrong import aliases) before they proved anything.
- **e7. Better: filter run lists.** `gh run watch` on the newest run once watched a Dependabot run.
  Filter by workflow and head commit.
- **e8. Better: spend less context on waiting.** The session ran out of context twice (264 messages
  compacted, then interrupted). Sleeping inside the turn and polling cost context; a background
  watch and a note on disk cost little. The scratch notes are what made the resume possible.
- **e9. Improve the gate.** It cannot see CI (row 43), it runs no negative tests (row 30), and it
  compares the pin's shape, not its effect (row 28).
- **e10. Improve the staircase.** One step is seven typed commands, and the daemon can sweep between
  two of them (row 33). The consumer gates need five programs that exist only in a scratch
  directory (row 32).
- **e11. Improve the evidence.** Release evidence lives in scratch and dies there (ROADMAP, "A
  release record per version").
- **e12. Improve the lists.** Done rows stay in the TODO list (row 35); tag messages differ from
  release to release (row 34).

## f) Top things to get done next (ranked; each has its row or its line)

1. **Sweep the consumers to v0.6.3 and v0.7.2.** The fix is on the proxy; 152 `go.mod` files still
   require an older version. Impact: High. Effort: L. Category: Bug.
   **→ routed to TODO_LIST, the "Consumer sweep to v0.7.0 and v0.8.0" row** (re-pointed on 2026-12-14, when the row's title changed with the new release)
2. **Restore the daemon's message endpoint.** Every repository gets heuristic commits until then.
   Impact: High. Effort: S. Category: Quality.
   **→ routed to TODO_LIST, the "LLM endpoint refused: every commit is a heuristic one" row**
3. ~~**Put CI and release badges in the README.** A red run must be visible without `gh`.
   Impact: High. Effort: S. Category: Documentation.~~ done at `862ef4c`
   ~~**→ routed to TODO_LIST, the "CI and release badges in the README" row**~~ (that row is done and left the list)
4. ~~**Assert the running Go version in every CI job.** Shape is not effect.
   Impact: High. Effort: S. Category: Quality.~~ done at `0ca384e`, `45ceafb` (a step at the end of every `setup-go` job compares `go env GOVERSION` with the pin)
   ~~**→ routed to TODO_LIST, the "Assert the running toolchain in CI" row**~~ (that row is done and left the list)
5. **Decide whether the parser leniencies D2 and D3 are contract or debt.** Open since 2026-12-12;
   the release notes call the behavior a fix.
   Impact: High. Effort: S. Category: Feature.
   **→ routed to TODO_LIST, the "are the parser leniencies D2 and D3 contract or debt" row**
6. **Finish the consumer follow-ups of the v0.6.0 sweep.** Vendor hashes, go-github-kit's nix lane,
   the billing failure on GitHub Actions. Impact: High. Effort: M. Category: Bug.
   **→ routed to TODO_LIST, the "Consumer follow-ups from the v0.6.0 sweep" row**
7. **Record the fleet lesson about train bumps under a build-gated daemon.** Every multi-module
   repository will hit the same held commit. Impact: High. Effort: S. Category: Documentation.
   **→ routed to TODO_LIST, the "Fleet lesson: train bumps under a build-gated daemon" row**
8. ~~**Clear the docs-gates debt.** Archive the reports of 2026-11-17 and 2026-11-18 and give each of
   the 23 old items a verdict. Impact: Medium. Effort: M. Category: Documentation.~~ done 2026-12-14 (the five reports are archived with a live-remainder banner each, and every open item carries its verdict or its route; `docs-gates run .` passes all ten gates with 0 unharvested items over 50 reports)
   ~~**→ routed to TODO_LIST, the "Docs-gates debt" row**~~ (that row is done and left the list)
9. **Add a CI job for the Lean oracle.** The negative tests of that gate run by hand only.
   Impact: Medium. Effort: S. Category: Quality.
   **→ routed to TODO_LIST, the "CI job for the Lean oracle" row**
10. **Close GO-2026-6859 beyond the CI pin.** The local toolchain is still go1.27.4.
    Impact: Medium. Effort: M. Category: Bug. Since the release of 2026-12-14 the sweep targets v0.7.0 and v0.8.0.
    **→ routed to TODO_LIST, the "GO-2026-6859 / CVE-2026-97054" row**
11. **Decide the commit message policy for releases under the daemon.** Question 1.
    Impact: Medium. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Commit message policy for releases under the daemon" row**
12. **Update the go-release skill for the build-gated daemon.** It still teaches the all-at-once
    bump. Impact: Medium. Effort: S. Category: Documentation.
    **→ routed to TODO_LIST, the "Update the go-release skill for a build-gated commit daemon" row**
13. ~~**Run BuildFlow in full mode after the release.** Not run since the morning.
    Impact: Medium. Effort: M. Category: Quality.~~ done (the full runs of 2026-12-13 were green apart from the two docs-gates findings, exit 69; those cleared on 2026-12-14; the run on the final tree is recorded in the report of 2026-12-14)
    ~~**→ routed to TODO_LIST, the "BuildFlow full run after the release" row**~~ (that row is done and left the list)
14. ~~**Pin govulncheck.** `@latest` can turn CI red without a change here.
    Impact: Medium. Effort: S. Category: Security.~~ done at `0ca384e`, `45ceafb` (govulncheck pinned to v1.11.0; the job runs on the exact pin)
    ~~**→ routed to TODO_LIST, the "Pin govulncheck in CI" row**~~ (that row is done and left the list)
15. ~~**Run the toolchain negative tests in CI.** Seconds of runtime, a fault less to miss.
    Impact: Medium. Effort: S. Category: Quality.~~ done at `0ca384e`, `a4a793e` (both negative-test harnesses run in the policy job; the second commit lets the toolchain harness run on a runner without `trash`)
    ~~**→ routed to TODO_LIST, the "Run the toolchain negative tests in CI" row**~~ (that row is done and left the list)
16. ~~**Let the release gate read CI.** Green locally was not green on GitHub.
    Impact: Medium. Effort: S. Category: Quality.~~ done at `a731c48`, `d128e77` (`scripts/check-ci-run.sh`; the release gate calls it)
    ~~**→ routed to TODO_LIST, the "CI green as an input to the release gate" row**~~ (that row is done and left the list)
17. **Commit one script for a staircase step.** Seven typed commands, one sweep of the daemon in
    between. Impact: Medium. Effort: M. Category: Quality.
    **→ routed to TODO_LIST, the "A script for one staircase step" row**
18. ~~**Commit the clean-room programs of the consumer gates.** Rewritten and wrong at every release.
    Impact: Medium. Effort: M. Category: Quality.~~ done at `47cd5a7` (`scripts/consumer-smoke.sh`)
    ~~**→ routed to TODO_LIST, the "Committed clean-room programs for the consumer gates" row**~~ (that row is done and left the list)
19. **Commit a list of the direct consumers.** Row 1 says 21; nobody counted.
    Impact: Medium. Effort: M. Category: Documentation.
    **→ routed to TODO_LIST, the "A committed list of the direct consumers" row**
20. **Protect the tags with a ruleset.** Immutability is a sentence today.
    Impact: Medium. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Tag protection ruleset" row**
21. **Decide what leaves `AGENTS.md` before the next line breaks the gate.**
    Impact: Medium. Effort: S. Category: Documentation.
    **→ routed to TODO_LIST, the "AGENTS.md at 219 of 220 lines" row**
22. **Compare `docs/rfc9111-conformance.md` with the canonical RFC 9111 text.**
    Impact: Medium. Effort: S. Category: Documentation.
    **→ routed to TODO_LIST, the "RFC 9111 conformance doc against the canonical text" row**
23. **Triage the BuildFlow warnings that nobody gates on.** About 100 per run.
    Impact: Medium. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Triage the BuildFlow warnings that nobody gates on" row**
24. **Keep the two negative-test harnesses in one shape.** Shared clone and cleanup, a directory of
    their own under the cache. Impact: Low. Effort: S. Category: Cleanup.
    **→ routed to TODO_LIST, the "Harness follow-ups" row**
25. **Fix the BuildFlow result cache that reports a false clean.**
    Impact: Low. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Result-cache false-clean" row**
26. **Fix audit-all's word-overlap harvest in the docs-gates repository.**
    Impact: Low. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "audit-all counts an old item" row**
27. ~~**Write the tag message format and the signing key into the playbook.**
    Impact: Low. Effort: S. Category: Documentation.~~ done at `4c5cd02` (`docs/release-playbook.md`)
    ~~**→ routed to TODO_LIST, the "Tag message format and signing key in the playbook" row**~~ (that row is done and left the list)
28. ~~**Purge the two struck TODO rows** after their source items are resolved.
    Impact: Low. Effort: S. Category: Cleanup.~~ done 2026-12-14 (rows 17 and 20 left the list after their source items were resolved)
    ~~**→ routed to TODO_LIST, the "Purge the two struck TODO rows" row**~~ (that row is done and left the list)
    ~~29. **Correct the v0.7.1 release notes** if the owner wants the old Release touched.~~ done on 2026-12-14: a correction line is appended to the v0.7.1 Release notes.
    Impact: Low. Effort: S. Category: Documentation.
    ~~**→ routed to TODO_LIST, the "Correct the v0.7.1 release notes" row**~~ (done on 2026-12-14; the row left the list)
29. ~~**Look at the pkg.go.dev pages of the new versions once.**
    Impact: Low. Effort: S. Category: Documentation.~~ done 2026-12-14 (the pages of root v0.7.2 and of the four nested v0.6.3 modules render, each published Dec 13, 2026; every nested page carries the banner "not in the latest version of its module" while the root shim runs one minor ahead)
    ~~**→ routed to TODO_LIST, the "pkg.go.dev rendering of the new versions" row**~~ (that row is done and left the list)
30. **Finish the test, benchmark and fuzz batch** (benchstat tables, the no-drift proof, the 6466
    ns/op outlier). Impact: Medium. Effort: M. Category: Quality.
    **→ routed to TODO_LIST, the "Test/bench/fuzz batch" row**
31. **Settle the CI and owner-posture batch** (erraudit in CI, the blocking default).
    Impact: Medium. Effort: M. Category: Quality.
    **→ routed to TODO_LIST, the "CI + owner-posture batch" row**
32. **Finish the workflow and repository automation items** of the 2026-11-18 report.
    Impact: Medium. Effort: M. Category: Quality.
    **→ routed to TODO_LIST, the "Workflow + repo automation" row**
33. **Write the documentation tier** (README sections, the CDN note, the conformance doc).
    Impact: Medium. Effort: M. Category: Documentation.
    **→ routed to TODO_LIST, the "Docs tier: README" row**
34. **Measure the corpus at length 5 and 6.** Impact: Low. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Corpus size: measure" row**
35. **Prove the salvage result for whole list values in Lean.**
    Impact: Low. Effort: M. Category: Feature.
    **→ routed to TODO_LIST, the "Lean: a decomposition theorem for whole list values" row**
36. **Track the evidence files the repository cites.** `reports/` is ignored.
    Impact: Low. Effort: S. Category: Documentation.
    **→ routed to TODO_LIST, the "Track the evidence files the repo cites" row**
37. **Record the scratch-directory lesson in the crush-config repository.**
    Impact: Low. Effort: S. Category: Documentation.
    **→ routed to TODO_LIST, the "Cross-project lesson: an agent's scratch directory" row**
38. **Find out what cleans `/tmp` on this host.** Impact: Low. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Find out what cleans" row**
39. **Review the `policy-vet` job after 30 days.** Impact: Low. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "30-day signal/noise review" row**
40. **Write the process micro-policies** (archive-gate detector, before and after scoring).
    Impact: Low. Effort: S. Category: Documentation.
    **→ routed to TODO_LIST, the "Process micro-policies (M18)" row**
41. **Shape the epics** (freshness design doc, client hooks spike, the v1.0.0 criteria).
    Impact: Low. Effort: M. Category: Feature.
    **→ routed to TODO_LIST, the "Epics: Theme 1 freshness design doc" row**
42. **Build the automated staircase.** One command, five steps, stops at the first red result.
    Impact: Medium. Effort: L. Category: Quality.
    **→ routed to ROADMAP, the "An automated staircase" line**
43. **Give releases provenance and a record.** Protected tags, published signatures, a verification
    path, and a per-version record in the repository. Impact: Medium. Effort: L. Category:
    Quality.
    **→ routed to ROADMAP, the "Release provenance" line**

The third ROADMAP line of theme 6, "A release record per version", is named in item 44 and in b7.

## g) Questions I cannot answer myself

1. **Commit messages under the daemon.** The release is 18 commits named
   `chore: auto-commit N changed file(s) (heuristic)`; the playbook asks for
   `chore(release): cut CHANGELOG vX.Y.Z`, and I may not commit. For the next release: should the
   session amend each daemon commit to a real message before it pushes, or are the heuristic names
   accepted history? I tried to answer it from `AGENTS.md`: its consumer recipe allows an amend with
   `--no-verify` in consumer repositories, and says nothing about a release in this one.
2. **Scope of the consumer sweep.** Should the sweep to v0.6.3 and v0.7.2 start now in all sibling
   repositories, or only in the ones that import the middleware directly? I can count the
   `go.mod` files, but not which repositories may change this week: some have release-train gates
   of their own (cqrs-htmx) and one had a broken nix lane after the last sweep (go-github-kit).
3. **The daemon's message endpoint.** `127.0.0.1:52625` refused the connection on 2026-12-13, so
   every commit in every repository is a heuristic one. Is a service supposed to listen there, or
   is the fallback the intended state? I did not look: it is the owner's machine, not this
   repository.

Still open from earlier reports, not asked again: TODO_LIST row 10 (D2 and D3) and row 11 (the
Lean oracle in CI).
