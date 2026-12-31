"""Open WinMouse's windows from its menu while another app is in front; each must come to the front.

Run from a terminal with Accessibility access. Uses a copy of build/WinMouse.app with its own ID, so the
installed app's settings and permission stay as they are. It takes the focus for about 15 seconds, so CI runs it."""
from pathlib import Path
import plistlib
import subprocess
import tempfile
import time
import uuid

repo = Path(__file__).resolve().parent.parent
root = Path(tempfile.mkdtemp(prefix="winmouse-window-focus-"))
app = root / "WinMouse.app"
subprocess.run(["/usr/bin/ditto", str(repo / "build/WinMouse.app"), str(app)], check=True)
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
info["CFBundleIdentifier"] = "io.github.anilmetin0.winmouse-focus-test." + uuid.uuid4().hex
(app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(app)], check=True, capture_output=True)


def script(text):
    return subprocess.run(["/usr/bin/osascript", "-e", text], check=True, capture_output=True, text=True, timeout=20).stdout.strip()


# lastLaunchedVersion: without it the app would take this for an update from 0.3.3 and reset the
# installed app's permission.
process = subprocess.Popen([str(app / "Contents/MacOS/WinMouse"), "-launchedBefore", "YES",
                            "-lastLaunchedVersion", info["CFBundleShortVersionString"], "-automaticUpdates", "NO"])
passed = 0
runs = 6
try:
    time.sleep(2)
    for run in range(runs):
        # Below the switch, the mice and a separator: Settings… and Check for Updates…
        item = 4 if run % 2 == 0 else 5
        script('tell application "Finder" to activate')
        time.sleep(0.7)
        script(f'''tell application "System Events" to tell (first process whose unix id is {process.pid})
            ignoring application responses
                click menu bar item 1 of menu bar (count of menu bars)
            end ignoring
            delay 0.4
            click menu item {item} of menu 1 of menu bar item 1 of menu bar (count of menu bars)
        end tell''')
        time.sleep(0.8)
        front = int(script('tell application "System Events" to get unix id of first process whose frontmost is true'))
        title = script(f'tell application "System Events" to tell (first process whose unix id is {process.pid}) to get name of windows')
        print("in front" if front == process.pid else "behind", "|", title, flush=True)
        passed += front == process.pid
finally:
    process.terminate()
    process.wait(timeout=5)
assert passed == runs, f"WinMouse came to the front in {passed} of {runs} runs"
print("Window focus PASS", flush=True)
