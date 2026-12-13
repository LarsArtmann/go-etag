#!/usr/bin/env bash
# check-ci-run.sh — the CI run of one commit is green, read from GitHub.
#
# The local release gate can pass on a commit whose CI is red. On 2026-12-13
# it passed on the release candidate while the four CI runs before it had
# failed; only reading the run list before the first tag caught it. This
# check reads the newest CI run of a commit and fails unless it succeeded.
#
#   scripts/check-ci-run.sh          the commit HEAD points to
#   scripts/check-ci-run.sh <ref>    any commit, branch or tag
#
# Exit 0: the newest CI run of the commit succeeded, or nothing could be read
#         (no gh on the PATH, origin not on GitHub, GitHub not answering, no
#         run for the commit yet).
# Exit 1: the newest run failed, was cancelled, or is still running; or, with
#         CI_RUN_REQUIRED=1, the commit has no CI run. Set that variable right
#         before a tag: a tag must sit on a commit CI has seen green.
#
# scripts/pre-release-check.sh calls it without CI_RUN_REQUIRED, so that a
# local gate run on an unpushed commit still passes. scripts/test-check-ci-run.sh
# proves it fails when it should. Every outcome prints one line: OK, NOTICE or
# FAIL.

set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

notice() {
	printf 'NOTICE: %s\n' "$*"
	exit 0
}

workflow=ci.yml
ref="${1:-HEAD}"

sha="$(git rev-parse --verify --quiet "${ref}^{commit}" || true)"
[ -n "$sha" ] || fail "could not resolve '${ref}' to a commit"

command -v gh >/dev/null 2>&1 ||
	notice "gh is not on the PATH, so the CI run of ${sha:0:7} was not checked"

remote="$(git remote get-url origin 2>/dev/null || true)"
repo="$(printf '%s' "$remote" | sed -nE 's#.*github\.com[:/]([^/]+/[^/]+?)(\.git)?/?$#\1#p')"
[ -n "$repo" ] ||
	notice "origin (${remote:-none}) is not on GitHub, so the CI run of ${sha:0:7} was not checked"

# The newest run of the commit decides: a re-run of the same commit is a new
# verdict on the same tree. An empty answer means GitHub did not answer.
newest="$(gh run list --repo "$repo" --workflow "$workflow" --commit "$sha" \
	--json databaseId,status,conclusion,createdAt \
	--jq 'sort_by(.createdAt) | last | if . == null then "none" else "\(.databaseId) \(.status) \(.conclusion)" end' 2>/dev/null || true)"

if [ -z "$newest" ]; then
	notice "GitHub did not answer for the CI runs of ${sha:0:7}, so they were not checked"
fi

if [ "$newest" = "none" ]; then
	if [ "${CI_RUN_REQUIRED:-0}" = "1" ]; then
		fail "no CI run for ${sha:0:7}: push it and wait for a green run before you tag it"
	fi

	notice "no CI run for ${sha:0:7} yet: push it, and tag only after its run is green"
fi

read -r run_id status conclusion <<<"$newest"

if [ "$status" != "completed" ]; then
	fail "CI run $run_id for ${sha:0:7} is $status: wait for it before you tag this commit"
fi

if [ "$conclusion" != "success" ]; then
	fail "CI run $run_id for ${sha:0:7} concluded $conclusion: fix CI before you tag this commit"
fi

printf 'OK: CI run %s for %s concluded success\n' "$run_id" "${sha:0:7}"
