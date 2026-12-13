#!/usr/bin/env bash
# pre-release-check.sh — the one-command local release gate for go-etag.
#
# Encodes every locally checkable step of the release runbook (AGENTS.md,
# Release Conventions) so a release cannot ship with skipped steps again
# (v0.4.0 skipped `go mod verify` and the nolint audit). Run this on the
# exact commit you intend to tag; it must exit 0 before the CHANGELOG cut.
#
# Multi-module repo since the 2026-09-23 split: five modules (root tombstone,
# entitytag, server, client, metrics) joined by the committed go.work. Every
# gate loops over the module roots; the bans and parity checks cover every
# go.mod. Not covered here (stay manual): CI green on the exact commit, the
# annotated bottom-up tag staircase + push, proxy.golang.org / sum.golang.org
# verification per module tag, the clean-room `go get` per module, and the
# GitHub Release.

set -euo pipefail

# Every go / golangci-lint invocation needs the auto toolchain: local go is
# older than the go.mod directive and the persisted env pins GOTOOLCHAIN=local
# (AGENTS.md, Commands). Never change the persisted env instead.
export GOTOOLCHAIN=auto

MODULES=("." client entitytag metrics server)
PACKAGES="./... ./client/... ./entitytag/... ./metrics/... ./server/..."
GOMODS=(go.mod client/go.mod entitytag/go.mod metrics/go.mod server/go.mod)

step() { printf '\n==> %s\n' "$*"; }

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

step "build + vet + race tests (per module, workspace joined by go.work)"
for mod in "${MODULES[@]}"; do
	(
		cd "$mod"
		go build ./... || exit 1
		go vet ./... || exit 1
		go test -race -count=1 ./... || exit 1
	) || fail "build/vet/race in $mod"
done

step "lint (0 issues required, per module)"
golangci-lint run || fail "golangci-lint run (root)"
for mod in client entitytag metrics server; do
	(
		cd "$mod"
		golangci-lint run --config ../.golangci.yml
	) || fail "golangci-lint run in $mod"
done

step "format clean (per module)"
fmt_diff="$(mktemp)"
golangci-lint fmt --diff >"$fmt_diff" 2>&1 || {
	golangci-lint fmt
	fail "golangci-lint fmt rewrote files (root) - re-run the script after formatting"
}
[ -s "$fmt_diff" ] && {
	cat "$fmt_diff"
	fail "golangci-lint fmt --diff is not empty (root) - run 'golangci-lint fmt' and commit"
}
for mod in client entitytag metrics server; do
	(
		cd "$mod"
		golangci-lint fmt --diff --config ../.golangci.yml
	) >"$fmt_diff" 2>&1 || {
		(cd "$mod" && golangci-lint fmt --config ../.golangci.yml)
		fail "golangci-lint fmt rewrote files in $mod - re-run the script after formatting"
	}
	[ -s "$fmt_diff" ] && {
		cat "$fmt_diff"
		fail "golangci-lint fmt --diff is not empty in $mod - run 'golangci-lint fmt' and commit"
	}
done
rm -f "$fmt_diff"

step "error audit (type-aware, per module: erraudit is module-scoped)"
for mod in "${MODULES[@]}"; do
	erraudit_out="$(mktemp)"
	(
		cd "$mod"
		GOEXPERIMENT=jsonv2 erraudit ./... --type-aware --enforce-go-error-family \
			--enforce-samber-oops --enforce-generic-return
	) >"$erraudit_out" 2>&1 || {
		awk 'index($0, "[feature:logger]") == 0' "$erraudit_out"
		fail "erraudit in $mod"
	}
	rm -f "$erraudit_out"
done

step "nolint audit (per module, with the same strictness flags as the error audit: without them the auditor judges enforce-flag suppressions stale; the root module carries directives in scripts/doc-snippet-refs)"
for mod in "${MODULES[@]}"; do
	(
		cd "$mod"
		GOEXPERIMENT=jsonv2 erraudit nolint-audit . --type-aware --enforce-samber-oops --enforce-generic-return
	) || fail "erraudit nolint-audit in $mod"
