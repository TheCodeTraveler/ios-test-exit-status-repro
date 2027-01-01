"""Prints how the app's process ended, as the simulator itself recorded it.

usage: python3 app-ended.py <simulator id> <bundle id> <start, in seconds since 1970>
"""
import datetime
import json
import os
import re
import subprocess
import sys
import time

udid, bundle_id, since = sys.argv[1], sys.argv[2], float(sys.argv[3])

# runningboardd logs what launchd told it about each app that ends: (reason namespace, reason code, wait status).
predicate = (f'process == "runningboardd" AND eventMessage CONTAINS "app<{bundle_id}" '
             'AND eventMessage CONTAINS "termination reported by launchd"')
record = re.compile(r":(\d+)\] termination reported by launchd \(\d+, \d+, (\d+)\)")


def find_ended_processes():
    minutes = int((time.time() - since) / 60) + 2
    log = subprocess.run(
        ["xcrun", "simctl", "spawn", udid, "log", "show", "--last", f"{minutes}m", "--style", "ndjson",
         "--predicate", predicate],
        capture_output=True, text=True)
    ended = {}
    for line in log.stdout.splitlines():
        if not line.startswith("{"):
            continue
        entry = json.loads(line)
        match = record.search(entry.get("eventMessage", ""))
        if match and datetime.datetime.strptime(entry["timestamp"], "%Y-%m-%d %H:%M:%S.%f%z").timestamp() >= since:
            ended[int(match.group(1))] = int(match.group(2))
    return ended, log


# The record can show up a little after the command that ran the app has returned.
deadline = time.monotonic() + 120
ended, log = find_ended_processes()
while not ended and time.monotonic() < deadline:
    time.sleep(2)
    ended, log = find_ended_processes()

if not ended:
    sys.exit(f"no end of the app was recorded (log show returned {log.returncode}: {log.stderr.strip()})")
if len(ended) > 1:
    sys.exit(f"more than one app process ended, as process id and wait status: {ended}")

[(process_id, status)] = ended.items()
if os.WIFSIGNALED(status):
    print("the app ended with signal", os.WTERMSIG(status))
else:
    print("the app ended with exit code", os.WEXITSTATUS(status))
print("process", process_id)
