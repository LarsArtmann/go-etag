#!/usr/bin/env bash
# test-check-lean-oracle.sh — prove that check-lean-oracle.sh fails when it
# should.
#
# A gate that cannot fail proves nothing. This script clones the committed
# HEAD of this repository into a throwaway directory and plants, one at a
# time, the faults the oracle gate exists to catch. Every case must exit 1
# with its own message, and the untouched clone must exit 0 first. It prints
# one line per case and exits 1 when any case deviates, also when a planted
# fault changed nothing: a mutation that misses would pass for the wrong
# reason. At the end the clone must equal HEAD again and the gate must have
# left no temporary file behind.
#
# It tests the COMMITTED scripts/check-lean-oracle.sh and spec/lean, not the
# working tree: commit first. It needs git, Go and the same Lean toolchain as
# check-lean-oracle.sh; with no `lake` on PATH it provides one with
# `nix shell nixpkgs#lean4`, like the script under test. It takes one to two
# minutes and writes nothing into the repository. A failed run keeps its
# directory, with one log per case, and prints the path.

set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script=scripts/check-lean-oracle.sh

tmp=""
keep=0

# keep_logs: a failed run leaves its directory, with one log per case, and says where.
keep_logs() {
	keep=1
	if [ -n "$tmp" ] && [ -d "$tmp" ]; then
		printf 'test-check-lean-oracle: the logs are in %s\n' "$tmp" >&2
	fi
}

fail() {
	printf 'test-check-lean-oracle: FAIL: %s\n' "$*" >&2
	keep_logs
	exit 1
}

if ! command -v lake >/dev/null 2>&1; then
	command -v nix >/dev/null 2>&1 ||
		fail "no lake on PATH and no nix to provide it: run this where check-lean-oracle.sh runs"
	exec nix shell nixpkgs#lean4 --command bash "$0" "$@"
fi

# Every go invocation needs the auto toolchain (AGENTS.md, Commands).
export GOTOOLCHAIN=auto

# shellcheck disable=SC2329 # invoked by the EXIT trap below
cleanup() {
	if [ -n "$tmp" ] && [ -d "$tmp" ] && [ "$keep" = 0 ]; then
		if command -v trash >/dev/null 2>&1; then
			trash "$tmp"
		else
			printf 'test-check-lean-oracle: left %s in place (no trash on PATH)\n' "$tmp" >&2
		fi
	fi
}
trap cleanup EXIT

tmp="$(mktemp -d "${TMPDIR:-/tmp}/etag-test-oracle.XXXXXX")" || fail "mktemp failed"
work="$tmp/repo"
git clone --quiet "$root" "$work" || fail "could not clone $root"
printf 'test-check-lean-oracle: cloned %s (%s)\n' "$(git -C "$work" rev-parse --short HEAD)" "$work"

# A Lean build directory in the working tree spares the first full build.
if [ -d "$root/spec/lean/.lake" ]; then
	cp -a "$root/spec/lean/.lake" "$work/spec/lean/"
fi

full="$PATH"
# The PATH minus every directory that holds a lake: for the case where nix provides one.
nolake="$(
	printf '%s\n' "$full" | tr ':' '\n' |
		while IFS= read -r dir; do [ -x "$dir/lake" ] || printf '%s\n' "$dir"; done | paste -sd: -
)"
minimal="$tmp/minimal"
mkdir "$minimal"
ln -s "$(command -v bash)" "$minimal/bash"
ln -s "$(command -v env)" "$minimal/env"

# The gate's temporary files land where this script can look for leftovers.
gate_tmp="$tmp/gate-tmp"
mkdir "$gate_tmp"
export TMPDIR="$gate_tmp"

failed=0
case=""

# changed <file>: the planted fault must have changed the file.
changed() {
	git -C "$work" diff --quiet -- "$1" &&
		fail "the fault planted for $case changed nothing in $1: update its pattern in this script"
}

# run <name> <exit status the gate must return> <words its output must hold> <PATH>
run() {
	local name="$1" want="$2" needle="$3" path="$4" status
	case="$name"
	PATH="$path" bash "$work/$script" >"$tmp/$name.log" 2>&1
	status=$?
	if [ "$status" = "$want" ] && grep -qF -- "$needle" "$tmp/$name.log"; then
		printf 'PASS %-22s exit %s, output holds: %s\n' "$name" "$status" "$needle"
	else
		printf 'FAIL %-22s exit %s (want %s); the output must hold: %s\n' "$name" "$status" "$want" "$needle"
		tail -n 15 "$tmp/$name.log" | cut -c1-200
		failed=1
	fi
}

# restore <file>: the clone goes back to HEAD before the next case.
restore() {
	git -C "$work" restore --worktree -- "$1"
}

# The untouched clone passes first. Every later result means nothing unless this does.
run clean-clone 0 'check-lean-oracle: OK' "$full"

