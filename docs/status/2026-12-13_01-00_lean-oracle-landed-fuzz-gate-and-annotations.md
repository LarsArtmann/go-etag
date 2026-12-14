# Status 2026-12-13 01:00 CET: Lean oracle landed, fuzz and clone gates green, both Lean reports annotated

**Scope.** This report covers the third session on the Lean conformance oracle for the entity-tag
layer (2026-12-12 23:25 to 2026-12-13 01:05 CET, finished from 04:17 to 06:30 CET and again from
09:05 CET on 2026-12-13), the follow-up to the reports `2026-12-11_07-08` and `2026-12-11_18-26`.
It reports only what that session did and noticed.

- **Verified in this session, by command:** every gate result in section a; the fuzz runs and their
  negative tests; the benchmark comparison; the annotations and their gates. Items a7 and a13 to
  a16 were run in the finishing stretch, with the same or a stronger check than before.
- **Not verified:** anything on GitHub. No CI job ran: the new fuzz step and the drafted
  `lean-oracle` job were checked with actionlint and `cue vet` only. Benchmark differences below
  2 percent are noise: the load average was between 8 and 35 during the runs.
- **Pin:** `git rev-parse --short HEAD` = `0b4f2f5`, the last commit of the stretch that touches
  code or scripts; every later one touches docs. In the working tree at report time: only
  documentation edits the auto-commit daemon had not swept yet.

**Decisions I made without asking (veto any of them):**

| Id     | Decision                                                                                                                                                                                                 |
| ------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| DEC-5  | The server regression test is six rows in the existing `TestNew_IfNoneMatch` table in `server/conditional_test.go`, not a new test in `server/etag_test.go`.                                             |
| DEC-6  | The clone gate in `scripts/pre-release-check.sh` accepts four groups and fails only on clones beyond them, at most two arms per accepted file, instead of demanding exactly three.                       |
| DEC-7  | Four clone groups in `entitytag/precondition.go` were removed by refactoring. The Lean transcription stayed as it was.                                                                                   |
| DEC-8  | The three rule-F findings in status reports were fixed in place.                                                                                                                                         |
| DEC-9  | Both frozen Lean reports carry inline verdicts now, including a struck false clause in the 18-26 report.                                                                                                 |
| DEC-10 | The owner is asked to decide the CI toolchain policy before any `lean-oracle` job is applied; the draft stays a draft.                                                                                   |
| DEC-11 | The negative tests of the oracle gate are a committed script, `scripts/test-check-lean-oracle.sh`, not a scratch harness, and `scripts/check-lean-oracle.sh` got an `EXIT` trap for its temporary files. |

## a) FULLY DONE

- **a1. The fuzz targets are fixed and green.** `entitytag/entity_tag_fuzz_test.go`: the reference
  reader returns an element with its `W/` prefix, and the D5 guard compares against
  `strings.TrimSpace`, because Go strips Unicode whitespace too. The crash file of 2026-12-12 is
  trashed and its input is a seed. Three targets ran 45 seconds each (56.2, 52.3 and 40.6 million
  executions) and again 30 seconds each after a4 (36.1, 34.5 and 28.5 million): all PASS, no crash
  file. At `ed3b586` and `4d76664`.
- **a2. The fuzz targets can fail.** On a scratch copy: a scanner that drops the weak indicator
  fails `FuzzExtractRawETags`, and a removed D5 guard fails `FuzzParseETag` on seed 15.
- **a3. `FuzzExtractRawETags` runs in CI.** One step in the `fuzz` job of
  `.github/workflows/ci.yml`, same shape as its neighbours. actionlint exits 0, `cue vet` exits 0
  against cue-policy at `f0ed5f51` and at its head `bbf0315`, and the same check fails on a copy
  with `runs-on` removed. At `0f75d49`.
- **a4. The clone gate is green again, with better code.** The first full run of
  `scripts/pre-release-check.sh` in this session failed at its art-dupl step: 7 groups, the 3
  accepted ones and 4 new ones in `entitytag/precondition.go`, written on 2026-12-12. They are
  gone at `2b48abd`: the weak-indicator block is `stripWeakIndicator`, the strict field parse reads
  every element slot in one loop, a failed weak prefix hands over to `outsideStep`, and
  `isASCIISpace` is a boolean expression. Behaviour is unchanged: the corpus replays, all tests
  pass, the three fuzz targets pass, and the old and the new `parsePrecondition` agree on 3 million
  random inputs.
