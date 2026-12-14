# Status 2026-12-13 10:24 CET: finishing stretch verified, the oracle gate has negative tests, self-review

**Scope.** This report covers the finishing stretch of the third Lean session (2026-12-13 04:17 to
06:30 CET and 09:05 to 10:40 CET) and a self-review of it. It reports only what that stretch did
and noticed; the work before 01:05 is in report `2026-12-13_01-00`, whose open gaps this stretch
closed.

- **Verified in this stretch, by command:** every claim in section a. The negative-test script ran
  on `b76665a` twice more while this report was written: once without `lake` on the PATH, so that
  it provided one through nix, and once on a cold clone with no Lean build directory (58 seconds,
  load average 57 to 90).
- **Not verified:** anything on GitHub; no CI job ran. `docs/rfc9111-conformance.md` was not
  compared with rfc-editor.org; only RFC 7232 and RFC 9110 were. The BuildFlow warnings other than
  the broken link were read and counted, not triaged. Benchmark differences below 2 percent are
  noise.
- **Pin:** `git rev-parse --short HEAD` = `b76665a`, tree clean at report time apart from the files
  this report adds.

**Decisions of this stretch, taken without asking (veto any of them):**

| Id     | Decision                                                                                                                                                                          |
| ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| DEC-11 | The negative tests of the oracle gate are a committed script, `scripts/test-check-lean-oracle.sh`, and `scripts/check-lean-oracle.sh` got an `EXIT` trap for its temporary files. |
| DEC-12 | The weakness of audit-all is recorded as a TODO row for the docs-gates repository here, not filed there.                                                                          |
| DEC-13 | The stretch grew past its plan: six small steps became a new script, a gate fix, a link fix and five TODO rows. Each followed a finding; I decided each alone.                    |

## a) FULLY DONE

- **a1. The open sentence fixes of the 01-00 report are in.** Its a7 and d4, TODO_LIST row 19 and
  the CHANGELOG number ("14 to 18 percent less time").
- **a2. The RED numbers of 2026-12-12 hold.** Today's conformance tests against the old parser
  (`9b81bbe`): 2,199 of 10,489 rows differ from the model, 519 rows have `MatchesIfMatch`
  contradict the RFC, 374 lists and 186 If-None-Match verdicts deviate beyond D4. `ParseETag` alone
  deviates only as documented, on the old parser too. Same as `docs/rfc7232-conformance.md`.
- **a3. The RFC wording is the canonical one.** RFC 7232 §2.3 (grammar, `ETag: ""`), §2.3.2 and
  Appendix A, and RFC 9110 §5.5, §5.6.1.2, §5.6.3, §8.8.3, §13.1.1 and §13.1.2, read from
  rfc-editor.org copies on 2026-12-13: every quoted sentence matches.
- **a4. The oracle gate has negative tests in the repository.** `scripts/test-check-lean-oracle.sh`
  clones the committed HEAD, plants eight faults one at a time and demands the gate's own failure
  for each; the untouched clone must pass first. It prints one PASS line per case (twelve with the
  nix case on, eleven and one SKIP without) and exits 0. Green on
  `9b24879`, `17517c1`, `0b4f2f5` and `b76665a` (three ways: `lake` on the PATH, nix providing it,
  a cold clone).
