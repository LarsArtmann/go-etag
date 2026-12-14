# Release Playbook

The full release procedure for go-etag's five-module version train. The
summary lives in AGENTS.md; this file carries the detail. Living document —
update in place when a release validates or corrects a step.

## Single-module era (validated v0.1.0–v0.5.0)

- **Release commit style:** `chore(release): cut CHANGELOG vX.Y.Z` (matches
  v0.2.0/v0.3.0), CHANGELOG cut BEFORE tagging; empty `[Unreleased]`
  placeholders + compare links stay behind.
- **Run `scripts/pre-release-check.sh` on the exact release commit before the
  CHANGELOG cut** — one command for every locally checkable gate (build, vet,
  race, lint, fmt-diff, erraudit + nolint-audit, `go mod verify`,
  replace/pseudo-version ban, and go-directive ↔ CI-pin parity that catches the
  969d077 daemon-relaxation class of drift). v0.4.0 shipped with skipped steps
  (`go mod verify`, nolint-audit); the script exists so that class cannot recur.
- **The daemon can sweep the release-prep commit first** (v0.4.0: the CHANGELOG
  cut landed inside a `chore: auto-commit`). Harmless if the tree content is
  exactly the release content — verify the tag's `.info` hash on
  proxy.golang.org matches the intended commit, as done at v0.4.0 (16369cc).
  Under the auto-commit daemon the cut carries the daemon's own message:
  the cut is the commit that empties `[Unreleased]`, whatever it is called.
- **Tag format:** every tag is an annotated tag signed with the SSH signing
  key, created with `git tag -a <tag> -F <message file> <commit>`. The
  subject is `Release <tag>` and the body lists what changed since the
  module's last tag (v0.6.3 and v0.7.2 carry one; the v0.6.2 tags carry none).
  `git tag -v <tag>` must print `Good "git" signature for git@lars.software
with ED25519 key SHA256:1hFd8eVRpqKqgzmT6ZDG6RxkE9KdPiNabX5yHZPVTmw`.
- **v0.x GitHub Releases are published as Latest, non-prerelease** — house
  precedent (v0.1.0 → v0.5.0), a deliberate deviation from the go-release
  skill's `--prerelease` suggestion.
- **The consumer-facing gates are proxy.golang.org + sum.golang.org + a
  clean-room `go get`** — pkg.go.dev doc rendering lags by minutes and is NOT a
  release blocker; verify it eventually, not gate on it.
- **Tag only after CI is green on the exact commit** (workflow triggers on both
  master pushes and `v*` tags, so the tag gets its own frozen run).
- **The go-release skill lives at `~/.config/crush/skills/go-release/`** — load
  it for any release; it repays its reading cost in immutable-tag discipline.