- **a5. The clone gate tolerates what is not drift.** Removing the four clones made a historical
  pair in `client/header.go` resurface, which the old gate would have failed. The gate now pins
  each accepted file to at most two arms and fails on any arm elsewhere (`09bde67`). Its logic
  passes six canned cases, among them a sunk accepted pair, a planted clone and a composition swap;
  the real step passes on the repository and fails on a copy with a clone planted in
  `metrics/metrics.go`. `AGENTS.md` states the four accepted groups.
- **a6. The server pins the new list reading end to end.** Six rows in `TestNew_IfNoneMatch`
  (`14199e7`, `71c03e3`). Two of them fail on the old parser and pass now:
  `If-None-Match: "a\", "779a65e7023cd2e7"` and `"779a65e7023cd2e7"x, "a\"` both answer 304.
- **a7. The whole local gate is green.** `scripts/pre-release-check.sh` prints
  `ALL LOCAL GATES GREEN` and exits 0: build, vet and race tests, lint with 0 issues in all five
  modules, format, the error audit, the nolint audit, module verification, toolchain parity, the
  version train, the Lean oracle and the clone gate. It exited 0 four times: after a4, after shfmt
  rewrote both scripts (`92e6cae`), at 04:26 on 2026-12-13 on the same code, and at 06:16 after
  the gate script got its `EXIT` trap (a16). The last run took 19 minutes under a load average of
  75 to 99. The oracle reports 504 constants of 5 modules on no axiom beyond Lean's three, a
  current corpus of 10,489 rows and 11 passing conformance tests; `lake build` completes without
  a `sorry` warning.
- **a8. Both Lean reports are annotated, never rewritten.** 18-26: all 50 §f items, the four DEC
  rows, §b, §c, the stale d8, an answer under each of the three questions, notes under A.3 and A.4,
  and Appendix B.1's wrong sentence struck and corrected. 07-08: all 32 §f items, §a 3 to 7, §b, §c,
  §d 2 to 6, the four rows of the process table, an answer under each question, and notes in the
  three appendices. `docs-gates rows` is clean for both files. At `2fb5803`, `7bb99e4`, `37c6c81`.
- **a9. The docs-gates annotate gate is clean.** It failed on three rule-F findings; all three are
  fixed. audit-all is still red on 22 open items in reports from August to 2026-11-18, none of them
  in a Lean report; it counted 24 at 23:06 on 2026-12-12. Why it prints 17 now is in d4.
- **a10. Living docs match the code.** `CHANGELOG.md`, `AGENTS.md` (218 lines), `FEATURES.md`,
  `docs/rfc7232-conformance.md`, `spec/lean/README.md` (now with the Lean lessons), and a second
  drift note in `docs/review-and-roadmap.md`. One broken relative link is fixed on sight: the
  conformance doc link in `spec/lean/README.md` pointed one directory too high since `170175c`;
  BuildFlow's link scan reported it as a warning and is clean in the next run.
- **a11. Benchmarks are captured.** Local, because `reports/bench/` is git-ignored:
  `reports/bench/2026-12-13_{before,after,benchstat}-element-scanner.txt`. Old parser at `9b81bbe`
  against HEAD, two interleaved rounds of `-count=6`:

| Benchmark                       | Before   | After    | Change | Allocations              |
| ------------------------------- | -------- | -------- | ------ | ------------------------ |
| `MatchesIfNoneMatch/single`     | 88.56 ns | 74.36 ns | -16.0% | 2, 40 B, unchanged       |
| `MatchesIfNoneMatch/multi`      | 242.7 ns | 200.8 ns | -17.2% | 4, 232 B, unchanged      |
| `MatchesIfNoneMatch/weak`       | 92.43 ns | 75.72 ns | -18.1% | 2, 40 B, unchanged       |
| `ETag_IfNoneMatch` (middleware) | 869.2 ns | 859.2 ns | -1.2%  | 15, 1.219 KiB, unchanged |

A first run before a4 measured -14.3, -15.0 and -16.9 percent. The middleware number moved by
1.2 percent under a load average of 26 to 35: not a claim.

- **a12. Scratch is clean.** `/home/lars/scratch/etag-spec` and `etag-spec-recover` (82 MB) are
  trashed; the three recovery scripts are kept at `~/scratch/recover-recipes/etag-spec-2026-12-11/`.
  `/home/lars/scratch/etag-work` (the old-parser copy, benchmark outputs, logs, clones) was
  trashed after a16, in the finishing stretch.
