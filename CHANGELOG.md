# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Nothing yet.

### Changed

- The README benchmark table was measured again on 2026-12-14 on a quiet machine (Go 1.27.4, `-count=6`, two passes within 3 percent of each other). The client rows had shown 2160 bytes and 18 allocations; the transport has allocated 2576 bytes in 21 allocations since at least 2026-09-11. The middleware rows now carry the 1160 and 1200 bytes of the shared-configuration writer instead of 1192 and 1232, and every row carries the date it was measured.

### Fixed

- Nothing yet.

## [0.8.0] - 2026-12-14

Released in one bottom-up staircase with the nested-module train **v0.7.0** (`entitytag/`, `server/`, `client/`, `metrics/` — see the 0.7.0 section below); the root tag is the release commit and fires `release.yml`.

### Added

- `ETagConfig.OnFlush` and `ETagConfig.OnHijack`, two hooks that end the silent case of streaming mode: a handler or framework that calls `Flush()` (templ pages, SSE, chunked writes) leaves the response without an ETag, and until now nothing reported it. `OnFlush func(*http.Request)` fires at most once per response when a Flush drops the ETag; `OnHijack func(*http.Request)` fires when the handler takes the connection over. Both receive the request, so a hook can name the route. A buffer overflow keeps reporting itself through `OnBufferOverflow` alone, and the middleware's own write at the end of a request fires neither.
- `metrics.Counters` counts the two new hooks: `Flushed` and `Hijacked`, in `Snapshot()` as well. They stay outside `HitRatio()`, which counts tag-computing responses only.
- `scripts/check-ci-toolchain.sh`, with negative tests in `scripts/test-check-ci-toolchain.sh`. The CI toolchain check that the release gate carried inline since v0.7.2 is its own script now, so its tests run the same file the gate runs. Ten planted faults must each fail it, on a throwaway clone of the committed HEAD: a missing pin step, a pin step placed before `setup-go`, a job-level `GOTOOLCHAIN`, a toolchain below the `go` directive, two workflow values, a pin step with a literal value, a removed, misplaced or wrong end-of-job checking step, and a second workflow that uses `setup-go` without a pin.
- `scripts/check-ci-run.sh`, with negative tests in `scripts/test-check-ci-run.sh`: reads the newest CI run of a commit from GitHub and fails unless it succeeded. The release gate calls it, and a commit with no run yet is only a notice there; with `CI_RUN_REQUIRED=1` that case fails too, so the staircase runs it before every tag. On 2026-12-13 the local gate was green on a release candidate while the four CI runs before it had failed.
- `scripts/consumer-smoke.sh <nested version> <root version>`: the consumer gates of a release as one command. For each of the five modules it fetches the version through proxy.golang.org and sum.golang.org into an empty module cache, builds one small program kept in the script, and checks the program's output.
- A CI badge and a release badge at the top of the README. The Vulnerabilities job was red for two days in December 2026 and nothing in the repository showed it.

### Changed

- CI checks that the pinned toolchain really ran: every job that uses `setup-go` ends with a step that compares `go env GOVERSION` with the workflow's `GO_TOOLCHAIN`, and `scripts/check-ci-toolchain.sh` requires that step. The Vulnerabilities job runs on the exact pin like every other job (it had allowed a newer toolchain), and govulncheck is pinned to v1.11.0 instead of `@latest`, so a tool release can no longer turn CI red without a change in this repository. The policy job runs the negative tests of both CI checks.
- The server's per-request writer holds per-request state only and reads one configuration that `New` resolves per middleware: 80 bytes per request instead of 128 at v0.7.2, and instead of the 152 bytes the two new hooks cost while they were copied into every writer. Allocations per request are unchanged, and `BenchmarkETag` reports 6 percent fewer bytes; `reports/bench/2026-12-13_benchstat-shared-config.txt` holds the comparison.

### Fixed

- Tests and benchmarks that came out of old status reports: `server` sends 100 concurrent requests through one middleware with three kinds of `If-None-Match` (`TestSpec_MiddlewareUnderConcurrentRequests`), pins that `Validate` never mutates the package-level sentinel (`TestNewInvalidConfig_ReturnsFreshInstances`), and tests the hooks and their counters case by case; `entitytag` and `server` gain `BenchmarkParseETag`, `BenchmarkParseETagList` and `BenchmarkHexEncodeUint64`, and the README carries a benchmark table.
- `scripts/test-check-ci-run.sh` failed in CI on a one-commit-deep checkout, where `HEAD^` does not exist, and turned the Workflow Policy job red on the first commit that carried it (run 49201390934). The harness builds its own two-commit repository under the cache directory now, so its cases run anywhere and depend on neither the clone's history nor its remote.

## [0.7.0][nested-0.7.0] - 2026-12-14

The nested-module train, released in the same staircase as root [0.8.0] — full notes above. Module-level deltas: `server` gains `ETagConfig.OnFlush` and `ETagConfig.OnHijack`, two new exported fields, which is why the train takes a minor bump, and the smaller per-request writer; `metrics` counts both hooks in `Counters.Flushed` and `Counters.Hijacked`; `entitytag` and `client` have no change to their packages and take the train version through the staircase.

## [0.7.2] - 2026-12-13

Released in one bottom-up staircase with the nested-module train **v0.6.3** (`entitytag/`, `server/`, `client/`, `metrics/` — see [0.6.3] below); the root tag is the release commit and fires `release.yml`.