- **v0.5.0 (2026-09-23, commit `af2b6d1`) validated the full loop with zero
  skipped steps**: pre-release-check.sh exit 0 on the exact commit, master
  pushed so CI ran green on it, annotated tag, frozen tag-run green, proxy
  `.info` hash == commit, sum.golang.org recorded, clean-room
  `go get …/metrics@v0.5.0` + Attach/HitRatio smoke, GitHub Release Latest,
  pkg.go.dev rendering verified within the hour. The floor decision (TODO_LIST
  #2) was resolved by restoring `go 1.27.1` (commit `45e68c8`) to match the
  README badge and all three CI pins.

## Multi-module era (from v0.6.0, after the 2026-09-23 split)

The single-commit discipline becomes a **bottom-up tag staircase** — the price
of five independently consumable modules. Each module's tag points at the
commit where its own go.mod/go.sum finalized; subtree content is identical
across the staircase, which is all consumers ever see.

1. **Prepare:** land all code changes; run `scripts/pre-release-check.sh`
   (workspace mode — every step runs without the sibling tags except
   `go work sync`, which defers in the pre-tag bootstrap window: before the
   staircase pushes the train tags it cannot read the sibling go.mod files
   from VCS and fails with "unknown revision", so the gate tolerates exactly
   that failure shape and MUST be re-run to full green after the staircase).
   Cut the CHANGELOG as usual (`chore(release): cut CHANGELOG vX.Y.Z`). A
   negative test that reads `HEAD^` of the repository it runs in fails on a
   CI checkout, which is one commit deep: v0.7.0's harness learned that the
   hard way, so such a test builds its own repository.
2. **Staircase, dependency-first — entitytag → server → client → metrics →
   root, one module per commit.** For each module in order, from its
   directory: move its sibling requires to the versions tagged by the steps
   below it (`GOTOOLCHAIN=auto go mod edit -require=<path>@vX.Y.Z`; entitytag,
   the first module, has none) and add the matching line to the `replace`
   block of `go.work` next to the old one, which stays while another module
   still requires it; then
   `GOTOOLCHAIN=auto go mod tidy && GOTOOLCHAIN=auto go mod verify &&
   GOWORK=off go build ./... && GOWORK=off go test -race -count=1 ./...`,
   commit (the auto-commit daemon does), wait for CI green on that commit
   (`CI_RUN_REQUIRED=1 scripts/check-ci-run.sh` fails until the newest CI run
   of HEAD succeeded), then create the ANNOTATED tag: `entitytag/vX.Y.Z`, `server/vX.Y.Z`,
   `client/vX.Y.Z`, `metrics/vX.Y.Z`, and finally the root `vX.Y.Z`. Root
   goes last — it is the "release commit" whose CHANGELOG cut the release;
   its step also drops the old `go.work` lines, which returns the sync gate
   to full green.

   **Do not bump every require in one cut commit.** The daemon gates each
   commit on a standalone root build (`GOWORK=off go build ./...` at the
   root) and holds a tree that fails it as "commit deferred, held, not
   discarded": with every require moved at once the root's go.mod names the
   new server version before any go.sum carries it, the standalone build
   fails with `missing go.sum entry`, and nothing is ever committed (v0.6.3,
   2026-12-13). One require per step keeps every intermediate commit
   building standalone and in the workspace, and each tidy finds its
   dependency's tag on the proxy. The train-sync gate is therefore red
   between the first step and the root step, by design. Run the manifest
   edit, the standalone build and tests and the commit in ONE shell command:
   the daemon commits every changed file within about three minutes and
   captured the server and client steps of v0.7.0 before the named commit
   could land (harmless, since a tag points at the commit where its
   manifests finalize, whoever authored it, but the history reads poorly).
3. **Bump the train for the next cycle:** after tagging, set the sibling
   requires in go.mod files and the replace versions in go.work to the NEXT
   dev version (or leave them at the just-released version and bump at the
   next release — either way the pre-release-check sync gate enforces they
   agree).
4. **Consumer gates per module tag:** proxy `.info` hash == the tagged commit,
   sum.golang.org entry, and a clean-room build. `scripts/consumer-smoke.sh
   <nested vX.Y.Z> <root vA.B.C>` does the clean-room build: for each of the
   five modules it fetches the version through proxy.golang.org and
   sum.golang.org into an empty module cache, builds one small program kept
   in the script, and checks the program's output. Proxy fetches of a fresh
   tag can lag a minute or two. Force the public path, or the gates prove
   nothing: the script sets `GOPROXY=https://proxy.golang.org
   GOSUMDB=sum.golang.org` with an empty `GOPRIVATE`; for the checksum
   database, download each version once more with `GOPROXY=direct`, no
   go.sum and `GONOSUMDB=` empty, so that go fetches from git and checks
   every hash against sum.golang.org. A host whose `GOPRIVATE` covers
   `github.com/larsartmann/*` skips the proxy and the checksum database
   entirely.
5. **Pre-tag bootstrap (v0.6.0 only):** the nested requires point at v0.6.0
   before any such tag exists. That is expected: workspace mode (go.work)
   keeps every gate green; ONLY the staircase's tidy/GOWORK=off steps need the
   tags to exist, in order. Do not "fix" the unresolvable requires with go.mod
   replace directives — the release gate bans replace in every go.mod, and
   proxy consumers would break.

Everything else carries over from the single-module era. The GitHub Release
page is automated since OQ3 (2026-09-23): pushing the ROOT `v*` tag triggers
`.github/workflows/release.yml`, which extracts the matching CHANGELOG section
as the notes (it fails loudly if the section was not cut) and creates the
Release as Latest, idempotently; nested tags get no Release pages. Keep the
CHANGELOG section format stable — the extractor matches the section heading by
prefix, so restructured headings break notes extraction. Validated live by
v0.7.1 (2026-11-18, run 44318110155): the root tag fired release.yml end to
end — notes extracted from the `[0.7.1]` section, Release created Latest in
19s. The v0.7.0 failure (run 41773058677, missing section) is the loud
failure path working as designed. The proposal doc
`docs/modularization/2026-09-23_modularization-proposal.html` records why
metrics got a module (tombstone purity, not composability) and why go.mod
replace directives stay banned (proxy-published repo).

- **v0.6.2 + v0.7.1 (2026-11-18) validated the divergent-train staircase:**
  the nested train tagged v0.6.2 bottom-up (entitytag `b2aaa4b` → server
  `3c6dd8e` → client `1010a00` → metrics `0a50ff0`), the root rode it one
  minor ahead at v0.7.1 (`24ae842`) — the divergence created by the anomalous
  root-only v0.7.0, persisting until v1.0.0 deletes the root. The go-work-sync
  bootstrap deferral behaved exactly as designed (deferred pre-tag, full green
  on the post-staircase re-run), all five proxy `.info` hashes matched their
  tag commits, sum.golang.org recorded all five, and the clean-room `go get`
  of the divergent pair (root@v0.7.1 + nested@v0.6.2) resolved and built.

- **v0.6.3 + v0.7.2 (2026-12-13) validated the one-require-per-step staircase
  and found the CI toolchain pin dead:** entitytag `5b7596d` → server
  `1f9da6d` → client `e1ea884` → metrics `d901569` → root `a988131`. The gate
  was fully green before the cut and again on the root step (with `go work
  sync` real), CI was green on every tagged commit, all five proxy `.info`
  hashes equalled their tag commits, every version downloaded from git and
  verified against sum.golang.org, and each clean-room program printed the
  two fixes (`true false` where v0.6.2 prints `false true`). The root tag
  fired `release.yml` again (run 49121565122): the notes equal the `[0.7.2]`
  section, the Release is Latest. Two findings changed the procedure above.
  First, the daemon's build gate forbids the all-at-once cut commit (step
  2). Second, `actions/setup-go` exports `GOTOOLCHAIN=local`, which
  overrides any job-level value (run 43686258708 of 2026-11-15 shows it in
  every job): the job-level pins in `ci.yml` had never taken effect from
  2026-09-11 to 2026-12-13, the gate that only compared them stayed green,
  and the Vulnerabilities job sat red on three stdlib advisories from
  2026-12-11 until the cut. `ci.yml` carries one workflow-level
  `GO_TOOLCHAIN` and a pin step after every `setup-go` step now, and every
  job ends by comparing the Go version that ran with the pin. Before a tag,
  `CI_RUN_REQUIRED=1 scripts/check-ci-run.sh` reads the newest CI run of the
  commit: a cut made on red CI ships the red with it.

