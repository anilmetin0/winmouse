# Import from Windows: getting the settings across

Research note, 2026-12-31. Scope: how the settings travel from a Windows PC to the Mac, which ones
are read, and why the command and the code look the way they do. Dates are the sources' own; "n.d."
means the page shows none. **Nothing here was run on Windows:** no PC, `pwsh` or container with
PowerShell was available. §5 lists what to run.

## 1. How to carry the settings

| Option | Verdict | Why |
|---|---|---|
| Command on the PC, short code back | **Used** | Nothing has to travel back: the code is typed from the PC's screen. Works offline, on Windows 10 and 11, without a file |
| Command on the PC, full text back (0.3.2) | Replaced | The text is 368 characters, too long to type, so it needs mail, chat or a USB stick both ways |
| Read the values off Windows' Settings screens | Fallback, no code needed | WinMouse's own Pointer and Wheel tabs use the same names. The speed slider may not show its number [sekin, 2026-08-10], and the sign-in scale and a changed curve are not on any screen |
| QR code on the PC, camera on the Mac | Rejected | Needs the camera permission and AVFoundation or Vision, which AGENTS.md rules out, and a QR encoder inside the command. A usual code is 19 characters |
| QR code on the Mac | Rejected | A PC has no simple way to turn it into text in PowerShell |
| `.ps1` download | Rejected | Windows clients default to the `Restricted` policy, which runs no scripts [PS101, n.d.]; `RemoteSigned` refuses an unsigned download [Policies, 2026-08-31] |
| `.cmd` download | Rejected | SmartScreen cautions about dangerous file types that are not well known [SmartScreen, n.d.]; Smart App Control blocks unknown scripts from the web [SAC, 2026-11-17] |
| `irm … \| iex` | Rejected | It is what most ClickFix lures paste [Offensys, 2026-11-13]. Runs whatever the server sends that day, and needs a network |
| Universal Clipboard | Not possible | Apple devices only [Apple 102430, 2026-02-18] |
| Reading the Mac's clipboard when the sheet opens | Rejected | macOS alerts on a read the user did not start; ⌘V in a field is always allowed [NSPasteboard, n.d.] |
| File or drag and drop | Left out | The code made it unnecessary |

**Pasting commands is now an attack pattern.** Microsoft described TerminalFix (2026-08-28) and more
ClickFix campaigns (2026-12-08): a web page tells people to paste PowerShell into a terminal, and
the advice to administrators is to restrict PowerShell. So the command must be one people can check:
no download, no encoded text, no Win32 calls, and the sheet says what it does. It should never be
offered for the Run dialog (Win + R).

If PowerShell is blocked, `reg query "HKCU\Control Panel\Mouse"` in Command Prompt prints most of the
pointer settings, and the import reads that output too.

## 2. What is read

| Windows setting | Source | WinMouse setting |
|---|---|---|
| Mouse pointer speed | `Control Panel\Mouse\MouseSensitivity` | Pointer speed |
| Enhance pointer precision | `Mouse\MouseSpeed` ≥ 1 (windows-pointer.md §2) | Enhance pointer precision |
| Curve | `Mouse\SmoothMouseXCurve`, `SmoothMouseYCurve` | Acceleration curve |
| Scale at sign-in | `Desktop\WindowMetrics\AppliedDPI` | Windows system scale |
| Scale of the screen in use | asked on the Mac | Windows screen scale |
| Lines, characters per notch | `Desktop\WheelScrollLines`, `WheelScrollChars` | the same two |
| Animation effects | `Desktop\UserPreferencesMask`, byte 4, bit `0x02` | Smooth scrolling |
| Scrolling direction | `Mouse\ReverseMouseWheelDirection` | Scrolling direction |

- **Animation effects:** bit 33 of the mask is `SPI_GETCLIENTAREAANIMATION`: [Noverse, n.d.] from
  win32k pseudocode, [regkit, n.d.] and a measurement in [muse4ai, n.d.]. Microsoft documents the SPI
  value, not the bit. Chrome's smooth scrolling follows it (windows-scroll.md §2.4).
- **Scrolling direction:** a per-user setting since Windows 11 24H2 [Insider 26120.1340, 2024-08-05].
  `0` is "Down motion scrolls down", `1` is "Down motion scrolls up"; the value is absent on older
  builds [OpenLogi source, n.d.; Super User 310681]. Microsoft documents no API or value for it.
  WinMouse's "Same as trackpad" follows macOS Natural scrolling, so `1` is imported only while
  Natural scrolling is on.
