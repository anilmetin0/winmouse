# macOS 27.0–27.3.1 permissions and WinMouse

Written 2026-12-31 on macOS 27.3.1 (26C91), Xcode 27.3. Line numbers are from the 0.3.3 source.

Marks: **[C-local]** read or probed on this Mac. **[C-Apple]** Apple document or Apple DTS post. **[C-3p]** a third party's own test or code. **[I]** my inference. **[?]** not documented or sources conflict.

## 1. What System & App Protection Override (SAPO) is

- 27.3 splits the 27.0–27.2 section "Device Control and Data Access" into "System & App Protection Override" and "Accessibility". Apps are added by picking them from a list; there is a per-app scope, an "ask every time" option and a transparency indicator. [C-Apple: macOS 27.3 release notes; announced 2026-11-16]
- "Accessibility" now lists only apps with an Accessibility designation (screen readers, voice control). A mouse utility belongs in SAPO. [C-Apple: enterprise notes 148830, 2026-12-14; C-local: the settings extension's strings]
- The TCC service keeps its old name: `kTCCServiceAccessibility` is the full override, and `kTCCServiceAccessibilityPerTarget` holds "Choose Apps" grants. [C-local: strings in tccd and SecurityPrivacyExtension]

| Capability | On 27.3 | Mark |
|---|---|---|
| Active CGEventTap (`.defaultTap`), CGEventPost | Service `PostEvent`, never listed separately, accounted for under SAPO. Needs the full override | C-Apple (DTS, forum 857997, Nov–Dec 2026) |
| Listen-only tap | Input Monitoring (`ListenEvent`). It cannot replace WinMouse's tap, which has to swallow events | C-Apple (same thread) |
| AX API on other apps | SAPO, full or per chosen app | C-Apple, C-local (AXUIElement.h) |
| IOHIDServiceClient property writes | No TCC permission found | Project research, not re-tested here |

**"Choose Apps" is not enough for WinMouse.**
- Forum 860768 (beta 3), yabai v7.11.1 (2026-12-15) and Mac Mouse Fix #2140/#2141 all need the full override. [C-3p]
- What the failure looks like is disputed. yabai and 860768 say an active tap cannot be created; Rectangle PR #2022 (2026-12-22) says a session tap is created but receives nothing. [?]
- VoiceInk #1089 (beta 2) shows `accessibility=true, postAccess=false` in that state. [C-3p]

**Existing grants.** "All app permissions previously granted by users remain in effect." [C-Apple: 27.3 release notes]

**Expiry.** No source documents expiry or periodic re-prompting of the full override. Only "Ask First" per-app grants are temporary ("Allow Until Tomorrow"). [C-3p for the latter, beta]

**Granting.**
- Steps: "+" > choose the app > Override System Protections > confirm five warnings > Allow > password or Touch ID. To narrow a grant, remove and re-add the app. [C-Apple: support 149699, 2026-11-16; LinearMouse PR #1573, 2026-12-19]
- Restart: VoiceInk found none needed; LinearMouse restarts itself after the grant. WinMouse creates a new tap on retry, so it probably needs none. [I]

**No permission alert.**
- Developers saw no alert from `AXIsProcessTrustedWithOptions`, `CGRequestPostEventAccess` or a tap attempt on b2, b3 and RC (forum 860570, 860768, 857997). A post in HyperMe #1550 (2026-12-25) says the same for the final 27.3. [C-3p]
- tccd contains "Service kTCCServiceAccessibility does not allow prompting; returning preflight_unknown". [C-local]
- A tap attempt or `CGRequestPostEventAccess` puts the app under "Recently Requested" in the "+" menu. [C-3p: 860768 on b3; Rectangle #2035 shows that menu on 27.3.1]

**Indicator.** A Live Activity shows in the menu bar while an app uses SAPO. It can be reduced per app with the app's ⓘ > Live Activity; a small icon stays. [C-Apple: 148830; C-3p: 9to5Mac, updated 2026-12-14] The `defaults`/FeatureFlags tricks no longer work; do not recommend them.

The Platform Security Guide: I found no detail on SAPO.

## 2. Deep link and names

- `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` still opens the right list (SAPO) on 27.3. LinearMouse and a forum user (858112) verified it on 26C62. [C-3p] The anchor is present in the 27.3.1 extension, next to a new `Privacy_AccessibilityApps`. [C-local] I did not open it on this Mac.
- The URL scheme is undocumented. [C-Apple: DTS, 857997] `Privacy_AllFiles` is no longer supported in 27.3. [C-Apple]
- An open sub-sheet in System Settings can stop the link from navigating. [C-3p]

| Shipped string (27.3.1) [C-local] | English | Turkish |
|---|---|---|
| Section | System & App Protection Override | Sistem ve Uygulama Korumasını Geçersiz Kılma |
| Assistive section | Accessibility | Erişilebilirlik |
| Full grant | Override System Protections | Sistem Korumalarını Geçersiz Kıl |
| Limited grant | Choose Apps | Uygulama Seç |
| "+" menu group | Recently Requested | Son İsteyenler |
| ⓘ sheet option | Control Your Entire Mac and All Apps | Mac’inizin Tamamını ve Tüm Uygulamalarınızı Denetleme |
| Indicator | Live Activity | Canlı Etkinlik |
| 27.0–27.2 section | Device Control and Data Access | Aygıt Denetimi ve Veri Erişimi |

The Turkish 27.0–27.2 name comes from a TCC string still shipped in 27.3.1, not from a 27.0–27.2 system.

## 3. Preflight, request, reset

**New API (AXUIElement.h, macOS 27.3)** [C-local]
- `kAXTrustedCheckOptionTargetBundleIdentifier` with `kAXTrustedCheckTargetAllApplications` asks about the full override.
- Plain `AXIsProcessTrusted()` is also true when the user may have allowed only one app. It cannot confirm that WinMouse may work.
- Results are advisory; the header says not to cache them.
- CGEvent.h has no 27.x additions. `CGPreflight/RequestPostEventAccess` date from 10.15.

**Probe on this Mac** [C-local]
- From a terminal that holds the grant, everything returns true, including the all-apps check. In the sandbox everything returns false. This proves the API works, not how a partial grant behaves.

**Which check to use**
- 14–27.2: the existing trial tap plus the prompt from `AXIsProcessTrustedWithOptions`.
- 27.3+: the trial tap plus the all-apps check.
- `CGPreflightPostEventAccess()` keeps its launch-time answer (halo's research on b2/b3), so it is no live check. [C-3p]

**tccutil** (never run)
- SAPO is still service `Accessibility`, so the command in the code targets the right service. [C-local for the service name, I for the row]
- Mos #1107: after an update, a stale record bound to the old cdhash kept the tap "Denied (Service Policy)", even after re-adding the app with "+". Resetting `Accessibility`, `PostEvent` and `ListenEvent` together fixed it. [C-3p] Nobody isolated the minimal set.
- Whether `reset Accessibility` also clears PerTarget or PostEvent rows is undocumented. [?]

## 4. Ad-hoc signing

- The installed 0.3.3 is ad-hoc, and its designated requirement is only `cdhash …`. Every build is new code to TCC. [C-local; C-Apple: DTS thread 795739, 2025-08, and TN3127]
- This is not new in 27.3; the re-grant is only longer now. I found no 27.3 rule that treats ad-hoc apps differently on unmanaged Macs. The one mention is an MDM app-launch setting that now allows ad-hoc apps. [C-Apple: 148830]
- Gatekeeper: "Open Anyway" / "Yine de Aç" is unchanged; Control-click does not bypass it. [C-Apple: support 102445, 2026-05-27; C-3p test on 27.3, 2026-12-20]

**A stable self-signed certificate**
- Its requirement becomes `identifier "…" and certificate leaf = H"…"`, which stays the same between builds.
- OpenVoice #299 (macOS 27.2.1, 2026-12-18): build 2 with the same certificate kept Accessibility; an ad-hoc build lost it. chat-on-steroids #258 (27.0, Sept 2026): seven replacements kept the grants. [C-3p]
- On 27.3 the requirement was confirmed (OpenVoice PR #303, 26C62), but the N to N+1 permission check was explicitly not run. Keeping the grant on 27.3 is therefore [I].
- Costs: one last re-grant at the switch; no Gatekeeper trust; losing the key means another re-grant; a leaked key lets someone sign code that matches the users' grant. OpenVoice signs in a separate CI job that runs no third-party code.

## 5. Other 27.x changes

- **Tap crash.** Mac Mouse Fix #2122 (27.3 b2) crashed in `SLEventTapEnable` on a stale port; Mos #1092/#1110 crashed there from a race between threads. Fixes check `CFMachPortIsValid`. [C-3p] WinMouse has no crash report, and one thread owns its tap, so the Mos race does not apply.
- **Pointer.** LinearMouse #1580 (2026-12-21): 27.3 moves mice on a Logi Bolt receiver to parametric acceleration, and pinning `HIDPointerAccelerationAlgorithm = 0` fixes it. PointerController.swift already pins and re-checks it. No change needed. [C-3p, C-local]
- **Login items.** No SMAppService change found in the 27.3 SDK headers or the 27.0, 27.2 and 27.3 notes. launchd's quarantine fix (166415497) concerns plist files. [C-local, C-Apple]
- **Menu item images.** From macOS 27 AppKit "will typically hide images" unless `preferredImageVisibility = .visible`. The installed app is linked against SDK 27.3. [C-local: NSMenuItem.h, vtool]
- **Hidden menu bar items.** 27.0 hides items behind an overflow indicator when space is short. [C-Apple: 148830] I found no documented way to detect a user-hidden or overflowed item: `isVisible` changes only on removal, and forum 836113 (27 beta) reports `occlusionState` no longer helps. Reopening the app to show Settings, as WinMouse does, is the right fallback.
- **TCC database.** Apps can no longer read their local TCC database directly (27.0). WinMouse does not. [C-Apple]

## 6. Not verified

- WinMouse itself with a "Choose Apps" grant on 27.3.1, and whether tap creation fails or stays silent.
- That no alert appears on 27.3.1, by my own test (would have triggered a permission request).
- What each `tccutil reset` clears on 27.3.
- A self-signed grant surviving an update on 27.3.
- Whether `com.apple.tcc.access.changed` (App.swift:89) is posted for per-app changes. The name is still in tccd and the settings extension; per-app grants also have `com.apple.TCC.kTCCServiceAccessibilityPerTarget.authorization.changed`.
- Rectangle #2035 (managed Mac, 27.3.1): grant stored by path and the app stays unauthorised. Unknown whether it affects ad-hoc apps elsewhere.
- That `codesign --verify --deep --strict` (Sources/Shared/UpdateSupport.swift:135) accepts a self-signed build. Expected, not run.
- BetterTouchTool and BetterMouse: closed source, no public statement found.
- Forum threads 860570, 858535 and 863041 were readable only as search excerpts; 860768 through a mirror cached 2026-12-17.

## 7. Sources

- Apple: macOS 27 and 27.3 release notes (developer.apple.com/documentation/macos-release-notes, 27.3 copy cached 2026-12-29); developer.apple.com/news/?id=oqng0zjk (2026-11-16); support.apple.com/149699 (2026-11-16), /148830 (2026-12-14), /102445 (2026-05-27); forum threads 857997, 858112, 860570, 860768, 795739, 836113; TN3127.
- Local: SDK 27.3 AXUIElement.h, CGEvent.h, NSMenuItem.h, NSStatusItem.h, ServiceManagement; SecurityPrivacyExtension.appex; TCC.framework (tccd, loctable); `man tccutil`; `codesign -d` and `vtool` on /Applications/WinMouse.app; a preflight-only probe.
- GitHub: linearmouse/linearmouse #1562 #1571 #1572 #1573 #1580; yabai v7.11.1 (e639cab); Rectangle #2022 #2035; Mos #1092 #1107 #1108 #1110; Mac Mouse Fix #2122 #2140 #2141; Karabiner-Elements #4625 #4670; Beingpax/VoiceInk #1089; ThinkFlowLab/OpenVoice #299 #303; chat-on-steroids #258; HyperMe #1550. Hammerspoon: nothing relevant found.
- Press: TidBITS 2026-12-08, Eclectic Light 2026-12-16, AppleInsider 2026-12-22, 9to5Mac 2026-12-01 (updated 12-14).
