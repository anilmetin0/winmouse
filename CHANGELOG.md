# Changelog

All notable changes to WinMouse are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

New entries go under `Unreleased`. When a version is tagged, that section gets the version number
and the date, and it becomes the release notes on GitHub.

## [Unreleased]

## [1.0.0] - 2026-12-31

WinMouse is now signed and notarized by Apple, so macOS opens it like any other app. This release
also brings a welcome window, a much shorter import from Windows and wheel fixes in many apps.

**Coming from 0.3.3 or earlier?** Give WinMouse its permission once more after this update. The
wheel and side buttons wait for it. The welcome window shows the steps for your version of macOS.

### Added

- A welcome window with the permission steps, the Windows import and Start when you log in. It
  comes back if the permission is missing.
- The menu says when a new version is ready.
- A dot on the menu bar icon when the permission is missing.

### Changed

- **Import from Windows** needs only a short code, such as `WinMouse 10-1-96-3-3-1-0-42`, that you
  can type from the PC's screen. You see what will change first, and can import for a single mouse.
  Scrolling direction and smooth scrolling come along too.
- With several displays, smooth scrolling follows the refresh rate of the display you scroll on.
- WinMouse also warns when BetterMouse, SteerMouse, Scroll Reverser or UnnaturalScrollWheels is running.
- Updates are checked faster, and quitting no longer waits for Homebrew.

### Fixed

**Scrolling and zoom**

- In Chrome, Edge and other Chromium browsers, one notch moves on to the next video in feeds such as
  YouTube Shorts. It could spring back before.
- The wheel acts on the window under the pointer, even when another app is in front.
- Ctrl + wheel zooms the right way on Turkish Q, French and other keyboard layouts.
- Virtual machines and remote desktops, such as Parallels, VMware, UTM and Windows App, get the
  plain wheel, so Windows scrolls and zooms by itself.
- Some terminals and other apps that count lines no longer scroll too far with smooth scrolling on.

**Import and permission**

- Import from Windows sets the screen scale too. With one screen at 125 %, the pointer was 1.25 times
  too fast. If you imported earlier, check **Windows screen scale** in the pointer settings.
- On macOS 27.3 and later, WinMouse notices when only **Choose Apps** was allowed, which is not enough.
- Old permission entries are cleared after the update, so giving the permission again takes effect.

**Reliability**

- Settings, Check for Updates and Grant Permission open in front of the app you are using.
- Closing the update window keeps the update in the menu.
- Switching to another user hands the wheel and buttons back.
- If the app is replaced while it runs, it restarts by itself.

## [0.3.3] - 2026-12-22

### Changed

- Smaller app and updater executables for Apple silicon and Intel. WinMouse still supports
  macOS 14 and later and keeps your existing mouse settings.
- The disk image and update information now ship together so the built-in updater can
  find a release as soon as it goes live.
- Smooth scrolling does less work when you turn the wheel again mid-scroll. The distance,
  timing and response to direction changes stay the same.
- The app now includes the GPLv3 license and the WinMouse copyright and attribution terms
  in its Resources folder. WinMouse is licensed under GPL-3.0-or-later.

### Updating

