# Browser scroll sequences

2026-11-08, follow-up to [issue #3](https://github.com/anilmetin0/winmouse/issues/3).

The report describes skipping roughly ten YouTube Shorts or Facebook Reels when scrolling.
It does not identify the mouse, browser, display refresh rate or macOS version. The reporter's
hardware behavior remains unverified.

## Evidence

Running the real `WheelAxis` at the default three lines per notch produces 12 nonzero pixel
events at 60 Hz, 22 at 120 Hz and 27 at 144 Hz, over the same 200 ms / 100 pt trajectory.
The old event construction gave every frame a zero scroll phase. The distance was correct;
the independent-frame representation is the compatibility problem being addressed.

The live YouTube Shorts page inspected on 2026-11-08 used `scroll-snap-type: y mandatory` on
`#shorts-container`. This establishes the use of snapping, not an end-to-end reproduction of
the report. Reels was not inspected behind an authenticated account.

Chromium's `MouseWheelPhaseHandler::AddPhaseIfNeededAndScheduleEndEvent` distinguishes explicit
scroll phases from its synthesized, timer-based wheel sequences. Without phases it may break
latching when the position, modifiers or direction change. Explicit Begin/Changed/End is the
browser's scroll-sequence contract:

- [Chromium source at 8f8a5de4](https://github.com/chromium/chromium/blob/8f8a5de4fa8280aa457ccebd06c99ba9c2d8ff5e/content/browser/renderer_host/input/mouse_wheel_phase_handler.cc)
- [Apple NSEvent.phase](https://developer.apple.com/documentation/appkit/nsevent/phase)
- Local CG-to-AppKit phase mapping and SDK values: [macos-hid.md §5.2](macos-hid.md)

## Delivery contract

Smooth output to Safari and Firefox uses
one Begin, zero or more Changed events, and one zero-delta End per animation. The bundle-ID
allowlist is the browsers' standard macOS application identifiers, including the development
variants listed by `groupsWheelFrames`. Native apps retain phase-free output to avoid turning
on their trackpad elasticity. Unsmoothed output remains one phase-free event per notch.

CG phase values are Begin = 1, Changed = 2, End = 4, Cancelled = 8; these are **not** the
NSEventPhase bit values. The mapping is checked against real NSEvents in the self-test.
No momentum phases, type-29 gesture events, acceleration or extra distance are added.

The first notch's location and receiving process stay fixed through an animation. Settings
changes, app activation, tap interruption, modifier gestures and native continuous input cancel
the old sequence and discard its remaining distance. This prevents wheel tails reaching another
app or mixing with a trackpad. Synthetic output has no HID sender and is never transformed again.

## Verification boundary

`Sources/SelfTest/ScrollTests.swift` checks the actual event builder, AppKit's phase decoding,
100 pt totals in both directions at 60/120/144 Hz, horizontal cancellation, a fresh gesture after
cancellation, phase-free native output and duplicate-End suppression. The reference curve and
its constants are unchanged. Physical mouse acceptance on Shorts/Reels, Safari boundary behavior
and mixed-refresh displays remain release follow-up checks; do not claim those passed.

## Chromium animates by itself

2026-12-31, Chrome 159 on macOS 27.3.1, a page with full-height `scroll-snap-type: y mandatory`
sections like YouTube Shorts. Events were built by `WheelEvents.swift` and posted over the page:

| Output per notch | 1 notch | 1 notch up | Five notches in 120 ms |
| --- | --- | --- | --- |
| Smoothed pixels, with or without phases | springs back | springs back | next section |
| Line event (`chromiumNotch`) | next section | previous section | next section |

Chromium snaps an imprecise wheel in its direction, but a precise pixel scroll to the nearest
section (`InputHandler::CreateSnapStrategy`, `cc/input/input_handler.cc`). On Windows every notch
is imprecise, so one notch always moves on. On macOS a line event is imprecise too: Chromium
scrolls `deltaY × 40` and takes the notch count from the whole lines
(`components/input/web_input_event_builders_mac.mm`), then animates it with the curve that
`ScrollAnimation.swift` ports. 2.5 lines are therefore 100 px. Measured: 100, 500 and 1000 px for
1, 5 and 10 notches, about 170 ms for one, and pages see `deltaY` 100 and `wheelDeltaY` -120 per
notch, the values Windows gives. With smooth scrolling off, Chromium still gets one pixel event,
because it would animate a notch; a single notch then springs back in such a feed.

Safari keeps the smoothed pixels. In a `WKWebView` on the same macOS both routes scroll 100 and
1000 px for 1 and 10 notches, and a line event also moves a snapping feed on, but WebKit does not
animate it: the page jumps 100 px at once. So a single notch still springs back in a full-height
feed in Safari, and a quick turn moves one section.

## Lost scrolling after restart

2026-11-09: the reporter confirmed the feed-skipping change works with a TUF Gaming M3 connected
through a hub, Firefox, a 120 Hz display and macOS Sequoia 15.8.2. They then reported no wheel
scrolling after restarting their Mac, with pointer movement and the middle button still working
([follow-up](https://github.com/anilmetin0/winmouse/issues/3#issuecomment-6731821037)).

`python3 scripts/test-scroll-routing.py` reproduces a delivery failure with the production
`MouseTap.wheel` → `post` → `deliver` path on macOS 27.2 (26B123). The fixture creates a fresh
AppKit scroll view, supplies a discrete notch and a valid target PID, and measures the view's
actual scroll offset. It creates no HID tap and writes no device properties. Smooth scrolling
is off to isolate event delivery from display callbacks.

| Delivery | View displacement for one downward notch |
| --- | --- |
| 0.3.0, new pixel event sent with `postToPid` | 0 pt |
| Control, same pixel distance sent at `cgSessionEventTap` | 100 pt |
| Fixed `MouseTap`, sent at `cgSessionEventTap` | 100 pt |
| Fixed `MouseTap`, original target window is no longer key | 100 pt |

The pre-fix failure repeated in two fresh launches with `CGPreflightPostEventAccess() == true`.
The control rules out a missing posting permission; disabling smoothing rules out the frame clock
for this reproduction. This establishes a real lost-scroll path, without establishing that a
reboot itself causes it or that this is the only failure on the reporter's Sequoia installation.

Apple's SDK `CGEvent.h` documents that `CGEventPostToPid` inserts events immediately before the
target process's taps; session posting enters the normal session event stream. The generated
pixel event has not been annotated with a receiving window. Passing it through the session lets
WindowServer route it before AppKit delivery. See also
[CGEventTapLocation](https://developer.apple.com/documentation/coregraphics/cgeventtaplocation),
which distinguishes the session and annotated-session stages.

All output, including End/Cancelled, now uses session posting at the first notch's saved location.
The saved PID still identifies the browser and detects target changes; it is not a posting route.
Browser phases, distance, timing, cancellation and the event-tap mask are unchanged. This adds no
timer or polling. Hardware restart acceptance on Sequoia 15.8.2 remains pending.

## Virtual machines and remote desktops

2026-12-31. These apps forward the wheel to another computer, which turns notches into lines and
Control + wheel into zoom by itself. WinMouse therefore treats them like games: the notch passes
through, apart from the direction setting.

Until 0.3.3, Control + wheel over a Windows window sent Command-=. Parallels Desktop
[passes Command on as the Windows key by default](https://forum.parallels.com/threads/disable-mapping-cmd-key-to-win-key.343802/),
and Windows-Plus [opens Magnifier](https://support.microsoft.com/en-us/accessibility/windows/magnifier/magnifier-keyboard-shortcuts-and-touch-gestures).

The bundle IDs in `showsAnotherComputer` come from Karabiner's shared application lists
([`karabiner.js` at 47d919d](https://github.com/pqrs-org/KE-complex_modifications/blob/47d919d34130d84345af9efc3f9b05248b220eba/src/lib/karabiner.js),
`remoteDesktop`, `virtualMachine` and `vnc`) and, for Omnissa Horizon, AnyDesk and RustDesk, from
their Homebrew casks. Apple's Screen Sharing is left out: it shows a Mac, where the smoothed
output is right. None of these apps has been tested with a physical wheel yet.

## Window under the wheel

2026-12-31, macOS 27.3.1. A line event posted at the HID tap location over a test window, seen by
listen-only taps: at the HID and session locations fields 91 and 92 (window under the pointer) are
0 and the target PID is the frontmost app. Only the annotated session location has the receiving
app. Mos's notes from 2026-10-12 say the same for wheel events, with an empty PID at the HID level.

WinMouse taps at the HID location, so up to 0.3.3 it never knew the window: browser phases followed
the frontmost app, Control + wheel over another app's window zoomed the frontmost one, side
buttons did the same, and moving to another window did not stop an animation. It now asks
WindowServer with `SLSFindWindowAndOwner`, a private function that LinearMouse and yabai use from
other threads as well. At 256 screen points it named the same window as
`NSWindow.windowNumber(at:belowWindowWithWindowNumber:)`, which is for the main thread only.
Cost over 2,000 calls: median 15 µs, 99th percentile 40 µs, once per notch. If the function is
missing, WinMouse behaves as before.

## Whole lines

2026-12-31, macOS 27.3.1. macOS writes at least 1 into `scrollWheelEventDeltaAxis1` of every pixel
event. A smooth 100 pt notch therefore added up to 12, 22 or 27 lines at 60, 120 and 144 Hz,
against 10 for the same distance in one event. `WheelSequence` now counts whole lines over the
animation at 10 points per line and restores the fixed-point and point fields afterwards. The
self-test checks 10 lines and 100 points per notch. Apps that count events rather than lines are
not helped by this (Mos #1085, Office font lists).

## Frame pacing

2026-12-31. Each screen has its own display link and an animation runs on the link of the screen it
started on. Before, the screen with the key window paced every animation, so a 120 Hz monitor
could get 60 Hz frames. `scripts/test-scroll-routing.py` checks that two merged notches arrive in
full through a real display link. Two screens with different refresh rates have not been tested.
