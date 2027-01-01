#!/usr/bin/env bash
# usage: ./repro.sh <bug|control|workaround> <simulator id> [MSBuild arguments]
set -uo pipefail
cd "$(dirname "$0")" || exit
job=$1
udid=$2
shift 2
mkdir -p logs
unexpected=0
bundle_id=com.companyname.Repro

now() { python3 -I -c 'import time; print(time.time())'; }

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
	status="logs/$job-$verb-$scenario.status"
	local start
	start=$(now)
	# shellcheck disable=SC2086
	dotnet "$verb" --device "$udid" ${property[@]+"${property[@]}"} "$@" ${MSBUILD_ARGUMENTS} > "$log" 2>&1
	code=$?
	python3 -I app-ended.py "$udid" "$bundle_id" "$start" > "$status" 2>&1
	# A CI runner makes `dotnet test` color its output, even into a file.
	LC_ALL=C sed -i '' $'s/\x1b\\[[0-9;?]*[A-Za-z]//g' "$log"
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

# this_app_ended <expected line>: how the app that this run started really ended.
# Not read from the app's output: on a GitHub runner, its last lines were sometimes missing.
# Not watched from outside either: the app can be gone before a busy runner looks for its process.
this_app_ended() {
	sed 's/^/  /' "$status"
	expect "$1" grep -qxF -- "$1" "$status"
}

# started_again_it_ends <expected line>: starts the same app, still installed, with `simctl launch --console`
started_again_it_ends() {
	local start output recorded
	start=$(now)
	output=$(python3 -I app-exit-status.py "$udid" "$bundle_id")
	echo "  started again with simctl:"
	echo "$output" | sed 's/^/  /'
	expect "$1" grep -qxF -- "$1" <<< "$output"
	# Also waits for this app's record, so that the next command can't read it as its own.
	recorded=$(python3 -I app-ended.py "$udid" "$bundle_id" "$start" 2>&1)
	echo "$recorded" | sed 's/^/  /'
	expect "the simulator recorded the same: $1" grep -qxF -- "$1" <<< "$recorded"
}

MSBUILD_ARGUMENTS="$*"

case $job in
	bug)
		run test crash
		expect "dotnet test returns 0" exited_with 0
		expect "dotnet test says Passed" printed "Test run summary: Passed!"
		this_app_ended "the app ended with signal 6"
		started_again_it_ends "the app ended with signal 6"

		run test exit
		expect "dotnet test returns 0" exited_with 0
		expect "dotnet test says Passed" printed "Test run summary: Passed!"
		this_app_ended "the app ended with exit code 3"
		started_again_it_ends "the app ended with exit code 3"

		run run fail
		expect "dotnet run returns 0" exited_with 0
		this_app_ended "the app ended with exit code 2"
		started_again_it_ends "the app ended with exit code 2"

		run run crash
		expect "dotnet run returns 0" exited_with 0
		this_app_ended "the app ended with signal 6"
		;;
	control)
		run test pass
		expect "dotnet test returns 0" exited_with 0
		this_app_ended "the app ended with exit code 0"
		started_again_it_ends "the app ended with exit code 0"

		run run pass
		expect "dotnet run returns 0" exited_with 0
		this_app_ended "the app ended with exit code 0"
		if ! printed "Results: passed=1, failed=0"; then
			echo "  note: the app's last lines are missing. The output ends with:"
			tail -n 1 "$log"
		fi

		run test fail
		expect "dotnet test returns 2 while the app lives to the end" exited_with 2
		this_app_ended "the app ended with exit code 2"
		;;
	workaround)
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