- **Screen scale:** the 0.3.2 import set the system scale and left the screen scale at 100 %. On a PC
  with one screen at 125 % the pointer then ran 1.25 times too fast (§1.9 of windows-pointer.md:
  system ÷ screen). A registry read cannot fix it: `PerMonitorSettings\*\DpiValue` counts steps from a
  recommended scale it does not name, and may be missing [Super User 1836594, 2024-03-26].
  `GetDpiForMonitor` answers 96 to a process that is not DPI aware [GetDpiForMonitor, n.d.], and calling
  it needs `Add-Type`. No program can know which of two screens the user means. The sheet asks, and
  starts from the system scale, or from the user's own value when the system scale has not changed.

Not imported, because WinMouse has nothing to set:

- **One screen at a time** (`WheelScrollLines` = -1) and 0 lines. The lines stay as they are.
- **`SwapMouseButtons`:** macOS has its own primary button setting, and WinMouse writes no system settings.
- **`FlipFlopWheel`:** per device, under `HKLM\SYSTEM\CurrentControlSet\Enum\HID`, with one key per device; the per-user setting above replaces it on 24H2 and later.
- **Scroll inactive windows, double-click speed, Snap To, ClickLock, trails, pointer size.**
- **New in 2026:** scroll speed and accelerated scrolling are for touchpads (KB5101684, July 2026).
  Haptic signals (build 28000.2176, 2026-05-14) and the pointer indicator (build 26200.10066,
  2026-11-13) do not change movement. No new setting for mouse movement or wheel distance was found.

## 3. The command and the code

`WinMouse 10-1-120-3-3-1-0-17` is speed, precision, AppliedDPI, lines, characters, animation, reversed
direction, check number. A curve other than the Windows 8 to 11 default adds its eight 16.16 numbers
before the check number; those codes are meant for pasting. A missing or negative value becomes 0,
which the import leaves out where 0 is not a valid value.

- **Check number:** Σ position × number, modulo 97. 97 is prime, so one wrong digit always shows, and
  so do two neighbouring numbers in the wrong order unless they differ by a multiple of 97.
- **Registry, not live values.** `SystemParametersInfo` writes to the user profile when it gets
  `SPIF_UPDATEINIFILE` [SPI, n.d.]; that the settings screens pass it is inferred from their changes surviving a sign-in. A program that sets the speed without that
  flag, until the next sign-in, is missed. The live value needs `Add-Type`, which Constrained Language Mode refuses
  [Language modes, n.d.] and which makes the command look like malware.
- **Constrained Language Mode:** only cmdlets, operators and `[long]`, which is on the allowed list.
- **Which user:** `HKCU` belongs to the account that runs PowerShell. "Run as administrator" with another
  account's password reads that account [UAC, 2018-05-31], so the sheet says to open it from Start.