- **a5. The negative tests fail when they should.** Two altered copies of the script exit 1 and keep
  their logs: one whose renamed-test mutation misses its file ("changed nothing … update its
  pattern"), one with a wrong expectation for the stale-corpus case.
- **a6. The oracle gate no longer leaks temporary files.** It left up to two files in the temp
  directory on every failed run since 2026-12-12. The new script found exactly five per run; an
  `EXIT` trap removes them (`0b4f2f5`). Red before the fix with those five, green after. The 43
  leaked files were trashed.
- **a7. The whole local gate is green twice more.** `scripts/pre-release-check.sh` at 04:26 (53
  seconds) and at 06:16 (19 minutes under a load average of 75 to 99): `ALL LOCAL GATES GREEN`,
  exit 0.
- **a8. BuildFlow full mode has no failed step.** Run at 09:07 with `--fix` (136 of 159 steps green,
  20 no-ops, 3 skipped by config) and at 09:17 without (115 of 135). It exits 69 on the two
  docs-gates errors alone. Its link scan is clean since a9.
- **a9. A broken link is fixed.** The conformance-doc link in `spec/lean/README.md` pointed one
  directory too high since `170175c`; BuildFlow's link scan had reported it as a warning for a day.
- **a10. The audit-all trap is written down, and corrected by one.** 23 old open items have no
  row. The gate printed 17 at 10:16 and prints 18 since rows 22 to 25 were written: six of the 23
  pass its token test through the words of newer lines, five since 2026-12-13 (named in report
  `2026-12-13_01-00`) and one, item 11 of `2026-09-11_03-40`, since before 00:58. I had called the
  count 22; a replay of the 00:58 tree at 10:55 shows that item was already unprinted then.
  TODO_LIST rows 19 and 21 hold the work.
- **a11. Living docs name the new script and the fix.** `AGENTS.md` (218 lines), `CHANGELOG.md`,
  `FEATURES.md`, `spec/lean/README.md`, `docs/rfc7232-conformance.md` and TODO_LIST row 11.
- **a12. Scratch is clean.** `/home/lars/scratch/etag-work` (42 MB), `etag-cold` and
  `etag-audit-base` are trashed;
  the recovery recipes stay at `~/scratch/recover-recipes/etag-spec-2026-12-11/`. No temporary
  directory of the harness is left in `/tmp`.
- **a13. Nothing is uncommitted.** The auto-commit daemon swept the pending documentation at 10:16.

## b) PARTIALLY DONE

- **b1. Oracle coverage in CI.** Unchanged from the 01-00 report: the job is a draft, blocked on
  the toolchain policy. New: TODO_LIST row 11 says to run the negative tests in that job. Blocker:
  the owner's answer to question 1. Effort: S once decided.
- **b2. The 23 old open items.** Six of them are explained now (a10); none has a verdict. Blocker:
  none. Effort: M (TODO_LIST row 19).
- **b3. The fault list of the negative tests has five homes.** The eight faults are spelled out in
  the script, `AGENTS.md`, `CHANGELOG.md`, `spec/lean/README.md` and
  `docs/rfc7232-conformance.md`. Blocker: none. Effort: S (TODO_LIST row 23).
- **b4. BuildFlow warnings are counted, not triaged.** About 100 per full run: `art-dupl` 34,
  `govulncheck` stdlib findings with fixes in go1.27.5, `branching-flow` 5. Blocker: none. Effort:
  S to M (TODO_LIST rows 9 and 25).
- **b5. Evidence files are still local.** Unchanged: the benchmark and clone baselines are
  git-ignored. Effort: S (TODO_LIST row 16).

## c) NOT STARTED

- c1. `docs/rfc9111-conformance.md` against the canonical RFC text (TODO_LIST row 22).
- c2. A plan for `AGENTS.md`, which is two lines under its limit (TODO_LIST row 24).
- c3. The go1.27.5 toolchain target for the stdlib findings (TODO_LIST row 9).
- c4. The archive ritual: nine unarchived reports with this one (TODO_LIST row 19).
- c5. The consumer note and the release that ships the parser fix (TODO_LIST rows 17 and 20).

## d) TOTALLY FUCKED UP!

- **d1. Twice I "proved" the negative tests fail with copies that were not broken.** The first copy
  renamed the test to another name, so the mutation still applied; the second was never altered,
  because my sed matched nothing. Both runs printed PASS for a harness I believed broken. Severity:
  Low, caught within minutes by reading the output. Root cause: I did not check that my own break
  had applied, the exact mistake the script guards against. Fix: the third copy, edited by hand.
- **d2. Four sloppy edits into the two scripts within an hour.** A stray quote, a placeholder
  function pasted in by accident, a batch edit that cut the header off the cleanup function, and a
  stale pattern in my scratch harness. All caught by re-reading before the next run. Severity: Low.
  Root cause: batch edits without an immediate read of the result.
- **d3. The 01-00 report held three statements that were not true when written.** "Exited 0 three
  times" (it was two), "scratch is clean" (42 MB were still there) and "23 before" (not
  reproducible). All are corrected. Severity: Medium, it was a draft that looked final. Root cause:
  written from a summary, not from fresh output.
