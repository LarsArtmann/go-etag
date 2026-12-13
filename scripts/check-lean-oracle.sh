#!/usr/bin/env bash
# check-lean-oracle.sh — verify the Lean oracle of the entity-tag parser.
#
# spec/lean holds an executable RFC model of the entity-tag grammar, a
# transcription of Go's parser, and theorems about the two. None of it links
# into Go. This script is what turns it into evidence, in four steps:
#
#   1. `lake build` compiles the spec.
#   2. The axiom audit (spec/lean/Audit.lean) checks that no declaration rests
#      on `sorry` or on a hand-written axiom. `lake build` only warns about
#      a `sorry`, so the build alone proves nothing.
#   3. The conformance corpus is regenerated and must equal the committed
#      spec/lean/corpus/entitytag.tsv.
#   4. The entitytag conformance tests replay that corpus against the real Go
#      parser. Every listed test must run and pass: a skipped, renamed or
#      removed test fails this script.
#
# Needs Go and the Lean toolchain pinned in spec/lean/lean-toolchain. With no
# `lake` on PATH it provides one with `nix shell nixpkgs#lean4`.
#
# What a passing run says about Go: the real parser equals its Lean
# transcription on the corpus inputs, and the theorems hold for the
# transcription everywhere. docs/rfc7232-conformance.md has the details.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
spec="$root/spec/lean"
corpus="$spec/corpus/entitytag.tsv"
regenerate="cd spec/lean && CORPUS_OUT=corpus/entitytag.tsv lake env lean --run ETagSpec/Corpus.lean"

# Every test that replays the corpus or pins a documented deviation.
required_tests=(
	TestConformance_GoMatchesItsLeanModel
	TestConformance_ParseETagDeviatesOnlyAsDocumented
	TestConformance_ParseETagListDeviatesOnlyAsDocumented
	TestConformance_MatchesIfNoneMatchDeviatesOnlyAsDocumented
	TestConformance_MatchesIfMatchAgreesWithTheRFC
	TestConformance_DeviationProfile
	TestDeviationD2_OpaqueInteriorIsNotChecked
	TestDeviationD3_EmptyEntityTagIsRejected
	TestDeviationD4_MalformedListIsSalvaged
	TestDeviationD5_TrimsMoreThanOWS
	TestMatchesIfMatch_FailsClosedOnMalformedValue
)

fail() {
	printf 'check-lean-oracle: FAIL: %s\n' "$*" >&2
	exit 1
}

if ! command -v lake >/dev/null 2>&1; then
	command -v nix >/dev/null 2>&1 ||
		fail "no lake on PATH and no nix to provide it: install Lean (elan, or the nix package lean4) or run this on a machine that has it"
	exec nix shell nixpkgs#lean4 --command bash "$0" "$@"
fi

# Every go invocation needs the auto toolchain (AGENTS.md, Commands).
export GOTOOLCHAIN=auto

# Temporary files leave with the script, also when a step fails.
# shellcheck disable=SC2329 # invoked by the EXIT trap below
cleanup() {
	if [ "${#temp_files[@]}" -gt 0 ]; then
		rm -- "${temp_files[@]}"
	fi
}
temp_files=()
trap cleanup EXIT

# Run from spec/lean: Lake resolves the package, and an elan `lean` proxy picks
# the pinned toolchain from lean-toolchain.
cd "$spec"

pinned="$(sed -n 's#^leanprover/lean4:v##p' lean-toolchain)"
[ -n "$pinned" ] || fail "spec/lean/lean-toolchain does not pin a leanprover/lean4 version"
running="$(lean --version | sed -n 's/^Lean (version \([^,]*\),.*/\1/p')"
[ "$pinned" = "$running" ] ||
	fail "Lean $running is running, but spec/lean/lean-toolchain pins v$pinned. The proofs are checked by exactly that toolchain: provide it, or move the pin on purpose (edit the file, re-run this script, commit both once it passes)."

printf '==> lake build\n'
lake build || fail "lake build did not compile the spec"

printf '==> axiom audit\n'
lake env lean --run Audit.lean ||
	fail "a declaration of the spec rests on sorryAx or on a hand-written axiom (listed above)"

printf '==> corpus is current\n'
[ -s "$corpus" ] ||
	fail "spec/lean/corpus/entitytag.tsv is missing: create it with
  $regenerate"
regenerated="$(mktemp)"
temp_files+=("$regenerated")
CORPUS_OUT="$regenerated" lake env lean --run ETagSpec/Corpus.lean || fail "the corpus generator failed"
stale_diff="$(diff -u "$corpus" "$regenerated")" || {
	head -n 40 <<<"$stale_diff" >&2
	fail "spec/lean/corpus/entitytag.tsv is stale. Regenerate it with
  $regenerate
then update the pinned numbers in entitytag/conformance_profile_test.go (TestConformance_DeviationProfile) and docs/rfc7232-conformance.md."
}

printf '==> Go parser against the corpus\n'
cd "$root/entitytag"
test_output="$(mktemp)"
temp_files+=("$test_output")
run_pattern="^($(
	IFS='|'
	printf '%s' "${required_tests[*]}"
))$"
if ! ETAGSPEC_CORPUS="$corpus" go test . -run "$run_pattern" -count=1 -race -v >"$test_output" 2>&1; then
	cat "$test_output"
	fail "the conformance tests failed"
fi
if grep -q '^--- SKIP' "$test_output"; then
	cat "$test_output"
	fail "a conformance test skipped instead of running"
fi
for test in "${required_tests[@]}"; do
	grep -q "^--- PASS: $test " "$test_output" ||
		fail "$test did not run and pass: it was renamed or removed. Update required_tests in this script if that was intended."
done

printf 'check-lean-oracle: OK (spec built, axioms clean, corpus current, %d conformance tests pass)\n' "${#required_tests[@]}"