- **a13. The RED numbers of 2026-12-12 hold for the tests as they are now.** The current
  conformance tests against the old parser (`9b81bbe`, a scratch package: its `entity_tag.go` under
  today's tests): 2,199 of 10,489 rows differ from the model, 519 rows have `MatchesIfMatch`
  contradict the RFC, 374 lists and 186 If-None-Match verdicts deviate beyond D4. `ParseETag` alone
  deviates only as documented, on the old parser too. These are the numbers in
  `docs/rfc7232-conformance.md`.
- **a14. The oracle gate fails where it should, and that check is in the repository.** Eight faults
  planted one at a time on a clone of the committed HEAD, with `scripts/check-lean-oracle.sh` as
  shfmt left it: a `sorry`, a stale corpus, a lenient `MatchesIfMatch`, a renamed and a skipping
  conformance test, an empty corpus, a wrong toolchain pin, and no `lake` and no `nix` on the PATH
  all exit 1 with their own message, and the untouched clone exits 0 first. On 2026-12-12 these
  were a scratch script whose stale-corpus mutation no longer matched anything, and its cases were
  not re-run after the rewrite. They are `scripts/test-check-lean-oracle.sh` now (DEC-11). It
  passed on `9b24879` with `lake` on the PATH and without it (it provides one through nix, with
  the nix case on), on `17517c1`, and on `0b4f2f5` after a16; two broken copies fail as they must,
  one whose mutation misses its file and one with a wrong expectation.
- **a15. The RFC wording is the canonical one.** On 2026-12-12 the RFCs were read from mirror
  copies. On 2026-12-13 RFC 7232 and RFC 9110 came from rfc-editor.org: RFC 7232 §2.3 with the
  `ETag: ""` example, §2.3.2 and the Appendix A sentence the fix rests on, and RFC 9110 §5.5,
  §5.6.1.2, §5.6.3, §8.8.3, §13.1.1 and §13.1.2 say what `docs/rfc7232-conformance.md` and
  `spec/lean` quote from them.
- **a16. The oracle gate no longer leaks temporary files.** On every failure path it left its
  files in the temp directory: the harness found five per run, and 43 from the runs of this stretch
  were in `/tmp`. An `EXIT` trap removes them (`0b4f2f5`), and the harness fails when the gate
  leaves anything behind: red before the fix with exactly those five files, green after.

## b) PARTIALLY DONE

- **b1. Oracle coverage in CI.** The oracle runs locally and in `scripts/pre-release-check.sh`.
  CI only replays the committed corpus, so a `sorry` in `spec/lean` passes every CI job. The job
  draft is validated but not applied. Blocker: DEC-10, the toolchain policy. Effort: S once decided.
- **b2. The list side of the fuzz has no RFC oracle.** `FuzzExtractRawETags` compares the scanner
  with a reference reader that I wrote by hand; `FuzzParseETagList` checks shape and round-trip
  only. The RFC against Go on lists is carried by the corpus and by the theorems on well-formed
  lists. Blocker: none. Effort: S to M.
- **b3. Evidence files are local.** The benchmark reports and both clone baselines are cited by
  docs and are not in the repository, because the buildflow-managed `reports/` rule ignores them.
  The numbers are in this report. Effort: S.
- **b4. The owner decisions of 2026-12-11 are taken without asking.** `MatchesIfMatch` fails closed,
  and the interior and the empty tag are documented deviations. Pinned, not decided by the owner.

## c) NOT STARTED

- c1. A larger corpus (`CORPUS_MAX_LEN=5` and `6`), not measured.
- c2. A decomposition theorem for whole list values: the theorems cover one element plus its junk.
- c3. The cross-project lessons (recovery recipe, no `/tmp`, provider fallback) and the `/tmp`
  cleaner on this host.
- c4. The archive ritual for the five reports of 2026-11-17 and 2026-11-18, and verdicts for the
  22 open items of older reports.
- c5. The consumer note and the release that ships the parser fix.
- c6. The BuildFlow cache issue is recorded here, not filed there.

## d) TOTALLY FUCKED UP!

- **d1. The clone gate was red and nobody looked.** `entitytag/precondition.go` arrived on
  2026-12-12 with four clone groups; `scripts/pre-release-check.sh` was not run to the end in that
  session. Severity: Medium. A release cut from that tree had failed the gate. Root cause: module
  lint stood in for the whole gate. Mitigation: fixed in a4; run the whole gate, not the module
  lint.
- **d2. My own fuzz reference was wrong twice.** `readElement` dropped the `W/` prefix, and the D5
  guard knew ASCII whitespace only. The fuzzer found both within seconds. Severity: Low, nothing
  shipped. Root cause: I wrote the reference from the scanner, not from the RFC.
- **d3. BuildFlow reported a clean shfmt step on unformatted scripts.** After `--fix` in a scratch
  clone, the same step in the repository said clean in 1 ms while `shfmt -d` still showed both
  scripts unformatted; with `BUILDFLOW_NO_RESULT_CACHE=1` it reports 27 findings. Severity:
  Medium, a false clean. Mitigation: fixed here with the cache off; recorded as TODO_LIST row 18.
- **d4. `docs-gates` is still red on two gates**: cadence (ARCHIVE-OVERDUE: eight unarchived reports
  with this one, the oldest 26 days old on 2026-12-13) and audit-all (22 open items in reports from
  August to 2026-11-18). Both were red at 23:06 on 2026-12-12, before this session. Severity: Low,
  docs only, but `buildflow --fix --build-mode full` exits 69 on them alone: 136 of 159 steps
  green, 20 no-ops, 3 skipped by config, and no step failed.
  Root cause: five reports of 2026-11-17 and 2026-11-18 were never archived, and 22 old items never
  got a verdict. Mitigation: TODO_LIST row 19. A trap for whoever does it: audit-all prints 17, not
  22. Five old items pass its token test through the words of newer lines, and no row holds them:
  item 9 of `2026-09-11_02-56` (free `/tmp` and the buildflow cache), item 49 of `2026-09-18_19-49`
  (a retrospective on verify-after-every-edit), item 6 of `2026-09-24_00-06` (fact-check two HTML
  snapshots), item 6 of `2026-11-17_22-16` (report the dprint code-span spacing upstream) and item
  50 of `2026-09-18_19-49` (sweep old logs from `/tmp`). The first four stopped counting when
  TODO_LIST rows 18 and 19 were written, the fifth when the CHANGELOG bullet on temporary files
  was. The fifth is moot in practice, since its logs are no longer in `/tmp`, but it still needs its
  inline verdict. The weakness is filed as TODO_LIST row 21.
  Correction at 10:55 on 2026-12-13, from report `2026-12-13_10-24`, a10: the stable count is
  23, not 22. A sixth old item passed the same word test before 00:58 and so was in neither
  printed list: item 11 of `2026-09-11_03-40` (re-score AGENTS.md against the rubric). The gate
  prints it again since rows 22 to 25 of the TODO_LIST were written.
- **d5. The reports this repo cites are not in the repo.** Same cause as b3. The CHANGELOG entry of
  0.7.1 cites a benchmark file that no clone has.
- **d6. The session was cut once more** by the context limit between the 2026-12-12 stretch and
  this one; the summary carried the plan, but not that the gate was red.
- **d7. The oracle gate leaked temporary files on every failed run** since it was written on
  2026-12-12: up to two per run, 43 were in `/tmp` at 05:40 on 2026-12-13. Severity: Low, litter
  only. Root cause: the removal sat on the success path only. Fixed in a16.

## e) WHAT WE SHOULD IMPROVE!

- e1. Run the whole gate at the end of a stretch, never the module lint alone.
- e2. Write a fuzz reference from the RFC text before reading the scanner it is compared with.
- e3. Pin gates by file and at most, not by an exact count: art-dupl groups clones across the whole
  repository, so an unrelated change can move an accepted pair over its bar.
- e4. A trial `buildflow --fix` in a throwaway checkout must set `BUILDFLOW_NO_RESULT_CACHE=1`.
- e5. Evidence a doc cites belongs in the repository.
- e6. When `docs-gates` counts fewer open items after a doc edit, explain the dropped items with
  `docs-freshness . --audit-all --explain-item` before calling it a harvest. Five old items looked
  resolved here without any work (d4).
- e7. The negative tests of a gate belong next to it in the repository, not in a scratch script. A
  scratch harness rots unseen: its stale-corpus mutation matched nothing, and it was not re-run
  after shfmt rewrote the gate. `scripts/test-check-lean-oracle.sh` is the fix (a14).

## f) Top things to get done next (ranked; each already has its row)

1. **Owner: are the interior leniency and the empty tag contract or debt?** Impact: High. Effort: S.
   Category: Decision. **→ routed to TODO_LIST, the "are the parser leniencies D2 and D3 contract or debt" row**
2. **Apply the `lean-oracle` CI job and watch its first run.** Impact: High. Effort: S. Category:
   Quality. **→ routed to TODO_LIST, the "CI job for the Lean oracle" row**
3. ~~**Tell the consumers what changed in the parser.** Impact: High. Effort: S. Category:
   Documentation.~~ done 2026-12-13: the release notes of v0.6.3 and v0.7.2 carry the note, and a search of the sibling repositories found 16 call sites in 8 repositories, all passing a request's `If-None-Match` to `MatchesIfNoneMatch` and none calling `MatchesIfMatch` or `ParseETagList` (`b0204e3`)
   ~~**→ routed to TODO_LIST, the "Consumer note for the parser change" row**~~ (that row is done and left the list)
4. ~~**Cut the next version train so the parser fix ships.** Impact: High. Effort: S. Category:
   Release.~~ done at `5b7596d`, `a988131` (nested train v0.6.3 and root v0.7.2, 2026-12-13)
   ~~**→ routed to TODO_LIST, the "Release the parser fix" row**~~ (that row is done and left the list)
5. **Track the evidence files the docs cite.** Impact: Medium. Effort: S. Category: Cleanup.
   **→ routed to TODO_LIST, the "Track the evidence files the repo cites" row**
6. ~~**Archive the five old reports and resolve the 22 older open items.** Impact: Medium. Effort: M.~~ done 2026-12-14 (the five reports are archived with a live-remainder banner each, and every open item carries its verdict or its route; `docs-gates run .` passes all ten gates with 0 unharvested items over 50 reports)
   ~~Category: Documentation. **→ routed to TODO_LIST, the "Docs-gates debt" row**~~ (that row is done and left the list)
7. **File the BuildFlow result-cache issue upstream.** Impact: Medium. Effort: S. Category: Bug.
   **→ routed to TODO_LIST, the "Result-cache false-clean after a" row**
8. **Measure the corpus at length 5 and 6.** Impact: Low. Effort: S. Category: Quality.
   **→ routed to TODO_LIST, the "Corpus size: measure" row**
9. **Prove the salvage result for whole list values.** Impact: Low. Effort: M. Category: Feature.
   **→ routed to TODO_LIST, the "Lean: a decomposition theorem for whole list values" row**
10. **Record the recovery recipe and the no-`/tmp` rule in crush-config.** Impact: Low. Effort: S.
    Category: Documentation. **→ routed to TODO_LIST, the "Cross-project lesson" row**
11. **Find out what cleans `/tmp` on this host.** Impact: Low. Effort: S. Category: Cleanup.
    **→ routed to TODO_LIST, the "Find out what cleans" row**
12. **Feed the corpus's targeted rows to the fuzz targets as seeds.** Impact: Low. Effort: S.
    Category: Quality. **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
13. **Evaluate Gobra and a Go-to-Lean transpiler on the parser.** Impact: Low. Effort: M. Category:
    Feature. **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
14. **Model the client cache in Quint or TLA+.** Impact: Low. Effort: L. Category: Feature.
    **→ routed to ROADMAP, the "Formal backing beyond the entity-tag grammar" row**
15. **File the audit-all token coincidence in the docs-gates repository.** Impact: Low. Effort: S.
    Category: Bug. **→ routed to TODO_LIST, the "audit-all counts an old item as harvested" row**

HARVEST was done while writing this list: every item names the TODO_LIST or ROADMAP row that holds
it, rows 16 to 20 were added for the ones that had none, and row 21 at 06:25 for item 15.

## g) The one question I cannot answer myself

**Is a third-party action that downloads a toolchain acceptable in this repository's CI?** The
drafted job uses `leanprover/lean-action` at a pinned commit; it installs elan, which downloads the
Lean version from `spec/lean/lean-toolchain`. I tried to answer it: the draft passes actionlint and
the fleet `cue vet`, and its inputs were read at the pinned commit. I cannot run GitHub Actions
here, and the choice between that action, a checksum-pinned release tarball, or nix is a
supply-chain policy, not a technical fact. Until it is answered, a `sorry` in `spec/lean` passes
every CI job, and only a local run of `scripts/check-lean-oracle.sh` catches it. The same question
is ROADMAP open question 14.
