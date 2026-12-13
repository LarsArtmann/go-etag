#!/usr/bin/env bash
# test-check-ci-run.sh — prove that check-ci-run.sh fails when it should.
#
# check-ci-run.sh reads one line from GitHub: the newest CI run of a commit.
# This script stands in for gh with planted answers and checks every verdict
# the check can give. A green run passes. A failed, cancelled or running run
# fails. The newest run decides over an older one. No run is a notice, unless
# CI_RUN_REQUIRED=1 makes it a failure. A silent GitHub is a notice, and so is
# a machine without gh. It also checks that the check asks for the commit it
# was given and for the ci.yml workflow.
#
# It needs git, jq and a clone whose origin is on GitHub (the GitHub cases are
# skipped otherwise), takes a second, writes nothing into the repository, and
# runs against the working tree, not the committed HEAD.

set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
check="$root/scripts/check-ci-run.sh"

jq_bin="$(command -v jq || true)"
if [ -z "$jq_bin" ]; then
	printf 'test-check-ci-run: FAIL: needs jq on the PATH to stand in for gh\n' >&2
	exit 1
fi

tmp=""
keep=0

keep_logs() {
	keep=1
	if [ -n "$tmp" ] && [ -d "$tmp" ]; then
		printf 'test-check-ci-run: the logs are in %s\n' "$tmp" >&2
	fi
}

fail() {
	printf 'test-check-ci-run: FAIL: %s\n' "$*" >&2
	keep_logs
	exit 1
}

# shellcheck disable=SC2329 # invoked by the EXIT trap below
cleanup() {
	if [ -n "$tmp" ] && [ -d "$tmp" ] && [ "$keep" = 0 ]; then
		if command -v trash >/dev/null 2>&1; then
			trash "$tmp"
		else
			printf 'test-check-ci-run: left %s in place (no trash on PATH)\n' "$tmp" >&2
		fi
	fi
}
trap cleanup EXIT

cache="${XDG_CACHE_HOME:-$HOME/.cache}/etag"
mkdir -p "$cache" || fail "could not create $cache"
tmp="$(mktemp -d "$cache/test-check-ci-run.XXXXXX")" || fail "mktemp failed"
mkdir "$tmp/bin" "$tmp/silent" "$tmp/nogh" || fail "could not create the stand-in directories"

for tool in bash dirname git sed; do
	ln -s "$(command -v "$tool")" "$tmp/nogh/$tool" || fail "could not link $tool"
done

# A stand-in for gh: it records its arguments, then answers the query with the
# planted JSON through the jq expression the check passed, as gh would.
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_ARGS:?}"
expr=""
while [ $# -gt 0 ]; do
	if [ "$1" = "--jq" ]; then
		expr="$2"
	fi
	shift
done
[ -n "$expr" ] || exit 2
exec "${STUB_JQ:?}" -r "$expr" "${STUB_JSON:?}"
STUB
chmod +x "$tmp/bin/gh"

# A gh that cannot reach GitHub.
printf '%s\n' '#!/usr/bin/env bash' 'exit 1' >"$tmp/silent/gh"
chmod +x "$tmp/silent/gh"

failed=0

# plant <json>: the runs GitHub will answer with.
plant() {
	printf '%s' "$1" >"$tmp/runs.json"
}

# run_case <name> <exit the check must return> <words its output must hold> [env VAR=value]
# The variables REF and EXTRA say which commit to name and which variable to set.
run_case() {
	local name="$1" want="$2" needle="$3" status
	local args=()
	[ -n "${REF:-}" ] && args=("$REF")
	: >"$tmp/args"
	# shellcheck disable=SC2086 # EXTRA holds VAR=value words to pass on
	env PATH="${CASE_PATH:-$tmp/bin:$PATH}" STUB_ARGS="$tmp/args" STUB_JQ="$jq_bin" STUB_JSON="$tmp/runs.json" ${EXTRA:-} \
		bash "$check" "${args[@]}" >"$tmp/out" 2>&1
	status=$?
	if [ "$status" = "$want" ] && grep -qF -- "$needle" "$tmp/out"; then
		printf 'PASS %-22s exit %s, output holds: %s\n' "$name" "$status" "$needle"
	else
		printf 'FAIL %-22s exit %s (want %s); the output must hold: %s\n' "$name" "$status" "$want" "$needle"
		cat "$tmp/out"
		failed=1
	fi
}

# asked_for <commit>: the check must have named this commit and the ci.yml workflow.
asked_for() {
	if grep -qF -- "--workflow ci.yml --commit $1" "$tmp/args"; then
		printf 'PASS %-22s the check named the commit %s and the ci.yml workflow\n' "asks-for-the-commit" "${1:0:7}"
	else
		printf 'FAIL %-22s gh was called with: %s\n' "asks-for-the-commit" "$(cat "$tmp/args")"
		failed=1
	fi
}

if git remote get-url origin 2>/dev/null | grep -q 'github.com'; then
	plant '[{"databaseId":11,"status":"completed","conclusion":"success","createdAt":"2026-12-13T10:00:00Z"}]'
	run_case green-run 0 'OK: CI run 11'
	asked_for "$(git rev-parse HEAD)"

	plant '[{"databaseId":12,"status":"completed","conclusion":"failure","createdAt":"2026-12-13T10:00:00Z"}]'
	run_case failed-run 1 'concluded failure'

	plant '[{"databaseId":13,"status":"completed","conclusion":"cancelled","createdAt":"2026-12-13T10:00:00Z"}]'
	run_case cancelled-run 1 'concluded cancelled'

	plant '[{"databaseId":14,"status":"in_progress","conclusion":null,"createdAt":"2026-12-13T10:00:00Z"}]'
	run_case running-run 1 'is in_progress'

	plant '[{"databaseId":15,"status":"completed","conclusion":"failure","createdAt":"2026-12-13T09:00:00Z"},
		{"databaseId":16,"status":"completed","conclusion":"success","createdAt":"2026-12-13T10:00:00Z"}]'
	run_case newest-run-decides 0 'OK: CI run 16'

	plant '[]'
	run_case no-run 0 'no CI run'
	EXTRA='CI_RUN_REQUIRED=1' run_case no-run-required 1 'no CI run'
	unset EXTRA

	plant '[{"databaseId":11,"status":"completed","conclusion":"success","createdAt":"2026-12-13T10:00:00Z"}]'
	REF=HEAD^ run_case names-the-ref 0 'OK: CI run 11'
	asked_for "$(git rev-parse HEAD^)"
	unset REF
else
	printf 'SKIP the GitHub cases: origin (%s) is not on GitHub\n' "$(git remote get-url origin 2>/dev/null || printf none)"
fi

# GitHub itself is unreachable: a notice, never a false green.
CASE_PATH="$tmp/silent:$PATH" run_case silent-github 0 'did not answer'
unset CASE_PATH

# A machine without gh cannot read the run: a notice again. PATH holds the
# stand-in directory alone, which links only what the check needs besides gh.
CASE_PATH="$tmp/nogh" run_case no-gh 0 'gh is not on the PATH'
unset CASE_PATH

REF=no-such-ref run_case unknown-ref 1 'could not resolve'
unset REF

[ "$failed" = 0 ] || fail "at least one case deviated"
printf 'test-check-ci-run: OK\n'