- **d4. The previous stretch left three gaps open that cost ten minutes each.** The RED numbers, the
  RFC wording and the negative tests were all closable before the report, not after. Severity:
  Medium. Root cause: report first, verify later.
- **d5. I wrote a number into two documents that changes with every edit of them.** "audit-all
  prints 18" was stale within the hour (17). Severity: Low. Root cause: I copied the tool's output
  before I understood it. Fix: both documents now carry the mechanism and a stable count, which I
  then got wrong by one (d13).
- **d6. Two defects sat for a day behind nothing.** The gate leaked temporary files on every failed
  run, and a link was broken. The leak had no reporter; the link was a warning nobody reads.
  Severity: Low each. Fixed in a6 and a9.
- **d7. The stretch ran past its plan.** Six small steps became a new script of 217 lines, a
  gate fix, a link fix and five TODO rows, over six hours with a three-hour interruption. Severity:
  Low, every step is verified, but I widened the scope alone (DEC-13).
- **d8. The auto-commit daemon paused for four hours.** My edits of 06:19 to 06:30 were uncommitted
  until 10:16. Nothing was lost. I noticed at the end, not after the interruption.
- **d9. I loaded a machine at 75 to 99 with up to three builds at once.** The 06:16 gate run took
  19 minutes instead of one.
- **d10. docs-gates cadence is worse with this report.** Nine unarchived reports, the oldest 26
  days old against a 21-day threshold.
- **d11. I kept run logs under `/tmp`** although the lesson of this fleet is to keep evidence under
  `~/.cache`. Nothing was wiped this time.
- **d12. One command searched the whole filesystem and hung** until I killed it.
- **d13. My correction of that number was off by one.** I compared two printed lists (22 at 00:58,
  17 at 10:16) and took the five missing items for the whole gap, without asking what was already
  unprinted at 00:58. A replay of that tree shows a sixth coincidence. Severity: Low, a count in
  three documents. Root cause: two outputs compared, the rule behind them not read. Fixed in the
  01-00 report (a note under its d4), in TODO_LIST rows 19 and 21 and in a10.

## e) WHAT WE SHOULD IMPROVE!

- e1. Verify, then report: close every "not verified" clause that costs under ten minutes before a
  report is written.
- e2. A negative test must prove its own break: check that the fault changed something before
  trusting either outcome.
- e3. Read the diff right after a batch edit, before anything is run.
- e4. Never write a number into a document that a tool recomputes from that document; write the
  mechanism and the stable list instead.
- e5. Warnings need an owner: triage the BuildFlow warnings once per stretch, and make a broken
  local link an error.
- e6. Check `git log` after every interruption; the daemon is not guaranteed.
- e7. Keep evidence and logs under `~/.cache/<topic>`, never under `/tmp`.
- e8. Run heavy builds one at a time on a loaded machine.
- e9. One fact, one home: the fault list in five documents will drift.
- e10. When a check reveals something new, fix it or file it in the same step and say which.

## f) Top things to get done next (ranked; each already has its row)

1. **Owner: are the interior leniency and the empty tag contract or debt?** Impact: High. Effort: S.
   Category: Decision. **→ routed to TODO_LIST, the "are the parser leniencies D2 and D3 contract or debt" row**
2. **Apply the `lean-oracle` CI job and run the negative tests in it.** Impact: High. Effort: S.
   Category: Quality. **→ routed to TODO_LIST, the "CI job for the Lean oracle" row**
3. ~~**Cut the next version train so the parser fix ships.** Impact: High. Effort: S. Category:
   Release.~~ done at `5b7596d`, `a988131` (nested train v0.6.3 and root v0.7.2, 2026-12-13)
   ~~**→ routed to TODO_LIST, the "Release the parser fix" row**~~ (that row is done and left the list)
