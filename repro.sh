#!/usr/bin/env bash
# usage: ./repro.sh <bug|control|workaround> <simulator id> [MSBuild arguments]
set -uo pipefail
cd "$(dirname "$0")" || exit
job=$1
udid=$2
shift 2
mkdir -p logs
unexpected=0

# run <test|run> <pass|fail|crash|exit> [arguments]
run() {
	local verb=$1 scenario=$2
	shift 2
	local property=()
	case $scenario in
		fail) property=(-p:Scenario=Fail) ;;
		crash) property=(-p:Scenario=Crash) ;;
		exit) property=(-p:Scenario=Exit) ;;
	esac
	log="logs/$job-$verb-$scenario.log"
	# shellcheck disable=SC2086
	dotnet "$verb" --device "$udid" ${property[@]+"${property[@]}"} "$@" ${MSBUILD_ARGUMENTS} > "$log" 2>&1
	code=$?
	echo
	echo "dotnet $verb, $scenario scenario $* => exit code $code"
	grep -aE '(\[PASSED\]|\[FAILED\]|Results:|Test run summary|^  (total|failed|succeeded):)' "$log" | sed -E 's/^.*(\[PASSED\]|\[FAILED\]|Results:)/\1/; s/( Test run summary: [A-Za-z ]+!).*/\1/'
}

# expect <description> <command>...
expect() {
	local description=$1
	shift
	if "$@"; then
		echo "  ok: $description"
	else
		echo "  NOT AS EXPECTED: $description"
		tail -n 60 "$log"
		unexpected=1
	fi
}

exited_with() { [ "$code" -eq "$1" ]; }
printed() { grep -aqF -- "$1" "$log"; }
did_not_print() { ! printed "$1"; }
all_tests_passed() { grep -aqE 'Results: passed=[0-9]+, failed=0,' "$log"; }
some_test_failed_or_app_ended_early() { ! all_tests_passed; }

# app_status <expected line>: the app is still installed from the run above
app_status() {
	local status
	status=$(python3 -I app-exit-status.py "$udid" com.companyname.Repro)
	echo "$status" | sed 's/^/  /'
	expect "$1" grep -qF -- "$1" <<< "$status"
}

MSBUILD_ARGUMENTS="$*"

case $job in
	bug)
		run test crash
		expect "dotnet test returns 0" exited_with 0
		expect "dotnet test says Passed" printed "Test run summary: Passed!"
		app_status "the app ended with signal 6"

		run test exit
		expect "dotnet test returns 0" exited_with 0
		expect "dotnet test says Passed" printed "Test run summary: Passed!"
		app_status "the app ended with exit code 3"

		run run fail
		expect "a test failed" printed "[FAILED] Repro.Test1.C_Fails"
		expect "dotnet run returns 0" exited_with 0
		app_status "the app ended with exit code 2"

		run run crash
		expect "the app crashed" printed "The app crashes."
		expect "dotnet run returns 0" exited_with 0
		;;
	control)
		run test pass
		expect "dotnet test returns 0" exited_with 0
		app_status "the app ended with exit code 0"

		run run pass
		expect "dotnet run returns 0" exited_with 0
		expect "the test passed" all_tests_passed

		run test fail
		expect "dotnet test returns 2 while the app lives to the end" exited_with 2
		;;
	workaround)
		# For dotnet run: trust the line the app prints at the end, not the exit code.
		run run pass
		expect "accepted" all_tests_passed
		for scenario in fail crash exit; do
			run run "$scenario"
			expect "rejected" some_test_failed_or_app_ended_early
		done

		# For dotnet test: only as good as the number of tests you know you have.
		run test crash --minimum-expected-tests 2
		expect "dotnet test returns 9" exited_with 9
		;;
	*)
		echo "unknown job: $job"
		exit 64
		;;
esac

exit $unexpected