**Upgrade note.** `MatchesIfMatch` is strict now: a value that is neither `*` nor a list of entity-tags never matches (RFC 9110 §13.1.1 step 3), where a malformed value used to match on its well-formed elements. The other two changes correct values that were read wrongly before, so well-formed requests behave as they always did. Nothing changes for a consumer that only passes request headers to the middleware or to `MatchesIfNoneMatch`, except that it gains the fix below. On 2026-12-13 a search of the sibling repositories found 16 call sites in 8 repositories, all of that kind, and none calling `MatchesIfMatch` or `ParseETagList`.

### Added

- A machine-checked reference for the entity-tag grammar under `spec/lean` (a Lean 4 package that no Go code imports): an executable RFC model, a line-by-line transcription of the `entitytag` parser, and theorems relating the two. `MatchesIfMatch` is the RFC 9110 §13.1.1 evaluation; `ParseETag` equals the RFC model except for three documented leniencies; the lenient list read is exact on well-formed lists, and junk costs only its own element. A 10,489-input conformance corpus (`spec/lean/corpus/entitytag.tsv`) is replayed against the real Go code by the `entitytag/conformance*_test.go` tests. `scripts/check-lean-oracle.sh` builds the spec, audits its axioms, regenerates the corpus and demands it be identical, then replays it; `scripts/pre-release-check.sh` calls it.
- `scripts/test-check-lean-oracle.sh`: negative tests for that gate. It clones the committed HEAD into a throwaway directory, plants eight faults one at a time (a `sorry`, a stale corpus, a lenient `MatchesIfMatch`, a renamed and a skipping conformance test, an empty corpus, a wrong toolchain pin, a `PATH` without `lake` and `nix`) and demands the gate's own failure for each. The untouched clone has to pass first, and a fault that changes nothing fails the run. Run it after editing `scripts/check-lean-oracle.sh`.
- `docs/rfc7232-conformance.md`: the requirement table for the entity-tag parser, its four documented deviations (D2 to D5), and what the reference does and does not prove.
- Fuzz targets for the entity-tag parser in `entitytag/entity_tag_fuzz_test.go`, both in the CI fuzz job: `FuzzParseETag` holds `ParseETag` to the RFC 7232 §2.3 grammar on every input where no documented deviation applies, and `FuzzExtractRawETags` checks the element scanner against a reference reader that was written independently of it.

### Changed

- `MatchesIfMatch` fails closed: a value that is neither `*` nor a list of entity-tags never matches, as RFC 9110 §13.1.1 step 3 prescribes. Before, it salvaged entity-tag-shaped elements out of malformed values, so `If-Match: "a", *` or `"a", "a b"` matched `"a"`. Only `MatchesIfNoneMatch` and `ParseETagList` keep that leniency (deviation D4).
- `ParseETagList` on a malformed value keeps every element shaped like an entity-tag and drops the rest; it never returns a tag with a double quote inside. List reading moved to `entitytag/precondition.go`.
- The release gate's clone check (`art-dupl` in `scripts/pre-release-check.sh`) fails on any clone beyond the four accepted groups (2 arms each in `server/etag.go`, `client/transport.go`, `client/rebuild.go`, `client/header.go`) instead of demanding exactly three. art-dupl groups clones across the whole repository, so an accepted pair that sinks below the tool's bar or resurfaces is not drift; the `client/header.go` switch-default pair did both, on 2026-11-17 and on 2026-12-13.
- CI runs on go1.27.5, and the toolchain pin works now. The Vulnerabilities job had been red since 2026-12-11: `actions/setup-go` exports `GOTOOLCHAIN=local`, which overrides any job-level value, so the job-level `GOTOOLCHAIN` pins this repository carried from 2026-09-11 on (and the 0.7.1 note that raised them) never took effect. Every job ran on whatever setup-go's manifest listed for the `go 1.27` directives, go1.27.4, and three standard-library advisories with fixes in go1.27.5 — GO-2026-7049, GO-2026-7051 and GO-2026-7052, all in `net/http` — reach this repository's code through `http.Transport.RoundTrip`. `ci.yml` now carries one workflow-level `GO_TOOLCHAIN` and a pin step right after every `setup-go` step; the Vulnerabilities job uses it with `+auto`, so go1.27.5 is its floor and a `govulncheck@latest` that needs a newer Go can still fetch it. The release gate checks the value and the step after every `setup-go`, and fails on a job-level `GOTOOLCHAIN`. The `go` directives stay minor-form `go 1.27`.

### Fixed

- `ParseETagList` and `MatchesIfNoneMatch` read a backslash as an escape, the way a quoted-string would be parsed. RFC 7232 Appendix A removed quoted-string from the ETag ABNF: a backslash is ordinary data. `If-None-Match: "a\", "b"` collapsed into one bogus tag, so neither of its two real tags matched and the client got a `200` with the full body instead of a `304`; the list path could also return a tag with a double quote inside, violating the contract `NewETag` states. An element scanner now closes each element at its first double quote. The middleware's outcome is pinned end to end by the malformed-list rows of `TestNew_IfNoneMatch` in `server/conditional_test.go`, and `MatchesIfNoneMatch` takes 14 to 18 percent less time per call at unchanged allocations.
- `scripts/check-lean-oracle.sh` left its temporary files behind on every failure path: the regenerated corpus, its diff and the test output were removed only when all steps passed, so a failed run left up to two files in the temp directory. An `EXIT` trap removes them now, and `scripts/test-check-lean-oracle.sh` fails when the gate leaves anything behind.

## [0.6.3] - 2026-12-13