done

step "module verification (per module)"
for mod in "${MODULES[@]}"; do
	(
		cd "$mod"
		go mod verify
	) || fail "go mod verify in $mod"
done

step "go.work tracked (the daemon's gitignore regeneration class)"
[ -n "$(git ls-files go.work)" ] ||
	fail "go.work is NOT tracked - the 2026-09-23 red-CI class: CI, lint, and fuzz resolve sibling modules through it. Check .gitignore's negation lines outside the buildflow markers."

step "no replace directives (any go.mod)"
for gomod in "${GOMODS[@]}"; do
	if grep -qE '^[[:space:]]*replace[[:space:]]' "$gomod"; then
		fail "$gomod carries a replace directive - releases must build from the module proxy (go.work carries the dev replacements instead)"
	fi
done

step "no pseudo-version requires (any go.mod)"
for gomod in "${GOMODS[@]}"; do
	if grep -qE 'v[0-9]+\.[0-9]+\.[0-9]+-[0-9]{14}-[0-9a-f]{12}' "$gomod"; then
		fail "$gomod pins a pseudo-version - require a tagged release instead"
	fi
done

step "toolchain pin parity (go directives uniform across go.mod + go.work; one CI toolchain value, set again right after every setup-go step, never below the directive)"
# The directive floor is DELIBERATELY minor-form (`go 1.27`): a patch-form
# floor re-poisons every consumer's go directive through MVS (the v0.6.1
# de-poisoning; owner directive 2026-11-18 - do NOT re-anchor to X.Y.Z).
go_directives="$(for gomod in "${GOMODS[@]}" go.work; do
	awk '$1 == "go" { print $2; exit }' "$gomod"
done | sort -u)"
[ "$(printf '%s\n' "$go_directives" | wc -l)" -eq 1 ] ||
	fail "go directives differ across go.mod/go.work files: $(echo "$go_directives" | tr '\n' ' ')"
go_directive="${go_directives//$'\n'/}"
[[ "$go_directive" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] ||
	fail "go directive ${go_directive} is not a plain version - toolchain suffixes do not belong in the go line"
# actions/setup-go exports GOTOOLCHAIN=local, which overrides any job-level
# value: the job-level GOTOOLCHAIN pins this gate used to compare never took
# effect (2026-11-14 to 2026-12-13; every job ran on whatever setup-go's
# manifest had). ci.yml carries one workflow-level GO_TOOLCHAIN and a pin step
# right after every setup-go step; this gate pins all three facts.
ci_file=.github/workflows/ci.yml
ci_toolchain="$(grep -hE '^  GO_TOOLCHAIN: go[0-9]+\.[0-9]+\.[0-9]+$' "$ci_file" || true)"
[ "$(printf '%s\n' "$ci_toolchain" | grep -c . || true)" -eq 1 ] ||
	fail "ci.yml needs exactly one workflow-level 'GO_TOOLCHAIN: goX.Y.Z' line (found: $(echo "$ci_toolchain" | tr '\n' ' '))"
if grep -qE '^[[:space:]]*GOTOOLCHAIN: go' "$ci_file"; then
	fail "ci.yml sets GOTOOLCHAIN at job or step level - actions/setup-go overrides it with 'local'; use the pin step after setup-go"
fi
setup_go_count="$(grep -cE '^[[:space:]]*- uses: actions/setup-go@' "$ci_file" || true)"
[ "$setup_go_count" -ge 1 ] || fail "ci.yml does not use actions/setup-go"
pin_name_count="$(grep -c 'name: Use the pinned toolchain$' "$ci_file" || true)"
[ "$pin_name_count" -eq "$setup_go_count" ] ||
	fail "every setup-go step needs a 'Use the pinned toolchain' step after it: $pin_name_count pin steps for $setup_go_count setup-go uses"
pin_run_count="$(grep -cF 'run: echo "GOTOOLCHAIN=${{ env.GO_TOOLCHAIN }}' "$ci_file" || true)"
[ "$pin_run_count" -eq "$setup_go_count" ] ||
	fail "every pin step must write GOTOOLCHAIN from the workflow's GO_TOOLCHAIN: $pin_run_count such run lines for $setup_go_count setup-go uses"
pin_order="$(awk '
	/^[[:space:]]*- uses: actions\/setup-go@/ { in_setup = 1; next }
	in_setup && /^[[:space:]]*- / {
		if ($0 !~ /name: Use the pinned toolchain$/) { print NR ": " $0 }
		in_setup = 0
	}
' "$ci_file")"
[ -z "$pin_order" ] ||
	fail "the pin step must directly follow every setup-go step (setup-go exports GOTOOLCHAIN=local): $pin_order"
pin_version="${ci_toolchain##*GO_TOOLCHAIN: go}"
lowest="$(printf '%s\n%s\n' "$go_directive" "$pin_version" | sort -V | head -1)"
[ "$lowest" = "$go_directive" ] ||
	fail "CI toolchain ${pin_version} is below the go directive ${go_directive} - a pinned toolchain older than the modules' floor"
# The pin MAY run ahead of the directive: stdlib-advisory closures pinned go1.27.4
# (GO-2026-6859) and go1.27.5 (GO-2026-7049/7051/7052) while the five go.mod
# floors wait on the TODO_LIST #9 fleet-coordinated bump.

step "internal version train in sync (go.mod requires == go.work replaces)"
train_versions="$(grep -hE '^[[:space:]]*github\.com/larsartmann/go-etag' "${GOMODS[@]}" |
	awk '{ print $1, $2 }' | sort -u)"