4. ~~**Tell the consumers what changed in the parser.** Impact: High. Effort: S. Category:
   Documentation.~~ done 2026-12-13: the release notes of v0.6.3 and v0.7.2 carry the note, and a search of the sibling repositories found 16 call sites in 8 repositories, all passing a request's `If-None-Match` to `MatchesIfNoneMatch` and none calling `MatchesIfMatch` or `ParseETagList` (`b0204e3`)
   ~~**→ routed to TODO_LIST, the "Consumer note for the parser change" row**~~ (that row is done and left the list)
5. ~~**Archive the old reports and give the 23 old items a verdict.** Impact: Medium. Effort: M.~~ done 2026-12-14 (the five reports are archived with a live-remainder banner each, and every open item carries its verdict or its route; `docs-gates run .` passes all ten gates with 0 unharvested items over 50 reports)
   ~~Category: Documentation. **→ routed to TODO_LIST, the "Docs-gates debt" row**~~ (that row is done and left the list)
6. **Move the toolchain target to go1.27.5 for the stdlib findings.** Impact: Medium. Effort: M.
   Category: Bug. **→ routed to TODO_LIST, the "GO-2026-6859 / CVE-2026-97054" row**
7. **Track the evidence files the docs cite.** Impact: Medium. Effort: S. Category: Cleanup.
   **→ routed to TODO_LIST, the "Track the evidence files the repo cites" row**
8. **File the BuildFlow result-cache issue upstream.** Impact: Medium. Effort: S. Category: Bug.
   **→ routed to TODO_LIST, the "Result-cache false-clean after a" row**
9. **File the audit-all token coincidence in the docs-gates repository.** Impact: Medium. Effort: S.
   Category: Bug. **→ routed to TODO_LIST, the "audit-all counts an old item as harvested" row**
10. **Compare the RFC 9111 conformance doc with the canonical text.** Impact: Medium. Effort: S.
    Category: Documentation. **→ routed to TODO_LIST, the "RFC 9111 conformance doc against the canonical text" row**
11. **Triage the BuildFlow warnings that nobody gates on.** Impact: Low. Effort: S to M.
    Category: Quality. **→ routed to TODO_LIST, the "Triage the BuildFlow warnings that nobody gates on" row**
12. **Give the planted faults one home and the throwaway clone a directory outside of `/tmp`.**
    Impact: Low. Effort: S. Category: Cleanup. **→ routed to TODO_LIST, the "Harness follow-ups" row**
