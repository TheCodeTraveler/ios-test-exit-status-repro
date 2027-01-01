"""Starts an installed simulator app and prints how it ended.

usage: python3 app-exit-status.py <simulator id> <bundle id>
"""
import os
import pty
import re
import select
import subprocess
import sys

NOTE_EXITSTATUS = 0x04000000  # from <sys/event.h>, not defined by the select module

udid, bundle_id = sys.argv[1], sys.argv[2]

# simctl holds its output back when it writes to a pipe, and the app may be gone before its process id arrives.
reader, writer = pty.openpty()
simctl = subprocess.Popen(
    ["xcrun", "simctl", "launch", "--console", "--terminate-running-process", udid, bundle_id],
    stdout=writer, stderr=writer)
os.close(writer)

output = b""
match = None
while match is None:
    output += os.read(reader, 4096)
    match = re.search(re.escape(bundle_id).encode() + rb": (\d+)", output)

queue = select.kqueue()
watch_exit = select.kevent(int(match.group(1)), select.KQ_FILTER_PROC, select.KQ_EV_ADD,
                           select.KQ_NOTE_EXIT | NOTE_EXITSTATUS)
event = queue.control([watch_exit], 1, 60)[0]
if event.flags & select.KQ_EV_ERROR:
    sys.exit("could not watch the app: " + os.strerror(event.data))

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