The nested-module train, released in the same staircase as root [0.7.2] — full notes above. Module-level deltas: `entitytag` carries both changes (the element scanner that reads a backslash as data, and the fail-closed `MatchesIfMatch`); `server` re-exports them on its alias surface, so its middleware now answers `304` for an `If-None-Match` list with a backslash in a tag; `client` and `metrics` take the new `entitytag` through their requirements. No other public-API change.

## [0.7.1] - 2026-11-18

Released in one bottom-up staircase with the nested-module train **v0.6.2** (`entitytag/`, `server/`, `client/`, `metrics/` — see [0.6.2] below); the root tag is the release commit and fires `release.yml` for the first time end to end.

### Added

- `scripts/doc-snippet-refs`: a README/docs symbol checker (ported from httputil) verifying that every Go code fence in markdown references only exported symbols that actually exist in the workspace packages — markdown snippets are never compiled, so renamed or removed APIs used to ship silently. Wired into CI as the `doc-snippets` job; all current README and `docs/*.md` fences verified resolving, and the checker's failure path mutation-tested.
- DOMAIN_LANGUAGE glossary entries for the metrics vocabulary: "Hit ratio" (`NotModified / Generated`, exact denominator, 0 before any tag is computed) and "Adopted tag" (handler-provided ETag respected via `SkipIfPresent`; its 304s fire `On304` without `OnETagGenerated` and can push the ratio above 1).

### Changed

- File layout refactor: every oversized Go file split along cohesive domain seams — `server/etag.go` gained `server/config.go`; `client/transport.go` gained `client/rebuild.go`, `client/header.go`, and `client/body.go`; the largest test files (`server/etag_test.go`, `server/etag_bdd_test.go`, `client/transport_test.go`, `client/spec_test.go`, `entitytag/entity_tag_test.go`) split into per-topic suites. All Go files now sit under the 350-line file-size gate; declaration conservation was parser-audited against the pre-split tree (`d992d94`); package paths and the public API are unchanged, so consumers are unaffected.
- CI pins raised: the golangci-lint install moved v2.14.0 → v2.15.0 and the four pinned-job `GOTOOLCHAIN` values moved go1.27.1 → go1.27.4. The lint bump follows httputil's 2026-11-14 triage of v2.15's signature-based wrapcheck detection: the errorfamily clone call sites in this repo (`WithContext`/`WithCause`) are classified wrapped errors, and the four matching `ignore-sigs` entries in `.golangci.yml` cover them — verified green locally with the v2.15.0 binary across all five modules. The toolchain bump closes the GO-2026-6859 / CVE-2026-97054 exposure (HTTP/1 crash in `http.MaxBytesReader`, fixed in go1.27.4) the same way httputil's CI pins were raised.
- Dedup pass: the two duplicated `err != nil` fail-and-exit blocks in `scripts/doc-snippet-refs` collapsed into a `fail(stage, err)` helper with named exit codes, and the art-dupl release gate re-baselined from 4 to 3 accepted groups — now pinned per file (2 arms each in `server/etag.go`, `client/transport.go`, `client/rebuild.go`) instead of count-only, because a count-only gate had silently masked a composition swap: the new scripts pair slipped into the report while the retired switch-default pair dropped below the tool's actionability bar, count unchanged. The baseline lives at `reports/dupl/2026-11-17_art-dupl-baseline.txt`.
- Dependency bump: `go-error-family` v0.11.0 → v0.12.0 (server directly; metrics and the root shim transitively) — v0.12.0 makes `(*Error).Unwrap` nil-receiver safe, so typed-nil unwrap panics can no longer reach callers that forward concrete pointers into `error` interfaces. No API changes.
- Go-directive policy settled: all six directives (five `go.mod` + `go.work`) stay deliberately minor-form `go 1.27` — a patch-form floor re-poisons every consumer's `go` directive through MVS (the v0.6.1 de-poisoning; owner ruling 2026-11-18). The 2026-11-17 patch-raise to 1.27.1 was the mistake, not the daemon's relaxing rewrites it tried to "restore"; README badge/upgrade note, AGENTS.md, and TODO_LIST #9 now state the same truth.
- Root module: `require` moved to `server` v0.6.2 (the deprecated shim rides the nested train and stays one minor ahead of it until v1.0.0 deletes it).

### Fixed

