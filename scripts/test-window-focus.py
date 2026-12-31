"""Open WinMouse's windows from its menu while Finder is in front; each must come to the front.

Takes over the pointer and the focus for about a minute, so CI runs it. Needs a terminal with
Accessibility access. Uses a copy of build/WinMouse.app with its own ID, so the installed app's settings
and permission stay as they are."""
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

# Real clicks, because macOS lets an app come to the front depending on what the user just did.
(root / "click.swift").write_text('''
import AppKit

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}
func children(_ element: AXUIElement) -> [AXUIElement] { attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
func click(_ element: AXUIElement) {
    var origin = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(attribute(element, kAXPositionAttribute) as! AXValue, .cgPoint, &origin)
    AXValueGetValue(attribute(element, kAXSizeAttribute) as! AXValue, .cgSize, &size)
    let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!.post(tap: .cghidEventTap)
        wait(0.1)
    }
}

let pid = pid_t(CommandLine.arguments[1])!, title = CommandLine.arguments[2]
NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
wait(1.5)
let before = NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing"
let application = AXUIElementCreateApplication(pid)
guard let bar = attribute(application, "AXExtrasMenuBar"), let item = children(bar as! AXUIElement).first else { fatalError("no menu bar item") }
click(item)
wait(0.6)
guard let entry = children(item).flatMap(children).first(where: { (attribute($0, kAXTitleAttribute) as? String)?.hasPrefix(title) == true })
else { fatalError("no \\(title) in the menu") }
click(entry)
wait(1.5)
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let top = windows.first { $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowOwnerPID as String] as? pid_t
let active = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
print("\\(title): \\(before) was in front; now WinMouse is active: \\(active), its window is on top: \\(top == pid)")
exit(active && top == pid ? 0 : 1)
''')
subprocess.run(["/usr/bin/swiftc", "-module-cache-path", str(repo / "build/ModuleCache"),
                str(root / "click.swift"), "-o", str(root / "click")], check=True)

# lastLaunchedVersion: without it the app would take this for an update from 0.3.3 and reset the
# installed app's permission.
arguments = [str(app / "Contents/MacOS/WinMouse"), "-AppleLanguages", "(en)", "-launchedBefore", "YES",
             "-lastLaunchedVersion", info["CFBundleShortVersionString"], "-automaticUpdates", "NO"]
subprocess.run(["/usr/bin/open", "/Applications"], check=True)
time.sleep(4)  # Finder's first window is slow
results = []
# A fresh start each time, as after logging in.
for title in ["Settings", "Check for Updates"] * 4:
    process = subprocess.Popen(arguments)
    try:
        time.sleep(2)
        results.append(subprocess.run([str(root / "click"), str(process.pid), title], timeout=30).returncode)
    finally:
        process.terminate()
        process.wait(timeout=5)
assert not any(results), f"Exit codes {results}"
print("Window focus PASS", flush=True)