train_count="$(printf '%s\n' "$train_versions" | wc -l)"
[ "$train_count" -ge 1 ] || fail "no internal requires found"
while read -r modpath version; do
	dir="${modpath#github.com/larsartmann/go-etag}"
	dir="${dir#/}"
	[ -n "$dir" ] || dir="."
	grep -qE "^	${modpath//./\\.} ${version//./\\.} => \./${dir#./}" go.work ||
		fail "go.work replace for $modpath at $version is missing or drifted"
	grep -qE "^	\./${dir#./}$" go.work ||
		fail "go.work use entry for ./$dir is missing"
done <<<"$train_versions"
while read -r modpath version; do
	for gomod in "${GOMODS[@]}"; do
		if grep -qE "^[[:space:]]*${modpath//./\\.} v" "$gomod"; then
			grep -qE "^[[:space:]]*${modpath//./\\.} ${version//./\\.}([[:space:]]+//.*)?$" "$gomod" ||
				fail "$gomod requires $modpath at a version other than $version - the train must move together"
		fi
	done
done <<<"$train_versions"

step "go work sync idempotency (workspace manifests must already match workspace truth)"
sync_backup="$(mktemp -d)"
for f in go.work go.mod client/go.mod entitytag/go.mod metrics/go.mod server/go.mod; do
	cp "$f" "$sync_backup/$(echo "$f" | tr / _)"
done
sync_out="$(mktemp)"
sync_status=0
go work sync >"$sync_out" 2>&1 || sync_status=$?
# Pre-tag bootstrap window (release playbook step 1): before the staircase
# pushes the train tags, `go work sync` insists on reading the sibling go.mod
# files from VCS and fails with "unknown revision" for exactly the internal
# train versions - the same resolution the version-qualified go.work replaces
# already divert for builds. The train-sync step above pinned requires ==
# replaces == use, so tolerate ONLY that failure shape and demand a
# post-staircase re-run; any other sync error still fails the gate.
if [ "$sync_status" -ne 0 ]; then
	non_bootstrap="$(grep -vE '^(go: version constraints conflict:|[[:space:]]+github\.com/larsartmann/go-etag(/[a-z]+)?@v[0-9]+\.[0-9]+\.[0-9]+: reading .* at revision [a-z]+/v[0-9]+\.[0-9]+\.[0-9]+: unknown revision .*)$' "$sync_out" | grep -c . || true)"
	if [ "$non_bootstrap" -ne 0 ]; then
		cat "$sync_out"
		rm -f "$sync_out"
		fail "go work sync failed - the workspace does not resolve (and not in the pre-tag bootstrap shape)"
	fi
	printf 'NOTICE: go work sync deferred - pre-tag bootstrap window (train tags not pushed yet).\nThe staircase pushes them next; re-run this gate after the staircase completes.\n'