Use **Check for Updates…** in WinMouse, or run `brew upgrade --cask anilmetin0/winmouse/winmouse`
for a Homebrew installation. For a manual install, open the DMG and drag WinMouse to Applications.
WinMouse is not notarized by Apple. See the [first launch instructions](https://github.com/anilmetin0/winmouse#first-launch)
if macOS blocks the app or asks for Accessibility access again.

## [0.3.2] - 2026-12-17

### Added

- Import from Windows (Settings > General) shows a PowerShell command to run on the Windows PC
  and reads what it prints: pointer speed, Enhance pointer precision, the SmoothMouse curve,
  wheel lines and characters, and the Windows display scale.
- Each mouse model can keep its own pointer settings. Others use the settings for all mice.
- Pointer speed, the display scales and the four acceleration curve points can be typed in.
- Windows system scale and screen scale settings. Windows speeds the pointer up by its display
  scale, so a PC at 125 % moves the pointer 25 % further than the same mouse at 100 %
  ([#4](https://github.com/anilmetin0/winmouse/issues/4)).

### Changed

- Settings open in tabs (General, Pointer, Wheel, Buttons) and fit on smaller screens.
- The menu shows which mice WinMouse drives and asks for the permission when it is missing.
- On macOS 27.3 and later the app names the new permission section, System & App Protection
  Override. After an update it asks for the permission again on its own.
- Turkish copy uses the Windows terms: işaretçi and düğme.
- Opening WinMouse again from Finder, Launchpad or Spotlight shows the settings, for when the
  menu bar icon is hidden behind the notch or a menu bar manager.

### Fixed

- Fast mouse movements could move the pointer less far than on Windows. macOS scales each report
  by the mouse's report rate and an acceleration multiplier; WinMouse now sets both to neutral on
  every mouse it drives and puts them back afterwards
  ([#4](https://github.com/anilmetin0/winmouse/issues/4)).
- The permission check no longer relies on a cached macOS answer, which can stay out of date
  after the permission is given or taken away. WinMouse now tests it directly.
- Wheel scrolling recovers on the next notch when the display stops sending frames.
- The steps in Import from Windows wrap instead of being cut off.
- An update check that could not reach GitHub no longer counts as the day's check. WinMouse asks
  again the next time it starts, the Mac wakes or its menu opens, instead of a day later.
- A disk image that could not be mounted or an app that could not be copied during an update no
  longer reports that the download contains the wrong WinMouse version. Each failure now has its own
  message, and a failed checksum tool reports a verification failure.

### Validation

- Self-tests cover the Windows import parser, imported curves, display scales and the curve table.
  The native scroll delivery test passes. The settings window was checked on macOS 27.3.
- Not yet checked on a physical mouse: the faster high-speed movement from #4, per-mouse
  settings with two mice, and the permission prompt after updating on macOS 27.3.

## [0.3.1] - 2026-11-09

### Fixed

- Fixed a scroll-delivery failure related to the loss of wheel scrolling reported after a Mac
  restart in [#3](https://github.com/anilmetin0/winmouse/issues/3#issuecomment-6731821037).
  Generated scroll events now pass through macOS window routing at the original notch location.
  The browser scroll grouping that fixed skipped videos is unchanged.

### Validation

- A native AppKit regression test reproduced zero scrolling through the old delivery route and
  verifies the full 100-point notch through the fixed route, including an inactive target window.
  Reference and browser phase tests pass at 60, 120 and 144 Hz. Restart acceptance with the
  reporter's TUF Gaming M3, Firefox and Sequoia 15.8.2 is still pending.

## [0.3.0] - 2026-11-08

### Added

- Automatic update checks and installation. WinMouse downloads and verifies a stable release,
  then restarts when its windows are closed and the input engine is idle. Homebrew-managed copies
  use Homebrew, preserving the cask receipt. Automatic updates can be turned off in Settings.
- Check for Updates remains in the menu and Settings. Install and Relaunch provides a manual
  fallback. Checks are event-driven and limited to once a day; no repeating timer is added.
- Native update manifests are published with every stable release.
- Update tests cover manifest validation, SHA-256, actual bundle replacement/rollback and an
  end-to-end upgrade with a separate test identity and mouse controllers that do not write HID.

### Fixed

- Removed manual Quit and reopen instructions from Homebrew updates. Homebrew manages a running
  app's lifecycle; the native updater restores mouse state before restarting itself.
- Update errors and cancellation keep the installed copy. A failed relaunch restores the previous
  bundle; if restoration itself fails, the helper keeps the backup and reports its location.
- Missing Accessibility access opens Settings after an update or relaunch.

### Changed

- Regenerated the macOS iconset from the existing WinMouse vector, with clearer 16/32-point
  variants, a template menu-bar symbol and the WinMouse icon in the update window.
- Applied the same brand assets to the README, favicons and landing pages; macOS download buttons
  now use the Apple mark.
- Updated the English and Turkish installation and update instructions.

### Validation

- The native upgrade test downloads a fixture, verifies it, calls the normal shutdown path,
  replaces the bundle, relaunches the new version and verifies its signature. It uses mock mouse
  controllers, so this is not physical-mouse acceptance.
- The Homebrew lifecycle test upgraded a running, isolated app in the project's build directory,
  called its normal shutdown path and reopened the new version. No custom executable hooks
  were added to the cask.

## [0.2.0] - 2026-11-08

### Added

- Install with Homebrew using the tap in this repository. Run `brew update` and
  `brew upgrade --cask winmouse` to update. The release workflow pins each stable release's
  cask version and SHA-256 after publishing the disk image.
- Regression checks for browser scroll phases, both scroll directions at 60/120/144 Hz,
  horizontal cancellation and the Homebrew cask updater.

### Fixed

- Smooth wheel frames in supported browsers now share one Begin/Changed/End sequence. This
  addresses the repeated video jumps reported on YouTube Shorts and Facebook Reels in
  [#3](https://github.com/anilmetin0/winmouse/issues/3). The Windows curve, distance and timing
  are unchanged; confirmation with the reporter's mouse is still needed.
- An animation keeps its original pointer location and target process when available, and
  stops on app switches, setting changes, native trackpad input and modifier gestures.
- Releasing a side button after switching apps no longer sends navigation to the new app.
- A failed HID restoration keeps the mouse's recovery backup instead of discarding it.
- Granting Accessibility is detected when returning to WinMouse or opening its menu, without
  a background permission-polling timer.

### Changed

- Updated and pinned the build and artifact actions to their current release commits.
- The English and Turkish installation instructions cover Homebrew updates and refreshing
  Accessibility access after an update.

### Validation

- Reference and event-construction tests cover the calculations and CGEvent-to-AppKit phase
  mapping. Physical mouse acceptance on Shorts/Reels, HID write failures, and mixed-refresh
  displays has not been completed. Please report the mouse model, browser and macOS version
  if video skipping continues.

## [0.1.0] - 2026-10-31

First public release.

### Added

- **Pointer.** External mice get the Windows "Enhance pointer precision" curve and the Windows
  pointer speed slider (1 to 20, default 10). WinMouse writes it as an acceleration table on each
  mouse's own HID service, keeps the mouse's previous values, and puts them back on pause, on quit,
  on a user switch and after a crash. No permission is needed for this part.
- **Wheel.** Scrolling works like Chrome and Edge on Windows: 3 lines (100 points) per notch, a
  short ease-in-out, no acceleration and no momentum. Lines per notch, characters per tilt, smooth
  scrolling and the scrolling direction are adjustable. Shift + wheel scrolls sideways.
- **Zoom.** Control + wheel zooms the way Ctrl + wheel does on Windows, one step per notch. It is
  skipped when macOS Zoom already uses Control with the wheel.
- **Side buttons.** Back and forward act when the button is released, as on Windows. Chrome, Edge,
  Firefox, VS Code and JetBrains IDEs receive the buttons directly. Finder, Safari, System
  Settings, App Store, Music, TV, Preview and Xcode receive their own Back and Forward shortcuts.
  Other apps keep the buttons unchanged.
- Trackpads, the Magic Mouse's touch scrolling and apps that declare themselves games keep their
  macOS behaviour.
- A menu bar switch to pause everything, an optional Open at login, and a settings window in
  English and Turkish.
- A universal build for Apple Silicon and Intel, distributed as a disk image with a SHA-256
  checksum.

[Unreleased]: https://github.com/anilmetin0/winmouse/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/anilmetin0/winmouse/compare/v0.3.3...v1.0.0
[0.3.3]: https://github.com/anilmetin0/winmouse/compare/v0.3.2...v0.3.3
[0.3.2]: https://github.com/anilmetin0/winmouse/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/anilmetin0/winmouse/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/anilmetin0/winmouse/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/anilmetin0/winmouse/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/anilmetin0/winmouse/releases/tag/v0.1.0
