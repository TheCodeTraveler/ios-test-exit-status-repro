"""Waits for an app to start on a simulator, whoever starts it, and prints how that process ended.

usage: python3 watch-app.py <simulator id> <executable name>
"""
import os
import select
import subprocess
import sys
import time

NOTE_EXITSTATUS = 0x04000000  # from <sys/event.h>, not defined by the select module

udid, executable = sys.argv[1], sys.argv[2]


def find_app_processes():
    pattern = f"/Devices/{udid}/data/Containers/Bundle/Application/[^/]+/{executable}.app/{executable}"
    found = subprocess.run(["pgrep", "-f", "^[^ ]*" + pattern], capture_output=True, text=True)
    return set(map(int, found.stdout.split()))


already_running = find_app_processes()
started = set()
while not started:
    time.sleep(0.2)
    started = find_app_processes() - already_running

queue = select.kqueue()
watch_exit = select.kevent(started.pop(), select.KQ_FILTER_PROC, select.KQ_EV_ADD,
                           select.KQ_NOTE_EXIT | NOTE_EXITSTATUS)
event = queue.control([watch_exit], 1)[0]
if event.flags & select.KQ_EV_ERROR:
    sys.exit("could not watch the app: " + os.strerror(event.data))

if os.WIFSIGNALED(event.data):
    print("the app ended with signal", os.WTERMSIG(event.data))
else:
    print("the app ended with exit code", os.WEXITSTATUS(event.data))
print("at", time.strftime("%H:%M:%S", time.gmtime()), "UTC, process", event.ident)