# A sorry in the spec: lake build only warns about it, the axiom audit must fail.
case=sorry-in-spec
printf '\nnamespace ETagSpec.Negative\ntheorem unfinished : True := by\n  sorry\nend ETagSpec.Negative\n' >>"$work/spec/lean/ETagSpec/Conformance.lean"
changed spec/lean/ETagSpec/Conformance.lean
run sorry-in-spec 1 'rests on sorryAx' "$full"
restore spec/lean/ETagSpec/Conformance.lean

# One row more than the generator produces: the committed corpus is stale.
case=stale-corpus
printf 'E\t99\ta\ta\t0\t0\t0000\t0000\n' >>"$work/spec/lean/corpus/entitytag.tsv"
changed spec/lean/corpus/entitytag.tsv
run stale-corpus 1 'is stale' "$full"
restore spec/lean/corpus/entitytag.tsv

# MatchesIfMatch made lenient again: a Go change the corpus must catch.
case=lenient-matches-if-match
strict='return slices.ContainsFunc(field.tags, tag.StrongEqual)'
drift_file="$(grep -rlF --include='*.go' --exclude='*_test.go' "$strict" "$work/entitytag" | head -n 1)"
[ -n "$drift_file" ] || fail "no entitytag file holds the strict MatchesIfMatch return any more: update this case"
drift_file="${drift_file#"$work"/}"
sed -i "s/$strict/return slices.ContainsFunc(ParseETagList(headerValue), tag.WeakEqual)/" "$work/$drift_file"
changed "$drift_file"
run lenient-matches-if-match 1 'the conformance tests failed' "$full"
restore "$drift_file"

# The test that pins the deviation counts, found wherever it lives.
profile_test="$(grep -rl --include='*_test.go' '^func TestConformance_DeviationProfile(' "$work/entitytag" | head -n 1)"
[ -n "$profile_test" ] || fail "no entitytag test file declares TestConformance_DeviationProfile any more: update these cases"
profile_test="${profile_test#"$work"/}"

# A required test renamed: a skipped, renamed or removed test must fail the gate.
case=renamed-test
sed -i 's/^func TestConformance_DeviationProfile(/func TestConformance_DeviationProfileRenamed(/' "$work/$profile_test"
changed "$profile_test"
run renamed-test 1 'did not run and pass' "$full"
restore "$profile_test"

# A required test that skips instead of running.
case=skipping-test
sed -i 's/^\(func TestConformance_DeviationProfile(t \*testing.T) {\)$/\1\n\tt.Skip("planted skip")/' "$work/$profile_test"
changed "$profile_test"
run skipping-test 1 'skipped instead of running' "$full"
restore "$profile_test"

# An empty corpus file.
case=empty-corpus
: >"$work/spec/lean/corpus/entitytag.tsv"
changed spec/lean/corpus/entitytag.tsv
run empty-corpus 1 'is missing' "$full"
restore spec/lean/corpus/entitytag.tsv

# A pin that names a version nobody runs.
case=other-toolchain-pin
printf 'leanprover/lean4:v0.0.0\n' >"$work/spec/lean/lean-toolchain"
changed spec/lean/lean-toolchain
run other-toolchain-pin 1 'is running, but spec/lean/lean-toolchain pins v0.0.0' "$full"
restore spec/lean/lean-toolchain

# Neither lake nor nix on PATH.
case=no-lake-no-nix
run no-lake-no-nix 1 'no lake on PATH and no nix to provide it' "$minimal"

# No lake on PATH, nix provides one. Opt-in (TEST_NIX_PROVISION=1): it needs
# nix, and whether the provided Lean is the pinned one is a property of the
# machine's nixpkgs, not of this repository.
if [ "${TEST_NIX_PROVISION:-}" = 1 ]; then
	case=nix-provides-lake
	run nix-provides-lake 0 'check-lean-oracle: OK' "$nolake"
else
	printf 'SKIP %-22s set TEST_NIX_PROVISION=1 to run it\n' nix-provides-lake
fi

if [ -n "$(git -C "$work" status --porcelain --untracked-files=no)" ]; then
	printf 'FAIL %-22s tracked files differ from HEAD after the last case\n' restored-clone
	git -C "$work" status --short --untracked-files=no
	failed=1
else
	printf 'PASS %-22s tracked files equal HEAD after the last case\n' restored-clone
fi

# The gate must take its temporary files with it, also when it fails.
leftovers="$(ls -A "$gate_tmp")"
if [ -n "$leftovers" ]; then
	printf 'FAIL %-22s the gate left temporary files behind: %s\n' no-leftovers "$(printf '%s' "$leftovers" | tr '\n' ' ')"
	failed=1
else
	printf 'PASS %-22s the gate leaves no temporary file behind, also when it fails\n' no-leftovers
fi

if [ "$failed" = 0 ]; then
	printf 'test-check-lean-oracle: OK (%s): every planted fault fails the gate, the clean clone passes, the gate leaves nothing behind\n' "$(git -C "$work" rev-parse --short HEAD)"
else
	keep_logs
	printf 'test-check-lean-oracle: FAIL: see the lines above\n' >&2
fi
exit "$failed"