- `scripts/pre-release-check.sh`'s `go work sync` idempotency step had a latent chicken-and-egg: it was added mid-cycle (2026-11-17, when the train tags existed) and had never faced a pre-tag tree — `go work sync` insists on reading the sibling `go.mod` files from VCS even though the version-qualified `go.work` replaces divert every build/test/lint step. The gate now tolerates exactly the pre-tag "unknown revision" failure shape for the internal train modules and demands a post-staircase re-run to full green; any other sync error still fails. The release playbook's "never needs the sibling tags" promise was corrected to match (validated by the v0.6.2/v0.7.1 staircase).
- Root-module error audit: `scripts/doc-snippet-refs` carried an unsuppressed `fmt.Errorf` under `--enforce-samber-oops` — a policy that cannot apply to the stdlib-only root module — plus a bare-error-return advisory; both sites now carry documented `//nolint:erraudit` directives. `scripts/pre-release-check.sh`'s nolint audit now covers the root module and runs with the error audit's strictness flags: a flagless `nolint-audit` judges enforce-flag suppressions stale, the exact failure mode this fix closed before the next release hit it.
- `ci.yml`: the five intentional unquoted `$PACKAGES` expansions (multi-module pattern sets need word-splitting) now carry `shellcheck disable=SC2086` directives — actionlint exits 0 with them and the PACKAGES parity check still reads the literal env line. `ROADMAP.md`: the entitytag package link pointed outside the repo (`../entitytag/README.md`); now repo-relative.
- `scripts/pre-release-check.sh` toolchain parity gate rewritten twice in one cycle, ending at the settled policy: the 2026-11-14 CI pin raise (go1.27.4, GO-2026-6859 closure) had left the old exact-match gate unsatisfiable — a latent red no release had hit yet; the first generalization (2026-11-17) required the directive patch-anchored (X.Y.Z) and "restored" 1.27.1, misreading minor form as daemon drift; the owner ruling of 2026-11-18 inverted that, and the gate now encodes it: the six go directives (five go.mod + go.work) uniform, CI `GOTOOLCHAIN` pins uniform, at least three of them, and never below the directive — pins may legitimately run ahead (TODO_LIST #9 owns the local-toolchain follow-up).

### Documented

- Docs-gates corpus brought to green: 13 inline verdicts/routings across the 2026-08→09 reports (the 11 replay-flagged audit-all items, the GOTOOLCHAIN-lesson freshness item — landed in crush-config at `8fe2ed2` — and the README `Code`/`Domain` routing item, already documented at `README.md:379`); `TODO_LIST.md` #2/#3/#4 amended to own the routed tests and templates, plus a new #9 row for the remaining `go 1.27.4` floor bump; the 54-day-old `2026-09-24` full-audit report archived behind a Live-remainder banner after its own loose-end items got verdicts.
- The "no fuzz target for `metrics/`" decision in AGENTS.md testing conventions: the package is pure atomic counters with no parsing or input-dependent branching, so fuzzing has no oracle to violate; the counter invariants are pinned by behavior tests. Recorded to preempt future fuzz-coverage audits re-flagging it.
- A dated drift banner on `docs/review-and-roadmap.md`: the 2026-08-07 audit predates the five-module split, its file-layout table and flat-package phrasing are frozen as of the audit date, Open Question 3 was answered by the split, and Open Question 1 evolved (the `client/` module took the repo into RFC 9111 stored-response caching).
- `reports/bench/2026-10-15_metrics-hook-overhead-count6.txt`: the `-benchmem -count=6` metrics benchmark baseline the repo's benchmark discipline asks for (hook overhead vs plain no-hooks ETag generation).

## [0.7.0] - 2026-11-04

Root-module-only release, recorded retroactively: it was tagged with no CHANGELOG section, which also made `release.yml`'s notes extraction fail (the GitHub Release page was created manually afterwards, as a pre-release with a bare compare link). Content: the deprecated root shim's dependency graph refreshed at `89a6bf3` — entitytag indirect v0.6.0 → v0.6.1, go-error-family indirect v0.11.0 → v0.12.0; no code changes. The nested modules were not re-tagged (they stayed at v0.6.1), breaking the one-staircase-one-train convention; the 2026-11-18 v0.6.2 + v0.7.1 staircase restores it, with root remaining one minor ahead until v1.0.0 deletes it.

## [0.6.2] - 2026-11-18

The nested-module train, released in the same staircase as root [0.7.1] — full notes above. Module-level deltas: `server` and `metrics` pick up `go-error-family` v0.11.0 → v0.12.0 (nil-receiver-safe `Unwrap`); `entitytag` and `client` are internal-layout re-tags (per-topic test suites; `client/transport.go` split into `rebuild.go`/`header.go`/`body.go`) with zero public-API change, cut to keep the shared train moving.

## [0.6.1] - 2026-10-03

### Changed

- **All five module `go` directives back to minor form (`go 1.27`)** — root, client, entitytag, metrics, server re-tagged as the fleet supply-side de-poisoning (go-version-auto-configure campaign, 2026-10-03): a patch-form floor (`1.27.1`) re-poisons every consumer's `go` directive through MVS (`go mod tidy` raises the directive to the highest dependency floor). Internal pins moved to the v0.6.1 generation in the same motion; go.work replaces updated to the v0.6.1 keys and its directive dropped to `go 1.27`. Proxy `.mod` for all five tags verified post-push. Also carries the previously-Unreleased Added/Changed/Fixed items below.

### Added

- Automated GitHub Releases (OQ3, owner: automate): pushing the root `v*` tag triggers `.github/workflows/release.yml`, which extracts the matching CHANGELOG section as the release notes (failing loudly when the section was not cut) and publishes the Release as Latest, idempotently; nested module tags deliberately get no Release pages — the Go module proxy is their consumer interface.
- `server/entity_parity_test.go`: a stdlib go/ast parity guard asserting every `entitytag` export exists on the server package's re-export surface (closing the unguarded `server ↔ entitytag` shim), plus a behavioral spec for the previously 0%-covered `ParseETagList` wrapper.
- `entitytag`: own-module `TestStrength_IsValid` specs (both valid values, out-of-range and negative arms).
- art-dupl baseline tracking + enforcement (OQ8, owner: enforce): the release gate runs `art-dupl -t 1 --type-aware` and fails unless exactly the 4 accepted clone groups are shown (`reports/dupl/2026-09-23_art-dupl-baseline.txt`; each group's accept rationale is documented in `AGENTS.md` Non-Obvious Behaviors).
- `Validate()` documents its divergence from `New()` (reject-on-invalid vs clamp-to-default) and when to call it (OQ9: validation and defensive defaults are different jobs).

### Changed

- CI single-sources the five-module package pattern set as a workflow-level `PACKAGES` env (was duplicated across run steps), and the release gate gained a workflow↔script agreement check that fails loudly if the two pattern sets ever diverge.

### Fixed

- Nothing yet.

## [0.6.0] - 2026-09-23

### Changed

- **Module split: one module becomes five.** Each package is now its own Go module released on a shared version train: `github.com/larsartmann/go-etag/entitytag` (zero dependencies), `…/server` (deps: entitytag, go-error-family), `…/client` (dep: entitytag — client consumers no longer pull the server middleware), `…/metrics` (dep: server), and the root module reduced to the deprecated v0.1.x alias shim (deleted at v1.0.0 as planned). All import paths are unchanged; a module's tag now delivers exactly what that module needs (`go get …/client` stops dragging in server code). A committed `go.work` (with version-qualified dev-only replaces) joins the five modules for local development and CI; every go.mod stays replace-free so proxy consumers always resolve tagged versions. Design record: `docs/modularization/2026-09-23_modularization-proposal.html`; release procedure (bottom-up tag staircase) in `AGENTS.md`.

### Fixed

- CI fuzz job silently no-op'd on the parser targets: `FuzzParseETag` and `FuzzParseETagList` moved to `entitytag/` on 2026-09-18 but the workflow still fuzzed `./server/...`, which exits 0 with "no fuzz tests to fuzz" — both targets had not run since the move. They now run under `./entitytag/...`.
- `go` directive drift (second daemon relaxation, `6f15f81`): all five go.mod files now pin `go 1.27.1`, and `scripts/pre-release-check.sh` parity checking is exact-match (anchored) across every go.mod instead of substring-based.
- The first multi-module CI push shipped with `go.work` untracked (`1dd026b`): the daemon's `.gitignore` regeneration had re-added the ignore, so the daemon's own commit silently skipped the file and all four jobs ran red. Durable fix: `!go.work`/`!go.work.sum` negation lines outside the buildflow-managed marker block, plus a release-gate assertion that `git ls-files go.work` is non-empty.
- The govulncheck workflow step passed the five-module pattern set as one quoted argument through the action's input, matching no packages (`e8ee5f4`): replaced with an explicit `govulncheck` step over the full pattern set, keeping the job's unpinned-toolchain doctrine.

## [0.5.0] - 2026-09-23

### Added

- **`metrics` package** (`metrics/`): ready-made atomic counters for the server package's observability hooks, moved in from `httputil/etagmetrics` (httputil v1.3.0's separate Go module — co-located here so the companion lives next to the hooks it counts, ships on go-etag's release cadence, and needs no cross-repo version pinning; see `docs/planning/archived/2026-09-22_23-25_move-etagmetrics-into-go-etag-metrics.md`). `metrics.Attach(cfg)` installs counting hooks on a copy of the consumer's `etag.ETagConfig` and returns the modified config plus a `*Counters`; hooks already present are preserved and run after the counting hooks, so consumer instrumentation (Prometheus exporter, slog logger) and these counters coexist on one config. `Snapshot()` copies the values. `HitRatio()` corrects the formula shipped in httputil v1.3.0: it is now `NotModified / Generated` — `On304` fires in addition to `OnETagGenerated` for computed tags, so `Generated` alone already counts every tag-computing response and the old `NotModified / (Generated + NotModified)` double-counted every 304 (fresh GET + conditional 304 reported 1/3 instead of 1/2). Documented caveat: 304s on handler-adopted tags (`SkipIfPresent`) fire `On304` without `OnETagGenerated` and can push the ratio above 1. Includes hook-overhead benchmarks (`BenchmarkETagMetricsHookOverhead` vs `BenchmarkETagPlainNoHooks`, ~9 ns/op measured) and an adopted-tag contract test.
- GoDoc examples for the typed error surface (server): `ExampleCode` (family constructor + classification readout), `ExampleDomainOf`, and `ExampleInDomain`, each with `// Output:` directives.
- GoDoc examples for the shared domain type (`entitytag`): `ExampleParseETag` (wire-format round-trip including the weak form and a refused unquoted value), `ExampleETag_weakVsStrong` (weak vs strong RFC 7232 §2.3.2 comparison contrasted on one tag pair), and `ExampleParseETagList` (ordered strong/weak list parse; the wildcard is not an entity-tag), each with `// Output:` directives.
- GoDoc examples for the freshening policy constructors (client): `ExampleFreshenPerRFC` (the §4.3.4 default — every revalidation-provided field replaces the stored one) and `ExampleFreshenNone` (freshening off — every stored field survives the rebuild), mirroring `ExampleFreshenPolicy`.
- `BenchmarkTransportHeadFreshening` (client): isolates the RFC 9111 §4.3.5 freshening path so the 2026-09-11 dedup's cost is measured, not assumed — +432 B/op and +3 allocs/op per freshening HEAD against the pre-dedup arm (`reports/bench/2026-09-23_{before,after}-head-freshening.txt`, captured in git worktrees); the stored-validator change's missing before-state is filed alongside (`reports/bench/2026-09-23_before-typed-code-stored-validator.txt`).
- `scripts/pre-release-check.sh`: the full local release gate as one command — build, vet, race, lint, fmt-diff, type-aware erraudit (with the `[feature:logger]` filter), nolint-audit, `go mod verify`, replace/pseudo-version bans, and go-directive ↔ CI-pin parity (the check that catches silent go.mod relaxations).

### Changed

- The client cache stores its validator as a parsed `entitytag.ETag` computed once at store time (`storedResponse` carrying a `storedValidator` identity: the wire string replayed verbatim as `If-None-Match`, plus the parsed form), so §4.3.5 HEAD-confirmation and §4.3.4 304 mismatch-restore reuse the parsed form instead of re-parsing the stored string on every comparison. Behavior is unchanged, including the rule that an unparseable stored validator never matches. Baselines: `reports/bench/2026-09-18_baseline-typed-code-stored-validator.txt` and `reports/bench/2026-09-23_before-typed-code-stored-validator.txt` (the recovered before-state).

## [0.4.0] - 2026-09-18

### Added

- Shared `entitytag` package: the RFC 7232 §2.3 entity-tag domain type (`ETag`, `Strength`, `Strong`/`Weak`, `NewETag`, `ParseETag`, `ParseETagList`, `MatchesIfNoneMatch`, `MatchesIfMatch`) moved out of the server package so the client cache and the server middleware share one typed validator with no `client → server` dependency. The server package re-exports the full surface via type aliases and wrapper functions, so `etag.ETag` and every existing import keeps compiling unchanged. New: `Strength.IsValid` (exported from the formerly unexported validity check used by `Validate`).
- Typed error-code surface in the server package (mirrors httputil): `Code` with six family constructors (`Rejection`, `Conflict`, `Transient`, `Corruption`, `Infrastructure`, `Orchestration`) plus matching `Wrap*` methods, a `Domain` type, and `DomainOf`/`InDomain` helpers so consumers can route classified errors by failing component without string parsing.
- `ExampleFreshenPolicy`: a GoDoc example showing `FreshenFields` restricting 304 freshening to `Retry-After` while the stored `Date` survives and the validator flows through.
- `ExampleETagConfig_Validate` (server): a GoDoc example pinning the sentinel contract — `Validate` returns a fresh context-bearing error that `errors.Is` matches against `ErrInvalidConfig` by code and family, never the sentinel instance itself.

### Changed

- Client validator comparison is typed: `weaklyMatchesValidator` now delegates to the shared `entitytag` parser and weak comparison instead of hand-rolled `W/`-prefix string stripping. Behavioral edge: a header value that does not parse as an RFC 7232 §2.3 entity-tag (unclosed quote, bare `*`, lowercase `w/`) can never weak-match anything, so HEAD-confirmation and 304 mismatch-restore treat it as a non-match instead of comparing raw strings. Benchmark-neutral (parse is allocation-free; `reports/bench/2026-09-18_{before,after}-typed-validator.txt`).
- CI: the `GOTOOLCHAIN` toolchain pin moved from workflow level to the test, lint, and fuzz jobs; the govulncheck job is deliberately unpinned so its `govulncheck@latest` install can fetch a newer Go toolchain instead of failing.
- Minimum Go is now 1.27.1 (go.mod directive) and `go-error-family` is bumped to v0.10.1; the test, lint, and fuzz CI pins were synced to `go1.27.1` to match. Consumers on older toolchains must upgrade Go to consume this version.
- `docs/rfc9111-conformance.md`: a new "Interpretation decisions" section records the RFC judgment calls (304-`no-store` update ≠ storage, `no-store` HEAD neutrality, unprovable HEAD identity means stale, `FreshenOn304` is 304-scoped).
- `ErrInvalidConfig` (server package and the deprecated root shim) is declared as the `error` interface instead of `*errorfamily.Error` (erraudit's sentinel guard rejects concrete-typed sentinels). `errors.Is(err, ErrInvalidConfig)` matching is unchanged — matching is by code and family, not identity — and `Validate` still returns context-bearing classified errors derived from the same code and message. Consumers assigning the sentinel to a `*errorfamily.Error` variable must switch to the interface type or `errors.AsType`.

### Fixed

- `FreshenFields()` with no arguments now returns the `FreshenNone` policy instead of a named-fields policy with an empty list (identical behavior, honest representation; documented on the constructor).

## [0.3.1] - 2026-09-11

### Changed

- CI: the pinned GitHub Actions group (checkout, setup-go, upload-artifact) was bumped via Dependabot PR #1, clearing the Node 20 deprecation warnings; the merged run is green. Docs and CI only — `go.mod`, `go.sum`, and every `.go` file are byte-identical to v0.3.0.

## [0.3.0] - 2026-09-11

### Added

- `client/spec_test.go`: an RFC 9111-grounded test suite for the client transport, motivated by a field report of a CDN serving a two-day-stale 200 (Age: 137882) whose ETag faithfully described the stale entity. Pins Age surfacing, §4.3.4 freshening, stored-validator persistence, the no-store storage ban (§3), §4.4 invalidation, HEAD bypass, and caller-owned `If-None-Match`.
- RFC 9111 §4.4 conformance: a non-error (2xx/3xx) response to an unsafe request method (anything but GET/HEAD/OPTIONS/TRACE) now invalidates the stored entry for that URI, so a mutation cannot leave a pre-mutation body waiting to be rebuilt.
- `client/integration_test.go`: a real `httptest.Server` + `http.Client` round trip verifying canonical header forms, the bodiless 304, and Age freshening against production net/http rather than stubs.
- Five unpinned RFC statements now have conformance tests: the 304's mandatory 200 metadata (RFC 7232 §4.1), the case-sensitive `W/` weak prefix (RFC 7232 §2.3), §4.4 invalidation scoped to the mutated URI only, the never-store rule for validator-less 200s, and weak-comparison adoption of a 304's `W/`-marked validator (RFC 9110 §8.8.3.2).
- `deprecated_test.go`: an export-parity suite for the deprecated root shim — compile-time type-identity assertions plus behavior smoke tests through every re-exported wrapper, so alias drift breaks the build instead of silently splitting the domain (root package coverage 0% → 100%).
- Client branch-coverage specs: `freshen` skip-guard on concurrent replacement, the store path when a body refuses to Close, `weaklyMatchesValidator` edge table, `mergeHeader` exact-key/canonical-fallback duality, and passthrough of a contract-violating `(nil, nil)` from `next` (client coverage 94.3% → 97.7%).
- Client spec pin-ups: only a 200 with a validator is stored (201/206/304/500 pass through), a `no-store`-carrying 304 still freshens and rebuilds, the exhaustive safe/unsafe method table, additive freshening of fields the stored response lacked, and Age monotonicity across repeated revalidations.
- `client/fuzz_test.go`: `FuzzHasNoStoreDirective` fuzzes the untrusted `Cache-Control` parser with a soundness property (a literal top-level `no-store` directive is always detected) and a CI fuzz job mirroring the server's.
- `server/integration_test.go`: real-wire server tests pinning Content-Length framing on 200s, HEAD body suppression with advertised length, and a bodiless 304 without Content-Length over TCP.
- `TestIntegrationUnsafeMethodInvalidatesThroughRealServer`: §4.4 invalidation verified through a real server — a 204 PUT forces the next GET to refetch unconditionally.
- `Example_ageAwareStalenessCheck`: documents rejecting edge-served stale entities via the surfaced Age header.
- RFC 9111 §4.3.5 HEAD-based freshening: a HEAD 200 whose validators match the stored entry (ETag weakly, Last-Modified exactly) and whose Content-Length matches the stored body updates the stored metadata via the §3.2 update rules; any mismatch — or an incomparable validator — marks the entry stale so the next GET refetches; a `no-store` HEAD does neither. HEAD remains never conditional and never rebuilt. Pinned by a table-driven spec suite and a real-server integration test.
- Request-side `Cache-Control: no-store` handling (RFC 9111 §5.2.2.5 request directive): a `no-store` GET bypasses the cache entirely (no validator injection, no rebuild, no storage), a `no-store` HEAD skips freshening, and unsafe methods still invalidate (deletion stores nothing).
- `docs/rfc9111-conformance.md`: a requirement-by-requirement RFC 9111 conformance table (done / documented deviation / not-applicable) citing the pinning test for every row, linked from the README compliance section.
- Benchmark baselines under `reports/bench/` (`-benchmem -count=6`): before/after the lazy-key change and a full post-§4.3.5 baseline, replacing smoke runs.

### Changed

- **BREAKING (pre-1.0):** `Options.PreserveOn304 []string` is replaced by `Options.FreshenOn304 FreshenPolicy` with the constructors `FreshenPerRFC()` (the zero value, selecting the §4.3.4 default), `FreshenFields("X", …)` (restrict freshening to named fields), and `FreshenNone()` (disable it). The nil-vs-empty-slice overload is gone and the name no longer lies about what the option governs.
- Cache keys are now derived lazily: `KeyFunc` runs only for GET lookups and for non-GET responses that actually trigger invalidation, so plain non-GET passthrough never pays key derivation (~19% faster, one fewer allocation per passthrough round trip).
- CI hardening: `GOTOOLCHAIN: go1.26.7` env pin (the setup-go manifest can lag go.dev; keep in sync with go.mod), a pinned `govulncheck` job (`golang/govulncheck-action` v1.1.0), and golangci-lint bumped v2.12.2 → v2.13.2 in CI to match the local toolchain.
- Linting migrated from the deprecated `exhaustruct` to `exhaustruct_v5` (deprecation-free runs; v5 settings use `ignore-patterns` regexes, and `//nolint:exhaustruct_v5` directives are required on intentional zero values).
- README: client options updated for `FreshenOn304`; a new "Cache policy: who owns which headers" section (the transport owns validators; callers own `Cache-Control`/`Vary`; place the ETag middleware beneath compression so tags describe the final representation); HEAD-freshening and request-`no-store` bullets.
- `CONTRIBUTING.md` rewritten for the current workflow: commands, lint constraints, testing conventions, benchmark discipline, and the CI job description.
- `MaxBodyBytes` semantics documented: the cap counts decoded bytes when net/http transparently decompresses the body (`client/options.go`).
- Age-omission semantics documented in `client/doc.go`: a 304 without `Age` freezes the last known age instead of resetting it.
- Ecosystem sweep (GitHub code search): every known consumer remains in-house (six LarsArtmann repositories); no external consumers found.
- A revalidation 304 now freshens the stored entry itself (RFC 9111 §4.3.4), so the validator the 304 returns replaces the stored one for subsequent requests, and freshened metadata persists across rebuilds.
- Rebuilt responses now carry `Uncompressed` when the stored body is the form net/http transparently decoded, so downstream consumers see honest body metadata.

### Fixed

- Stale `Age` no longer survives 304 rebuilds: a 304 reporting a grown Age updates the rebuilt response, so an edge cache's age cannot run backwards through revalidation (the field report's masked symptom).
- A 304 declaring a validator that does not weak-match the one it just validated (a broken server's claim of a different representation) no longer replaces the stored validator or the rebuilt response's ETag, per the RFC 9111 §4.3.4 validator filtering.
- Responses carrying `Cache-Control: no-store` are no longer stored (RFC 9111 §3); their bodies still stream through intact.
- A caller-supplied `If-None-Match` is no longer clobbered by the stored validator; a 304 answering the caller's own conditional passes through instead of being rebuilt from the transport's entry.
- Hop-by-hop fields (Connection and its listed fields, Keep-Alive, Proxy-*) are stripped from stored responses per RFC 9111 §3.1, so they cannot be resurrected by later rebuilds.

## [0.2.0] - 2026-08-16

### Added

- `client` package (import `github.com/larsartmann/go-etag/client`, package name `etagclient`): a client-side conditional GET cache as an `http.RoundTripper`. `NewTransport(next, opts)` replays stored validators as `If-None-Match` and rebuilds 304 responses into the cached 200 the caller expects.
- `etagclient.Options`: `KeyFunc` (credential scoping hook; defaults to the request URL), `MaxEntries` (FIFO bound, default 256), `MaxBodyBytes` (cached-body cap, default 1 MiB; oversized responses pass through uncached), `PreserveOn304` (headers merged fresh from the 304 onto the rebuilt 200, default `["Date"]` per RFC 7232 §4.1), and `FromCacheHeader` (optional from-cache marker).
- `etagclient.Transport.Stats()` returning `Stats{Hits, Stored, Entries}` for cache telemetry.
- GoDoc example `ExampleNewTransport` demonstrating a full store-then-revalidate round trip.
- `ETagConfig.OnETagGenerated func(ETag)`: observability hook firing each time the middleware computes and sets a new entity-tag from the buffered body. Does not fire for handler-provided tags adopted via `SkipIfPresent`. Pairs with `On304` to derive cache hit ratios.
- `ETagConfig.On304 func(ETag)`: observability hook firing after a 304 Not Modified is committed, with the matching entity-tag regardless of tag source. Fires in addition to `OnETagGenerated` (which fires first).
- `ETagConfig.OnBufferOverflow func(int)`: observability hook firing at most once per response when the body exceeds `MaxBufferSize` and the response degrades to streaming without an ETag. The argument is the exceeded limit. Handler-initiated `Flush()` does not fire it.
- GoDoc example `ExampleNew_observabilityHooks` deriving a cache hit ratio from the new hooks.

### Changed

- The server middleware moved to `github.com/larsartmann/go-etag/server` (package name stays `etag`, so migration is a pure import-path swap with zero call-site changes). The root package `github.com/larsartmann/go-etag` is now a deprecated alias shim for the server package: every v0.1.x identifier remains available unchanged, with `// Deprecated:` markers nudging consumers toward the new import path. The shim will be removed in v1.0.0.

## [0.1.1] - 2026-08-14

### Changed

- `Middleware` is now a type alias (`type Middleware = func(http.Handler) http.Handler`) instead of a distinct named type, making it fully interchangeable with the standard middleware signature without an explicit conversion step. Backwards compatible — existing code compiles unchanged.

### Fixed

- Replaced the proprietary LICENSE with the MIT License.

## [0.1.0] - 2026-08-07

### Added

- RFC 7232 HTTP ETag middleware that buffers GET/HEAD response bodies, computes entity-tags, and handles `If-None-Match` conditional requests with `304 Not Modified` responses.
- Dedicated `ETag` value type with `Strength` enum (`Strong`/`Weak`) encoding RFC 7232 §2.1 validator semantics directly in the type system.
- `StrongEqual` and `WeakEqual` methods implementing both RFC 7232 §2.3.2 comparison functions.
- `ParseETag` and `ParseETagList` for parsing entity-tags from wire format (quote-aware, handles escaped quotes and commas inside quotes).
- `MatchesIfNoneMatch` (weak comparison) and `MatchesIfMatch` (strong comparison) exported helpers for manual conditional-request evaluation.
- `SkipIfPresent` config field to respect handler-set ETags instead of overwriting them.
- `Skip` config predicate to exclude specific routes from ETag processing (SSE, large downloads, streaming).
- `HashFunc` accepts `func([]byte) string` for arbitrary opaque-tag values (not just uint64 hashes); defaults to FNV-64a.
- RFC 7230 §3.3 compliance: HEAD responses set `Content-Length` without sending a body.
- RFC 7232 §4.1 compliance: 304 responses strip `Content-Length`.
- Classified errors via `go-error-family` for retry-aware observability with `OnError` callback hook.
- BDD-style spec suite (`etag_bdd_test.go`) mapping RFC 7232 sections to behavioral expectations.
- Fuzz tests for `ParseETag` and `ParseETagList` verifying no panics and round-trip integrity on arbitrary input.

[Unreleased]: https://github.com/LarsArtmann/go-etag/compare/v0.8.0...HEAD
[0.8.0]: https://github.com/LarsArtmann/go-etag/compare/v0.7.2...v0.8.0
[nested-0.7.0]: https://github.com/LarsArtmann/go-etag/compare/entitytag/v0.6.3...entitytag/v0.7.0
[0.7.2]: https://github.com/LarsArtmann/go-etag/compare/v0.7.1...v0.7.2
[0.6.3]: https://github.com/LarsArtmann/go-etag/compare/entitytag/v0.6.2...entitytag/v0.6.3
[0.7.1]: https://github.com/LarsArtmann/go-etag/compare/v0.7.0...v0.7.1
[0.7.0]: https://github.com/LarsArtmann/go-etag/compare/v0.6.1...v0.7.0
[0.6.2]: https://github.com/LarsArtmann/go-etag/compare/entitytag/v0.6.1...entitytag/v0.6.2
[0.6.0]: https://github.com/larsartmann/go-etag/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/larsartmann/go-etag/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/larsartmann/go-etag/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/larsartmann/go-etag/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/larsartmann/go-etag/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/larsartmann/go-etag/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/larsartmann/go-etag/releases/tag/v0.1.1
[0.1.0]: https://github.com/larsartmann/go-etag/releases/tag/v0.1.0
