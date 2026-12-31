# Other Mac mouse apps: what is worth adopting now

Items 1 to 6 and 13 are done, so "working tree" below means changes that are now in the source; `scroll-compatibility.md` and `windows-buttons.md` §4.1 have the results.

Research date: 2026-12-31. Follows `docs/research/existing-apps.md` (2026-09-26, last updated 2026-11-08) and leaves out what that file already covers. WinMouse source read at `8728f84` (0.3.3). Uncommitted edits appeared in the working tree during this research; I compared them with this list at the end. **They already implement items 2 and 13** and part of the permission note in §5.

Evidence labels:
- **code**: I read the source or commit myself.
- **measured**: I ran it on this Mac (macOS 27.3.1, 26C91). Nothing was posted and no mouse was attached.
- **report**: an issue or post, not reproduced by me.
- **inferred**: my conclusion from the above, not observed in WinMouse.

Commits and issue pages were read through `gh` on 2026-12-31.

## 1. Ranking

| # | Candidate | Kind | Size | Verdict |
|---|---|---|---|---|
| 1 | Ctrl + wheel zoom on non-US keyboards | bug | S-M | **adopt** |
| 2 | Leave the wheel alone in remote-desktop and VM apps | bug | S | **adopt** (in the working tree) |
| 3 | Drop the tap when the app is replaced on disk | input-freeze failsafe | S-M | **adopt** |
| 4 | Stop the tap when the user session goes to the background | reliability | S | **adopt** |
| 5 | Correct line deltas on smooth frames | compatibility | S | **adopt** |
| 6 | Find the window under the wheel (field 92 may be 0) | possible bug | S to check, M to fix | **maybe**: log first |
| 7 | "Don't change scrolling in these apps" list | feature | M | **maybe**: product decision |
| 8 | Middle-click autoscroll | feature | L | **maybe**: product decision |
| 9 | Native menus scroll one item per pixel | compatibility | M | **maybe**: reproduce first |
| 10 | Basic wheel mode without the permission | feature | M | **maybe**: needs a mouse to test |
| 11 | Fail open when macOS refuses our posted events | reliability | S-M | **maybe**: no proven detector |
| 12 | Re-apply the curve after screen saver or unlock | reliability | S | **maybe**: test first |
| 13 | Pace frames by the pointer's display | smoothness | S | done in the working tree |

S = up to about 30 lines, M = up to about 150, L = several hundred. Sizes are my estimates.

## 2. Adopt

### 1. Ctrl + wheel zoom on non-US keyboards

- **What:** WinMouse posts Command with fixed key positions, 0x18 for zoom in and 0x1B for zoom out (`Buttons.swift`, `zoom(in:)`). Those positions carry `=` and `-` only on US-like layouts.
- **Measured, on this Mac's current layout (Turkish Q PC):** a detached `NSMenu` was asked which keys it accepts.

  | Menu shortcut | Keys accepted |
  |---|---|
  | Cmd `=` | 0x2C |
  | Cmd `+` | Shift + 0x2C |
  | Cmd `-` | **0x18**, 0x4E (keypad) |
  | Cmd `[` / Cmd `]` | 0x21 / 0x1E |

  So "zoom in" posts the key that menus read as **zoom out**, and "zoom out" posts a key that none of the probed shortcuts accept. The side-button shortcuts are fine on this layout.
