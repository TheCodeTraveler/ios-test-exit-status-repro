"""Starts an installed simulator app and prints how it ended.

usage: python3 app-exit-status.py <simulator id> <bundle id>
"""
import os
import pty
import re
import select
import signal
import subprocess
import sys

NOTE_EXITSTATUS = 0x04000000  # from <sys/event.h>, not defined by the select module

udid, bundle_id = sys.argv[1], sys.argv[2]

# The app starts suspended, so that it can't end before it is watched.
# simctl holds its output back when it writes to a pipe, and the process id would never arrive.
reader, writer = pty.openpty()
simctl = subprocess.Popen(
    ["xcrun", "simctl", "launch", "--console", "--wait-for-debugger", "--terminate-running-process", udid, bundle_id],
    stdout=writer, stderr=writer)
os.close(writer)

output = b""
match = None
while match is None:
    received = os.read(reader, 4096)
    if not received:
        sys.exit("simctl didn't start the app: " + output.decode(errors="replace").strip())
    output += received
    match = re.search(re.escape(bundle_id).encode() + rb": (\d+)\s", output)

queue = select.kqueue()
watch_exit = select.kevent(int(match.group(1)), select.KQ_FILTER_PROC, select.KQ_EV_ADD,
                           select.KQ_NOTE_EXIT | NOTE_EXITSTATUS)
queue.control([watch_exit], 0)
os.kill(int(match.group(1)), signal.SIGCONT)
events = queue.control(None, 1, 300)
if not events:
    sys.exit("the app was still running after 5 minutes")
event = events[0]

try:
    while os.read(reader, 4096):
        pass
except OSError:
    pass
simctl.wait()

if os.WIFSIGNALED(event.data):
    print("the app ended with signal", os.WTERMSIG(event.data))
else:
    print("the app ended with exit code", os.WEXITSTATUS(event.data))
print("simctl launch --console ended with exit code", simctl.returncode)