fi
rm -f "$sync_out"
sync_drift=""
for f in go.work go.mod client/go.mod entitytag/go.mod metrics/go.mod server/go.mod; do
	if ! diff -u "$sync_backup/$(echo "$f" | tr / _)" "$f" >"$sync_backup/diff.out"; then
		cat "$sync_backup/diff.out"
		cp "$sync_backup/$(echo "$f" | tr / _)" "$f"
		sync_drift="$sync_drift $f"
	fi
done
rm -rf "$sync_backup"
[ -z "$sync_drift" ] ||
	fail "go work sync rewrote:$sync_drift - run 'go work sync' and commit, then re-run this gate (originals restored)"

step "workflow/script pattern agreement (ci.yml PACKAGES == script PACKAGES)"
workflow_packages="$(awk '/^  PACKAGES:/ { sub(/^  PACKAGES:[[:space:]]*/, ""); print; exit }' .github/workflows/ci.yml)"
[ -n "$workflow_packages" ] || fail "ci.yml does not define a workflow-level PACKAGES env"
[ "$workflow_packages" = "$PACKAGES" ] ||
	fail "ci.yml PACKAGES ('$workflow_packages') != pre-release-check.sh PACKAGES ('$PACKAGES') - the two pattern sets must stay identical"

step "Lean oracle (spec/lean builds, rests on no sorry, corpus is current, the Go parser replays it)"
scripts/check-lean-oracle.sh || fail "scripts/check-lean-oracle.sh"

step "art-dupl baseline (OQ8: no clone beyond the accepted groups, 2 arms each, pinned by file, fail on drift)"
dupl_out="$(mktemp)"
art-dupl -t 1 --type-aware . >"$dupl_out" 2>&1 || {
	cat "$dupl_out"
	fail "art-dupl run failed"
}
locations="$(sed -n 's/^  \([^:]*\):[0-9][0-9]*-[0-9][0-9]*  *.*/\1/p' "$dupl_out" | sort | uniq -c | awk '{ print $2, $1 }')"
rm -f "$dupl_out"
# At most, not exactly: art-dupl groups clones globally, so an accepted pair can sink below
# the tool's actionability bar or resurface when unrelated code changes, and neither is drift
# (the client/header.go pair did both, 2026-11-17 and 2026-12-13). New duplication still fails:
# any arm in another file, or a third arm in an accepted one.
expected_locations="$(printf '%s\n' 'client/header.go 2' 'client/rebuild.go 2' 'client/transport.go 2' 'server/etag.go 2')"
dupl_drift="$(
	while read -r file arms; do
		if [ -z "$file" ]; then
			continue
		fi

		allowed="$(printf '%s\n' "$expected_locations" | awk -v f="$file" '$1 == f { print $2 }')"
		if [ -z "$allowed" ] || [ "$arms" -gt "$allowed" ]; then
			echo "$file $arms (accepted: ${allowed:-0})"
		fi
	done <<<"$locations"
)"
if [ -n "$dupl_drift" ]; then
	fail "art-dupl drift, arms per file beyond the accepted baseline:
$dupl_drift
All locations shown:
$locations
Baseline (4 accepted groups, 2 arms each; see reports/dupl/2026-12-13_art-dupl-baseline.txt and AGENTS.md Non-Obvious Behaviors):
$expected_locations
Either extract the new duplication or update the accepted baseline deliberately."
fi

printf '\nALL LOCAL GATES GREEN.\n'
printf 'Remaining runbook steps (manual): CI green on this exact commit, the bottom-up tag\n'
printf 'staircase (entitytag -> server -> client -> metrics -> root) + push, proxy .info hash\n'
printf '+ sum.golang.org per module tag, clean-room go get per module. The root-tag push\n'
printf 'automates the GitHub Release page (release.yml, OQ3).\n'