- **AppliedDPI** changes at sign-in, not when the scale is changed [SetDPI #13, 2023-02-17], which is the
  value the curve uses (windows-pointer.md §1.9).
- **Language:** casts and string expansion use the invariant culture [Type conversion, 2024-12-16], and the
  output has only digits and dashes.
- **Damage to the command:** PowerShell reads curly quotes, en and em dashes and no-break spaces as the
  plain ones [Lexical structure, 2021-05-19; CharTraits.cs]. Windows Terminal warns about a paste with
  several lines or over 5 KiB [Terminal, n.d.], so the command is one line.
- **Set-Clipboard** is in Windows PowerShell 5.1 and PowerShell 7 [Set-Clipboard, n.d.]. The code is
  shown first, so a clipboard that fails costs nothing.
- **Damage to the code:** any one to five characters other than letters and digits may separate the
  numbers; NULs from UTF-16 and invisible marks are dropped. The count, the check number and each range
  must fit, or nothing is imported.

The import still reads the 0.3.2 command's output.

## 4. Several mice

Windows has one set of pointer settings, WinMouse can have one per mouse model. The import goes to the
shared settings, and mice with their own keep them. When there are such mice, the sheet shows a menu to pick
one instead. The wheel settings are shared by all mice.

## 5. To check on Windows

The `windows-import` job in `release.yml` runs the command in both PowerShell versions on Windows
Server, with constrained language. By hand, paste the command from the sheet into Windows PowerShell 5.1 and PowerShell 7, on Windows 10 and 11:

1. A PC with default settings shows `WinMouse 10-1-96-3-3-1-0-42` (at 100 %), in one line and without red text.
2. Set the speed to 14, precision off, one screen at a time, Down motion scrolls up, animation effects
   off: the code starts with `14-0-`, has 0 for the lines and the animation, and 1 for the direction.
3. `$ExecutionContext.SessionState.LanguageMode = 'ConstrainedLanguage'` first, then the command.

## Sources

- Policies: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies?view=powershell-7.6
- PS101: https://learn.microsoft.com/en-us/powershell/scripting/learn/ps101/01-getting-started?view=powershell-7.6
- Language modes: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_language_modes?view=powershell-7.6
- Type conversion: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_type_conversion?view=powershell-7.6
- Lexical structure: https://learn.microsoft.com/en-us/powershell/scripting/lang-spec/chapter-02?view=powershell-7.6
- CharTraits.cs: https://github.com/PowerShell/PowerShell/blob/master/src/System.Management.Automation/engine/parser/CharTraits.cs
- Set-Clipboard: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/set-clipboard?view=powershell-7.6
- Terminal: https://learn.microsoft.com/en-us/windows/terminal/customize-settings/interaction
- SmartScreen: https://learn.microsoft.com/en-us/windows/security/operating-system-security/virus-and-threat-protection/microsoft-defender-smartscreen
- SAC: https://learn.microsoft.com/en-us/windows/security/application-security/application-control/smart-app-control
- TerminalFix: https://www.microsoft.com/en-us/security/blog/2026/08/28/terminalfix-campaign-deploys-reverse-tunnel-through-multistage-intrusion
- ClickFix, 2026-12-08: https://www.microsoft.com/en-us/security/blog/2026/12/08/clickfix-campaign-targets-crypto-users-with-ai-coding-agent
- Offensys: https://offensys.com/blog/detecting-clickfix-move-from-win-r-to-win-x
- SPI: https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-systemparametersinfow
- UAC: https://learn.microsoft.com/en-us/windows/win32/dxtecharts/user-account-control-for-game-developers
- GetDpiForMonitor: https://learn.microsoft.com/en-us/windows/win32/api/shellscalingapi/nf-shellscalingapi-getdpiformonitor
- Super User 1836594: https://superuser.com/questions/1836594/can-we-get-text-scaling-and-monitor-properties-with-wmi/1836706
- SetDPI #13: https://github.com/imniko/SetDPI/pull/13
- Noverse: https://noverse.dev/docs/win-config/visibility/minimal-visual-effects
- regkit: https://github.com/nohuto/regkit/blob/main/assets/bitfields/UserPreferencesMask.regkit-bitfield.jsonc
- muse4ai: https://github.com/andrew-babo/muse4ai/blob/main/desktop/src/main/winDisplay.ts
- Insider 26120.1340: https://blogs.windows.com/windows-insider/2024/08/05/announcing-windows-11-insider-preview-build-26120-1340-dev-channel/
- OpenLogi: https://github.com/AprilNEA/OpenLogi/blob/master/crates/openlogi-hook/src/windows/scroll_direction.rs
- Super User 310681: https://superuser.com/questions/310681/inverting-direction-of-mouse-scroll-wheel
- Touchpad scroll speed, 2026-09-10: https://learn.microsoft.com/en-us/windows-insider/release-notes/release-preview-24h2-25h2/build-26100-9539-26200-9539
- Haptic signals: https://learn.microsoft.com/en-us/windows-insider/release-notes/release-preview-26h1/build-28000-2173
- Pointer indicator: https://learn.microsoft.com/en-us/windows-insider/release-notes/release-preview-24h2-25h2/build-26200-10066-26300-10066
- Mouse settings names, 2026-03-31: https://support.microsoft.com/en-us/windows/hardware/input-devices/change-mouse-settings and https://support.microsoft.com/tr-tr/windows/hardware/input-devices/change-mouse-settings
- sekin: https://sekin.in/how-to-customize-mouse-settings-on-windows-11
- Apple 102430: https://support.apple.com/en-us/102430
- NSPasteboard: https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior-swift.enum