- **Other layouts, characters only (measured with `UCKeyTranslate`):** French also has `-` on 0x18. German has `´` and `ß`, Spanish ISO `¡` and `'`. "Turkish-QWERTY" (not PC) matches US.
- **Not observed:** the effect inside Safari or Chrome. `docs/testing.md` lists the Turkish Q check, and `windows-buttons.md` §2.3 calls it unverified.
- **Source:** [LinearMouse #861](https://github.com/linearmouse/linearmouse/issues/861) (2024-12-21; Turkish Q reported 2026-09-23), a different symptom because it sent keypad keys. Fix: commit `9a9889d`, [PR #1406](https://github.com/linearmouse/linearmouse/pull/1406), 2026-09-24 (code). It asks a detached `NSMenu` which key matches and caches the answer until the input source changes. One user says it did not fix French (2026-10-14).
- **Already in WinMouse:** no.
- **Fit:** Ctrl + wheel is a core Windows behaviour. No tap change and no idle cost: it runs once per layout change.
- **Where:** `Buttons.swift` (resolver), `MouseTap.swift` (resolve on main, hand over with `onEngine`), one self-test. About 40-60 lines.
- **Licence:** MIT, so it can be adapted with the notice. LinearMouse's version imports Carbon, which AGENTS.md does not list. The probe itself needs only AppKit, and the layout notification can be observed by name.
- **Risks:**
  - Keep Command-= wherever it resolves without Shift. LinearMouse now sends Command-Shift-= on US layouts, and Final Cut Pro runs another command for it ([#1581](https://github.com/linearmouse/linearmouse/issues/1581), 2026-12-22).
  - Create the event source once. One per resolve leaked memory ([#1505](https://github.com/linearmouse/linearmouse/pull/1505), 2026-11-11).
- **Verdict: adopt.** The menu probe shows the direction reversed on a common Turkish layout.

### 2. Leave the wheel alone in remote-desktop and VM apps

- **What:** in apps that show another computer, pass the raw notch through (direction fix only) and do not turn Ctrl + wheel into Command-=.
- **Sources (report):**
  - [Mac Mouse Fix #2108](https://github.com/noah-nuebling/mac-mouse-fix/issues/2108), 2026-10-31: in Windows App, each small smooth event becomes a full Windows wheel notch, so Ctrl + wheel jumps to the zoom limit.
  - [LinearMouse #1530](https://github.com/linearmouse/linearmouse/issues/1530), 2026-11-27: Ctrl + wheel in Windows App stopped zooming; `=` and `-` arrive instead.
- **Already in WinMouse:** not in 0.3.3, which exempts only apps that declare a games category. The working tree adds it (`showsAnotherComputer`, `FrontApp.keepsNotches`). In 0.3.3 one notch makes 12, 22 or 27 events at 60, 120 or 144 Hz (measured), and Control + wheel becomes a Mac shortcut in every app.
- **Fit:** strong. The remote Windows already applies its own lines, smoothing and zoom, and this audience is likely to use these apps.
- **Where:** `MouseTap.swift`, `WheelEvents.swift`.
- **Risk:** low. The check follows the front app, not the window under the pointer (see 6). I did not verify the bundle IDs in the working tree; `com.microsoft.rdc` matches the Windows App ID in Mos's list.
- **Verdict: adopt.** The two reports above are independent evidence for the change already in progress.

### 3. Drop the tap when the app is replaced on disk

- **What:** if the running executable is replaced, macOS can later reject everything its tap returns. The tap keeps swallowing input until the process ends.
- **Sources:**
  - [Scroll Reverser #220](https://github.com/pilotmoon/Scroll-Reverser/issues/220), 2026-11-04, macOS 27.2: keyboard and trackpad dead for about two minutes. A second user hit it after a Homebrew update, and the maintainer reproduced it.
  - Fix: commit `1ddb2f5`, beta b20648, 2026-11-04 (code). It compares the executable's inode with the one at launch, from a file event, every 5 s, on wake and before re-enabling the tap. Then it removes the tap and relaunches once the new copy validates.
- **How WinMouse is exposed (code):**
  - Its own updater quits first, and the cask has `uninstall quit:`, which Homebrew runs on upgrade. The normal paths are covered.
  - Not covered: `brew upgrade --no-quit` or `HOMEBREW_NO_UPGRADE_QUIT_CASKS` (opt-out added 2026-05-22), `brew` without a GUI login, an app that has not quit within Homebrew's 10 s, other updaters, and a local rebuild over a running copy.
- **Already in WinMouse:** partly. `checkHealth` creates a probe tap every 5 s and stops after two failures. Whether that probe fails in this state is unknown. Scroll Reverser's own check, `AXIsProcessTrusted`, kept saying yes.
- **Fit:** good. The existing 5 s health check can do one `stat`, so no new timer.
- **Where:** `MouseTap.swift` (`checkHealth` and the tap-disabled branch), `App.swift` (terminate or relaunch). About 20 lines to stop the tap, about 50 with a relaunch.
- **Risk:** low. Moving the app without replacing it must not count as replaced.
- **Licence:** Apache-2.0, compatible with GPL-3.0; keep the notice if code is adapted.
- **Verdict: adopt.** Rare, but the failure is a Mac that ignores input. The minimal version stops the tap and quits.

### 4. Stop the tap when the user session goes to the background

- **What:** with fast user switching, a tap in the background session can still act on the other user's input.
- **Sources:**
  - [UnnaturalScrollWheels #126](https://github.com/ther0n/UnnaturalScrollWheels/issues/126), 2026-12-11: the wheel direction flips after switching accounts (report).
  - Mos (`AppDelegate.swift:115-127`), LinearMouse (`AppDelegate.swift:155-176`) and Mac Mouse Fix (`HelperState.swift:50-62`) all stop on `sessionDidResignActive` (code). A Mac Mouse Fix comment also mentions earlier fast user switching problems, resolved by that notification (`MFEventTap.h:115`).
- **Already in WinMouse:** only for the pointer. `PointerController` handles both notifications; `MouseTap` handles neither.
- **Fit:** good, no idle cost.
- **Where:** `App.swift` or `MouseTap.swift`: stop on resign, `apply` on become active. About 8 lines.
- **Risk:** low. Do not show the missing-permission state while the session is in the background.
- **Verdict: adopt.** Tiny, and it matches what the pointer half already does. The effect on WinMouse is inferred.

### 5. Correct line deltas on smooth frames

- **What:** apps that read a scroll event's whole-line field see far more lines than one notch should give.
- **Measured:** macOS sets that field to at least 1 on every pixel event, even for 1 px. One default 100 pt notch adds up to:

  | Output | Frames | Lines | Points |
  |---|---|---|---|
  | 60 Hz | 12 | 12 | 100 |
  | 120 Hz | 22 | 22 | 100 |
  | 144 Hz | 27 | 27 | 100 |
  | One unsmoothed event | 1 | 10 | 100 |

- **Fix, also measured:** set the line field from a running remainder (points / 10), then rewrite the fixed-point and point fields. Pixel values and `NSEvent.scrollingDeltaY` stay the same.
- **Sources:** Mac Mouse Fix 3 already carries this remainder (baseline §2.2). Open PRs do the same: [MMF #2148](https://github.com/noah-nuebling/mac-mouse-fix/pull/2148), 2026-12-22 (terminals), and [Mos #1096](https://github.com/Caldis/Mos/pull/1096), 2026-12-12 (rewrites all three fields per frame).
- **Already in WinMouse:** no. `WheelSequence.event` leaves the field as macOS fills it.
- **Fit:** a fixed distance per notch should hold for every field.
- **Where:** `WheelEvents.swift` (`WheelSequence`), `ScrollTests.swift`. About 15 lines.
- **Risk:** low to medium. A frame can then carry 0 lines, which an app reading only that field ignores until the next whole line.
- **Limit:** controls that count events instead of lines stay wrong. Mos's maintainer gives that as the reason one notch moves over 20 entries in Office font lists ([#1085](https://github.com/Caldis/Mos/issues/1085), 2026-12-05).
- **Verdict: adopt.** Small, testable without hardware, no change where pixels are used.

## 3. Maybe

### 6. Find the window under the wheel

- **What:** `MouseTap` reads `eventTargetUnixProcessID` and `mouseEventWindowUnderMousePointer` from the wheel event. Mos's notes say that before the annotated-session stage the HID-level PID is empty and fields 91 and 92 are 0 in scroll events, "measured 2026-10-12" (`.agents/docs/scroll-adapters.md`, code). WinMouse taps at HID level.
- **If that holds here (inferred):**
  - `scrollPID` is always nil and `scrollWindow` always 0, so moving to another window during a 200 ms tail does not cancel it, and the next notch still goes to the old spot.
  - Browser phases follow the front app, not the window under the pointer. A browser scrolled in the background gets no phases, the case behind issue #3.
  - Ctrl + wheel over a background window zooms the front app.
- **Next step:** add both fields to the existing debug log line and turn a real wheel once.
- **Possible fix:** look up the window at `event.location` when a gesture starts. The cost is unmeasured; my probe saw no windows from the sandbox.
- **Verdict: maybe.** Potentially more important than several items above, but one log line should settle it first.

### 7. "Don't change scrolling in these apps" list

- **Demand:** the top theme that is not Logitech-specific in Mac Mouse Fix. Reactions on open requests: [#933](https://github.com/noah-nuebling/mac-mouse-fix/issues/933) 22, [#973](https://github.com/noah-nuebling/mac-mouse-fix/issues/973) 16, [#903](https://github.com/noah-nuebling/mac-mouse-fix/issues/903) 10. Also [Scroll Reverser #43](https://github.com/pilotmoon/Scroll-Reverser/issues/43) (6). Recent cases: Rhino ([LinearMouse #1502](https://github.com/linearmouse/linearmouse/issues/1502), 2026-11-07) and full-screen games ([#1511](https://github.com/linearmouse/linearmouse/issues/1511), 2026-11-13).
- **Already in WinMouse:** no, only the automatic games rule.
- **Fit:** mixed. Windows has no such setting, but it is an escape hatch for games without a category, CAD, Office lists and remote apps missing from item 2.
- **Where:** `Settings.swift`, `SettingsView.swift`, `MouseTap.swift`, both languages. About 80-120 lines.
- **Verdict: maybe.** Do item 2 first. If reports continue, add one plain list, not per-app profiles.

### 8. Middle-click autoscroll

- **What:** click the wheel, move the mouse, the page scrolls. On by default in Chrome and Edge on Windows (`windows-scroll.md`).
- **Demand:** named by switchers ([r/MacOS](https://www.reddit.com/r/MacOS/comments/1dnbpk8/people_coming_from_windows_to_mac_what_were_the), 2024-06-24). LinearMouse has it (four improvements in 0.13.0, 2026-11-15), BetterTouchTool extended it in December 2026, and [WinMice](https://github.com/anibalribeiro/WinMice) (created 2026-08-14, 79 stars) is built around it.
- **Already in WinMouse:** no.
- **Fit with AGENTS.md:** partly. Middle-button events are already in the tap mask, and the pointer position could be read once per frame while active. But on Windows any click ends autoscroll, and WinMouse may not see left or right clicks.
- **Size and risk:** large. LinearMouse's transformer is 945 lines, and it keeps fixing clicks on tabs, bookmarks and links ([#1498](https://github.com/linearmouse/linearmouse/pull/1498), [#1583](https://github.com/linearmouse/linearmouse/pull/1583), [#1593](https://github.com/linearmouse/linearmouse/issues/1593), 2026-11 to 2026-12).
- **Cheaper option:** a README tip. Firefox has "Use autoscrolling", Brave has a flag, and Chrome accepts `--enable-blink-features=MiddleClickAutoscroll` ([write-up](https://andreer.no/blog/autoscroll-in-chrome-on-macos), 2026-09-02).
- **Verdict: maybe.** The largest missing Windows behaviour, but it needs a user decision. If built: off by default.

### 9. Native menus scroll one item per pixel

- **What:** `NSMenu` treats pixel events without a phase as line events. In [MMF PR #2148](https://github.com/noah-nuebling/mac-mouse-fix/pull/2148) (2026-12-22), 57 px moved a pop-up list 57 items; with phases it moved about 4 (report).
- **In WinMouse (inferred):** recognized browsers get phases, so their lists should be fine. Long menus in native apps get phase-free pixels, smooth or not.
- **Fix idea:** pass the raw notch through when the pointer is over a menu window. That needs the window lookup from item 6.
- **Verdict: maybe.** Reproduce with a long menu first.

### 10. Basic wheel mode without the permission

- **What:** `macos-hid.md` already describes flattening wheel acceleration through the private HID client, with no event tap.
- **Why now:** macOS 27.3 shows an activity indicator for apps using the new permission. [LinearMouse #1562](https://github.com/linearmouse/linearmouse/issues/1562) (2026-12-15) asks to work without it and has 12 reactions in two weeks. A contributor concluded that LinearMouse cannot avoid it; the Live Activity can be turned off per app, though a menu bar icon stays.
- **Trade-off:** no smoothing, zoom, side buttons or separate wheel direction.
- **Where:** `PointerController.swift`, `Settings.swift`. About 60-100 lines.
- **Verdict: maybe.** Unusual and useful, but the research note rates it medium confidence and it needs a real mouse.

### 11. Fail open when macOS refuses our posted events

- **What:** WindowServer can start rejecting an app's posted events ("Sender is prohibited from synthesizing events") while its tap still swallows the originals.
- **Source:** [Mac Mouse Fix #2065](https://github.com/noah-nuebling/mac-mouse-fix/issues/2065), 2026-09-28, with later reports on Macs up 35 and 48 days and one tied to connecting a display (report). Restarting the helper fixed that last case.
- **In WinMouse (inferred):** the wheel and mapped side buttons would go dead. Left and right clicks are never held back.
- **Problem:** nobody has shown a reliable detector. `CGPreflightPostEventAccess()` is a candidate, untested in this state.
- **Verdict: maybe.** Item 3 covers the reproducible cause. Do not add a guard that is not known to fire.

### 12. Re-apply the curve after screen saver or unlock

- **Source:** [LinearMouse #1528](https://github.com/linearmouse/linearmouse/issues/1528), 2026-11-26: acceleration settings lost after the screen saver (report).
- **In WinMouse:** probably less exposed. It points the mouse at its own acceleration key, so writes to `HIDMouseAcceleration` should not reach it. It re-applies on wake, reconnect and session switch, not on unlock.
- **Verdict: maybe.** Check once with a mouse. If the curve is lost, one more `rescanSoon()` trigger fixes it.

### 13. Pace frames by the pointer's display

- **Source:** MMF PR #2148 fixes a wrong refresh rate with two displays. LinearMouse's open Glide PR [#1507](https://github.com/linearmouse/linearmouse/pull/1507) (2026-11-11) uses the display under the cursor.
- **In WinMouse:** 0.3.3 uses `NSScreen.main`. The working tree has one link per screen and picks it by the pointer position when a scroll starts. Nothing more to adopt.

## 4. Reject, or already covered

| Item | Source | Why |
|---|---|---|
| Wheel in the Cmd-Tab switcher | Mos `cbcecfd`, 2026-12-29 | Covered while Command is held: those notches pass through. Mos needed a 966-line monitor for the rest |
| Shift + wheel turning vertical mid-scroll; empty first frame | Mos `4c74daf`, `7d9343f`, 2026-12-28 | Covered: WinMouse builds horizontal events itself and never posts an empty opening frame |
| Synthetic marker lost on copied events | Mos `95e924b`, 2026-12-22 | Not applicable: new events, recognized by their missing sender |
| Crash in `SLEventTapEnable` on 27.3 | [MMF #2122](https://github.com/noah-nuebling/mac-mouse-fix/issues/2122), 2026-11-18; Mos `da148dc`, 2026-12-21 | Covered: WinMouse checks for a nil tap and tears it down on one thread |
| False "permission lost" from slow probes | Mos `05d3f97`, 2026-12-15 | Mostly covered: two failures 5 s apart are required |
| Pinning the acceleration algorithm | [LinearMouse #1580](https://github.com/linearmouse/linearmouse/issues/1580), 2026-12-21 | Covered: WinMouse sets the table algorithm (see §5) |
| "Glide" smooth scrolling | LinearMouse #1507, 2026-11-11 | WinMouse already scrolls this way. The request ([#1470](https://github.com/linearmouse/linearmouse/issues/1470)) supports the positioning |
| iPhone Mirroring support | Mos 4.4.0, 2026-12-02; [MMF #1015](https://github.com/noah-nuebling/mac-mouse-fix/issues/1015) | Mos uses a virtual trackpad and gesture phases, which goes against the no-trackpad approach. WinMouse's behaviour there is untested |
| Spaces and Mission Control by dragging | MMF, BetterTouchTool | Needs drag events; not a Windows behaviour |
| Logitech HID++, DPI, battery, button remapping, macros | Mos, LinearMouse, BetterMouse 1.7.9171 (2026-12-03), BetterTouchTool | Vendor protocols and general remapping, outside the product |

Closed apps, from their release notes only: SteerMouse 5.8.3 (2026-12-01) adapted its privacy settings for 27.3. BetterMouse 1.7.9010 (2026-10-03) "fixed some macOS 27-introduced issues" without detail. BetterTouchTool's December notes add a "continuous scrolling, no smoothing" option for apps such as VS Code. Nothing there beats the list above.

**Performance:** I found no technique that WinMouse lacks and clearly needs. Recent LinearMouse and Mos work cuts costs WinMouse avoids by design (pointer-motion events, permission polling).

## 5. macOS 27.x findings

- **27.3 changes the acceleration engine of some receiver mice.** LinearMouse #1580 reports that a Logi Bolt receiver mouse now uses Apple's parametric curves. I confirmed one precondition on 27.3.1: the "HID Keyboard Driver" entry in `AppleUserHIDDrivers.dext` matches usages 1/6, 1/7, 1/8 and 1/128 and carries `HIDAccelCurves`. WinMouse sets `HIDPointerAccelerationAlgorithm = 0`, which selects the table, so it should be immune. Worth one check with a Bolt mouse.
- **27.3.1, random acceleration:** [LinearMouse #1592](https://github.com/linearmouse/linearmouse/issues/1592), 2026-12-28. One user, no cause.
- **27.2.1, Bluetooth wheel dead:** [r/MacOS](https://www.reddit.com/r/MacOS/comments/1y7k615/macos_27_has_been_a_frustrating_experience_so_far), 2026-11-28. One user, no replies, no cause.
- **27.2.1, faked Mission Control shortcut ignored:** [MMF #2123](https://github.com/noah-nuebling/mac-mouse-fix/issues/2123), 2026-11-19. WinMouse posts app shortcuts only.
- **Apple's 27.3 release notes** (read 2026-12-31) list no event tap, scroll routing or display link regression. Input-related items: the permission split, and a fixed activity-indicator problem for apps that post events through CoreGraphics. My keyword search of the 27.4 notes found nothing relevant.
- **Permission, in passing:** with "Choose Apps", `AXIsProcessTrusted()` can be true while an active tap cannot be created ([MMF PR #2147](https://github.com/noah-nuebling/mac-mouse-fix/pull/2147), 2026-12-21). Sources disagree on whether the tap then fails or is created and stays silent (`docs/research/macos-permissions.md` §1). The working tree adds Apple's all-apps check, which covers both.

## 6. What switchers still miss

Reddit threads found were few and mostly recommendations, so read this as themes, not counts.

- Choppy or stepped wheel scrolling ([r/logitech](https://www.reddit.com/r/logitech/comments/1q6ng6m/dear_mx_master_users_on_mac/), 2026-01-07): covered.
- Side buttons that do not go back, no middle-click scrolling (r/MacOS, 2024-06-24): the first is covered, the second is item 8.
- Separate wheel and trackpad direction, no acceleration ([r/mac](https://www.reddit.com/r/mac/comments/1yt7rn0), undated): covered.
- Work policies that ban extra software ([r/mac](https://www.reddit.com/r/mac/comments/1yh97j3), undated): not solvable here.

New apps since the baseline: Scrollio (130 stars, based on Mos), WinMice (79), ScrollFix (12, Windows-style wheel plus autoscroll). I read only their READMEs or posts; none mentions the Windows pointer curve.

## 7. Not verified

- Nothing was tested with a physical mouse or in a running WinMouse. The working-tree changes were read, not built or run. Items 2, 4, 6, 9 and 11 are inferred from other apps' reports plus WinMouse's code.
- Item 1 was measured against AppKit menu matching, not inside Safari or Chrome.
- Item 3: whether WinMouse's probe tap already catches a replaced executable.
- Closed apps' internals, and any performance figures: I ran no benchmarks.
- Issue searches covered titles and the most relevant threads, not every comment.
