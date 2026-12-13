#!/usr/bin/env bash
# test-check-ci-toolchain.sh — prove that check-ci-toolchain.sh fails when it
# should.
#
# A gate that cannot fail proves nothing: from 2026-09-11 to 2026-12-13 the
# release gate stayed green while every CI job ignored its toolchain pin. This
# script clones the committed HEAD of this repository into a throwaway
# directory and plants, one at a time, the faults check-ci-toolchain.sh exists
# to catch. Every case must exit 1 with its own message, the untouched clone
# must exit 0 first and last, and a fault that changes nothing fails the run.
# At the end the clone must equal HEAD again.
#
# It tests the COMMITTED scripts/check-ci-toolchain.sh and workflow files, not
# the working tree: commit first. It needs git, awk, sed and grep, takes a few
# seconds and writes nothing into the repository. A failed run keeps its
# directory, with one log per case, and prints the path.

set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
check=scripts/check-ci-toolchain.sh
file=.github/workflows/ci.yml

tmp=""
keep=0

# keep_logs: a failed run leaves its directory, with one log per case, and says where.
keep_logs() {
	keep=1
	if [ -n "$tmp" ] && [ -d "$tmp" ]; then
		printf 'test-check-ci-toolchain: the logs are in %s\n' "$tmp" >&2
	fi
}

fail() {
	printf 'test-check-ci-toolchain: FAIL: %s\n' "$*" >&2
	keep_logs
	exit 1
}

# shellcheck disable=SC2329 # invoked by the EXIT trap below
cleanup() {
	if [ -n "$tmp" ] && [ -d "$tmp" ] && [ "$keep" = 0 ]; then
		if command -v trash >/dev/null 2>&1; then
			trash "$tmp"
		else
			printf 'test-check-ci-toolchain: left %s in place (no trash on PATH)\n' "$tmp" >&2
		fi
	fi
}
trap cleanup EXIT

# A directory of this script's own under the cache: a temp directory that
# something cleans mid-run would fail the run for no reason.
cache="${XDG_CACHE_HOME:-$HOME/.cache}/etag"
mkdir -p "$cache" || fail "could not create $cache"
tmp="$(mktemp -d "$cache/test-check-ci-toolchain.XXXXXX")" || fail "mktemp failed"
work="$tmp/repo"
git clone --quiet "$root" "$work" || fail "could not clone $root"
printf 'test-check-ci-toolchain: cloned %s (%s)\n' "$(git -C "$work" rev-parse --short HEAD)" "$work"

failed=0
case=""

# changed: the planted fault must have changed the file.
changed() {
	git -C "$work" diff --quiet -- "$file" &&
		fail "the fault planted for $case changed nothing in $file: update its pattern in this script"
}

# run <name> <exit status the check must return> <words its output must hold>
run() {
	local name="$1" want="$2" needle="$3" status
	case="$name"
	bash "$work/$check" >"$tmp/$name.log" 2>&1
	status=$?
	if [ "$status" = "$want" ] && grep -qF -- "$needle" "$tmp/$name.log"; then
		printf 'PASS %-26s exit %s, output holds: %s\n' "$name" "$status" "$needle"
	else
		printf 'FAIL %-26s exit %s (want %s); the output must hold: %s\n' "$name" "$status" "$want" "$needle"
		tail -n 5 "$tmp/$name.log" | cut -c1-200
		failed=1
	fi
}

restore() {
	git -C "$work" restore --worktree -- "$file"
}

# The untouched clone passes first. Every later result means nothing unless this does.
run clean-clone 0 ''

# The second setup-go use (the lint job) has no pin step any more: the
# GOTOOLCHAIN=local that setup-go exports would stay.
case=pin-step-removed
awk '
	/name: Use the pinned toolchain/ {
		n++
		if (n == 2) {
			skip = 1
			next
		}
	}
	skip && index($0, "run: echo \"GOTOOLCHAIN=") {
		skip = 0
		next
	}
	{ print }
' "$work/$file" >"$tmp/mutant" && cat "$tmp/mutant" >"$work/$file"
changed
run pin-step-removed 1 "needs a 'Use the pinned toolchain' step after it"
restore