13. **Decide what leaves `AGENTS.md` before it hits its line limit.** Impact: Low. Effort: S.
    Category: Documentation. **→ routed to TODO_LIST, the "AGENTS.md at 219 of 220 lines" row** (arrow
    re-pointed 2026-12-13: the row's title moved from 218 to 219 lines after the v0.7.2 release)
14. **Measure the corpus at length 5 and 6.** Impact: Low. Effort: S. Category: Quality.
    **→ routed to TODO_LIST, the "Corpus size: measure" row**
15. **Prove the salvage result for whole list values.** Impact: Low. Effort: M. Category: Feature.
    **→ routed to TODO_LIST, the "Lean: a decomposition theorem for whole list values" row**
16. **Give the list side of the fuzz an RFC oracle.** Impact: Low. Effort: M. Category: Quality.
    **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
17. **Feed the corpus's targeted rows to the fuzz targets as seeds.** Impact: Low. Effort: S.
    Category: Quality. **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
18. **Evaluate Gobra and a Go-to-Lean transpiler on the parser.** Impact: Low. Effort: M. Category:
    Feature. **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
19. **Model the client cache in Quint or TLA+.** Impact: Low. Effort: L. Category: Feature.
    **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
20. **Extract the "verified spec as oracle" pattern into a skill after one guarded release.**
    Impact: Low. Effort: S. Category: Documentation.
    **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
21. **Record the recovery recipe and the no-`/tmp` rule in crush-config.** Impact: Low. Effort: S.
    Category: Documentation. **→ routed to TODO_LIST, the "Cross-project lesson" row**
22. **Find out what cleans `/tmp` on this host.** Impact: Low. Effort: S. Category: Cleanup.
    **→ routed to TODO_LIST, the "Find out what cleans" row**

HARVEST was done while writing this list: every item names the TODO_LIST or ROADMAP row that holds
it. Rows 22 to 25 were added for the ones that had none, and row 9 now names the go1.27.5 target.

## g) Questions I cannot answer myself

1. **Which CI toolchain policy holds for the `lean-oracle` job?** A third-party action at a pinned
   commit, a checksum-pinned release tarball, or nix. I tried to answer it: the draft passes
   actionlint and the fleet `cue vet`. I cannot run GitHub Actions here, and the choice is a
   supply-chain policy. Until it is answered, a `sorry` in `spec/lean` passes every CI job, and
   neither the oracle gate nor its negative tests run in CI.
2. **Are the leniencies D2 and D3 contract or debt?** `ParseETag` accepts any interior between the
   quotes and rejects the empty tag, which the RFC allows. Both are pinned by tests and named in
   the docs. I cannot decide what callers may rely on; TODO_LIST row 10 has waited since August.
3. **When a check turns up something beyond the plan, do you want it fixed on the spot or filed and
   stopped?** This stretch fixed and filed (DEC-11 to DEC-13) and grew from fifteen minutes to six
   hours. The standing instruction says keep going; the scope-creep rule says stop. Which wins?

## Appendix: the twelve self-review questions

1. **What did you forget?** To check `git log` after the interruption (d8). To keep logs out of
   `/tmp` (d11). To prove my own breaks (d1). That `docs/rfc9111-conformance.md` was never checked
   against the canonical text. That `AGENTS.md` has two lines left. That the earlier report's
   "not verified" clauses were cheap to close.
2. **What is something stupid we do anyway?** Docs cite evidence files that are git-ignored.
   BuildFlow prints about 100 warnings per run and no one owns them. audit-all accepts word
   overlap as a harvest. Scratch harnesses rot in directories that get trashed.
3. **What could you have done better?** Verify before reporting (d3, d4). Read the diff after
   batch edits (d2). Prove breaks before trusting a PASS (d1). Serialize builds (d9). Timebox side
   findings (d7).
4. **What could you still improve?** The 22 items of section f; the first four are the owner's or a
   release's.
5. **Did you lie to me?** No. Three statements of the earlier draft were untrue when written (d3)
   and are corrected; nothing was called verified that had not been run. One count in the earlier
   report was off by one (d13). My last message said three files were uncommitted; that was true at
   09:25 and stale by 10:16.
6. **How can we be less stupid?** By e1 to e10, and by giving every fact one home.
7. **Ghost systems?** Two. `scripts/test-check-lean-oracle.sh` is wired by documentation only:
   nothing calls it. Its value is that it is the only proof the oracle gate can fail; it belongs in
   the `lean-oracle` CI job (row 11), not in the release gate, which it would slow by a minute. And
   the oracle itself still guards no CI run (b1).
8. **Scope creep?** Yes: d7 and question 3.
9. **Did we remove something useful?** The gate's diff file (same 40 lines of output now come from a
   variable), its two `rm` lines (the trap), and the scratch harnesses (superseded; one had a
   pattern that matched nothing). Nothing useful was lost.
10. **Split brains?** Three new or carried: the fault list in five documents (b3); the count 22 in
    TODO_LIST rows 19 and 21 (row 19 owns it); the gate's message wording, which the negative tests
    repeat on purpose. Carried from before: the four accepted clone groups in `AGENTS.md`, the
    release gate and the CHANGELOG.
11. **How are we doing on tests?** Strong where they exist: a 10,489-row corpus, three fuzz targets,
    negative tests for the fuzz references, the oracle gate and the clone gate. Gaps: the negative
    tests have no automated self-test (I ran altered copies by hand); the RFC 9111 doc is unchecked;
    five `branching-flow` warnings are untriaged.
12. **Were inherited claims re-verified at their source?** Yes, seven of them. RED numbers: exact.
    RFC quotes: exact. Negative tests: pass, but the scratch harness had rotted and the gate leaked
    files. Release gate green: twice more. "lake build is silent": now worded as "no `sorry`
    warning". "audit-all 22": the gate printed 17 at 10:16 and 18 at 10:47, and the true count is 23
    (a10, d13). "AGENTS.md 217 lines": 218. "Exited 0 three times": four, after two more runs.