- **v0.7.0 + v0.8.0 (2026-12-14) ran the staircase with the CI-run check in
  front of every tag:** entitytag `c989ae6` → server `3ac8aff` → client
  `628b6ef` → metrics `3b8dbec` → root `005b794`. The gate was fully green
  on the root release commit before its push (with `go work sync` real);
  each tagged commit had a green CI run (49220519970, 49221609178,
  49223214365, 49225022382, 49228520919); all five proxy `.info` hashes
  equalled their tag commits; sum.golang.org signed all five, and the local
  module hashes equal the signed records; the clean-room smoke printed
  `true false`, `true true`, `1`, `1` and `true true`; the root tag fired
  `release.yml` (run 49228520972) and the Release notes equal the `[0.8.0]`
  section word for word. pkg.go.dev shows the new fields on both pages that
  carry them (`ETagConfig.OnFlush`, `Counters.Flushed`). The release also
  paid two old debts: the v0.7.0 GitHub Release lost its pre-release flag,
  and issues #2, #5 and #6 are closed with evidence.

## v1.0.0 root-module deletion mini-staircase (seed, executed at the major)

The v1.0.0 release is itself a small staircase:

1. Delete `deprecated.go`/`doc.go`/root tests and the root MODULE (its
   go.mod/go.sum), drop the root entry from go.work's `use` + replaces, and
   remove the root pattern from every PACKAGES set (ci.yml +
   pre-release-check.sh — the agreement check now enforces they stay
   identical).
2. Re-run the bottom-up staircase for the FOUR surviving modules at `v1.0.0`
   exactly as above.
3. The v1.0.0 GitHub Release notes carry the root-consumer migration (pure
   `go get …/server` import-path swap).

Consumers importing the bare root path break loudly at `go mod tidy` — that is
the intended forcing function; audit the fleet first with
`rg -l "larsartmann/go-etag\" v" -g go.mod ~/projects` (dead requires at v0.x
can simply drop the line).