# The pin step and the setup-go step of the lint job trade places, so setup-go
# runs last and overrides the pin again. The six lines after the second
# setup-go use are: with, go-version-file, a blank line, the pin step's name,
# its run line and a blank line.
case=pin-step-before-setup-go
awk '
	/^[[:space:]]*- uses: actions\/setup-go@/ {
		if (++s == 2) {
			held = $0
			collect = 1
			next
		}
	}
	collect {
		buf = buf $0 "\n"
		if (++n == 6) {
			split(buf, L, "\n")
			print L[4]
			print L[5]
			print L[6]
			print held
			print L[1]
			print L[2]
			print L[3]
			collect = 0
		}
		next
	}
	{ print }
' "$work/$file" >"$tmp/mutant" && cat "$tmp/mutant" >"$work/$file"
changed
run pin-step-before-setup-go 1 'must directly follow every setup-go step'
restore

# A job-level pin comes back under the first job: the shape that never worked.
case=job-level-pin
awk '
	/^  test:$/ {
		print
		print "    env:"
		print "      GOTOOLCHAIN: go1.27.4"
		next
	}
	{ print }
' "$work/$file" >"$tmp/mutant" && cat "$tmp/mutant" >"$work/$file"
changed
run job-level-pin 1 'sets GOTOOLCHAIN at job or step level'
restore

# A toolchain older than the modules' floor.
case=toolchain-below-directive
sed 's/^  GO_TOOLCHAIN: go[0-9.]*$/  GO_TOOLCHAIN: go1.0.0/' "$work/$file" >"$tmp/mutant" &&
	cat "$tmp/mutant" >"$work/$file"
changed
run toolchain-below-directive 1 'is below the go directive'
restore

# Two values: which one wins is anybody's guess.
case=two-toolchain-values
sed 's/^  GO_TOOLCHAIN: go\([0-9.]*\)$/  GO_TOOLCHAIN: go\1\n  GO_TOOLCHAIN: go1.0.0/' "$work/$file" >"$tmp/mutant" &&
	cat "$tmp/mutant" >"$work/$file"
changed
run two-toolchain-values 1 "needs exactly one workflow-level 'GO_TOOLCHAIN: goX.Y.Z' line"
restore

# A pin step that writes its own value instead of the workflow's.
case=pin-step-writes-literal
awk '
	index($0, "run: echo \"GOTOOLCHAIN=${{ env.GO_TOOLCHAIN }}") {
		if (++r == 3) {
			print "        run: echo \"GOTOOLCHAIN=go1.27.4\" >> \"$GITHUB_ENV\""
			next
		}
	}
	{ print }
' "$work/$file" >"$tmp/mutant" && cat "$tmp/mutant" >"$work/$file"
changed
run pin-step-writes-literal 1 "must write GOTOOLCHAIN from the workflow's GO_TOOLCHAIN"
restore

# A second workflow uses setup-go and was never told about the pin. The file is
# new, so restoring the tracked file does not remove it.
case=workflow-without-pin
other=.github/workflows/unpinned.yml
printf '%s\n' 'name: unpinned' 'on: push' 'jobs:' '  build:' '    runs-on: ubuntu-latest' '    steps:' \
	'      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1' \
	'      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5' \
	'        with:' '          go-version-file: go.mod' >"$work/$other"
run workflow-without-pin 1 "$other needs exactly one workflow-level 'GO_TOOLCHAIN: goX.Y.Z' line"
trash "$work/$other"

# The untouched clone passes again: every case restored what it changed.
run restored-clone 0 ''
if [ -n "$(git -C "$work" status --porcelain)" ]; then
	printf 'FAIL %-26s the clone differs from HEAD after the last case\n' clone-equals-HEAD
	git -C "$work" status --short
	failed=1
else
	printf 'PASS %-26s the clone equals HEAD after the last case\n' clone-equals-HEAD
fi

[ "$failed" = 0 ] || fail "at least one case deviated"
printf 'test-check-ci-toolchain: OK\n'
