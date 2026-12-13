#!/usr/bin/env bash
# check-ci-toolchain.sh — the CI toolchain pin works, not just reads well.
#
# actions/setup-go exports GOTOOLCHAIN=local, which overrides any job-level
# value, so a pin can only take effect when a step sets GOTOOLCHAIN again
# after setup-go. From 2026-09-11 to 2026-12-13 this repository's job-level
# pins therefore did nothing while the release gate, which compared strings,
# stayed green, and the Vulnerabilities job sat red on three stdlib
# advisories. For every workflow file that uses setup-go this check holds the
# six facts that make the pin real:
#
#   1. one workflow-level GO_TOOLCHAIN: goX.Y.Z,
#   2. nothing sets GOTOOLCHAIN at job or step level,
#   3. a "Use the pinned toolchain" step follows every setup-go step,
#   4. every such step writes GOTOOLCHAIN from the workflow's GO_TOOLCHAIN,
#   5. the toolchain is never below the go directive,
#   6. every job that uses setup-go ends with a step that compares the Go
#      version that ran with the pin.
#
# scripts/pre-release-check.sh calls it; scripts/test-check-ci-toolchain.sh
# plants faults and proves it fails. Exits 0 and prints one OK line per
# workflow when all six hold, 1 with the first broken one. Run it from
# anywhere: it checks the working tree of the repository it lives in.

set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

GOMODS=(go.work go.mod client/go.mod entitytag/go.mod metrics/go.mod server/go.mod)

# The highest directive across the module files: the gate checks that they are uniform.
go_directive="$(grep -hE '^go [0-9]+\.[0-9]+(\.[0-9]+)?$' "${GOMODS[@]}" | awk '{ print $2 }' | sort -V | tail -1)"
[ -n "$go_directive" ] || fail "no go directive found in ${GOMODS[*]}"

check_workflow() {
	local file="$1" toolchain setup_go_count pin_name_count pin_run_count pin_order version lowest
	toolchain="$(grep -hE '^  GO_TOOLCHAIN: go[0-9]+\.[0-9]+\.[0-9]+$' "$file" || true)"
	[ "$(printf '%s\n' "$toolchain" | grep -c . || true)" -eq 1 ] ||
		fail "$file needs exactly one workflow-level 'GO_TOOLCHAIN: goX.Y.Z' line (found: $(echo "$toolchain" | tr '\n' ' '))"
	if grep -qE '^[[:space:]]*GOTOOLCHAIN: go' "$file"; then
		fail "$file sets GOTOOLCHAIN at job or step level: actions/setup-go overrides it with 'local', so set it again in a step after setup-go"
	fi
	setup_go_count="$(grep -cE '^[[:space:]]*- uses: actions/setup-go@' "$file" || true)"
	pin_name_count="$(grep -c 'name: Use the pinned toolchain$' "$file" || true)"
	[ "$pin_name_count" -eq "$setup_go_count" ] ||
		fail "$file: every setup-go step needs a 'Use the pinned toolchain' step after it: $pin_name_count pin steps for $setup_go_count setup-go uses"
	# shellcheck disable=SC2016 # the GitHub expression is what the step must contain literally
	pin_run_count="$(grep -cF 'run: echo "GOTOOLCHAIN=${{ env.GO_TOOLCHAIN }}' "$file" || true)"
	[ "$pin_run_count" -eq "$setup_go_count" ] ||
		fail "$file: every pin step must write GOTOOLCHAIN from the workflow's GO_TOOLCHAIN: $pin_run_count such run lines for $setup_go_count setup-go uses"
	pin_order="$(awk '
		/^[[:space:]]*- uses: actions\/setup-go@/ { in_setup = 1; next }
		in_setup && /^[[:space:]]*- / {
			if ($0 !~ /name: Use the pinned toolchain$/) { print NR ": " $0 }
			in_setup = 0
		}
	' "$file")"
	[ -z "$pin_order" ] ||
		fail "$file: the pin step must directly follow every setup-go step (setup-go exports GOTOOLCHAIN=local): $pin_order"
	version="${toolchain##*GO_TOOLCHAIN: go}"
	lowest="$(printf '%s\n%s\n' "$go_directive" "$version" | sort -V | head -1)"
	[ "$lowest" = "$go_directive" ] ||
		fail "$file: CI toolchain ${version} is below the go directive ${go_directive}: a pinned toolchain older than the modules' floor"
	# Each job that uses setup-go must end with the step that compares the Go
	# version that ran with the pin: the six lines a setup-go step exports can
	# come back through any later edit.
	# shellcheck disable=SC2016 # the GitHub expression is what the step must contain literally
	assert_run_count="$(grep -cF 'run: test "$(go env GOVERSION)" = "${GO_TOOLCHAIN}"' "$file" || true)"
	[ "$assert_run_count" -eq "$setup_go_count" ] ||
		fail "$file: every job needs a 'Check the pinned toolchain ran' step that runs test \"\$(go env GOVERSION)\" = \"\${GO_TOOLCHAIN}\": $assert_run_count such run lines for $setup_go_count setup-go uses"
	job_ends="$(awk '
		/^  [A-Za-z0-9_-]+:[[:space:]]*$/ {
			flush()
			job = $0
			uses_setup = 0
			last = ""
			next
		}
		/^[[:space:]]*- uses: actions\/setup-go@/ { uses_setup = 1 }
		/^[[:space:]]*- / { last = $0 }
		function flush() {
			if (job != "" && uses_setup) print job "\t" last
		}
		END { flush() }
	' "$file")"
	bad_ends="$(printf '%s\n' "$job_ends" | awk -F '\t' '$2 !~ /name: Check the pinned toolchain ran$/ { print $1 " ends with " $2 }')"
	[ -z "$bad_ends" ] ||
		fail "$file: every job that uses setup-go must end with a 'Check the pinned toolchain ran' step: $bad_ends"
	# The pin MAY run ahead of the directive: a patch-form directive floor re-poisons consumers.
	printf 'OK: %s runs go%s in %s of %s setup-go jobs, set again after every setup-go step and checked at the end of every job (directive %s)\n' \
		"$file" "$version" "$pin_name_count" "$setup_go_count" "$go_directive"
}

shopt -s nullglob
workflows=(.github/workflows/*.yml .github/workflows/*.yaml)
checked=0
for workflow in "${workflows[@]}"; do
	grep -qE '^[[:space:]]*- uses: actions/setup-go@' "$workflow" || continue
	check_workflow "$workflow"
	checked=$((checked + 1))
done
[ "$checked" -ge 1 ] || fail "no workflow under .github/workflows uses actions/setup-go"
