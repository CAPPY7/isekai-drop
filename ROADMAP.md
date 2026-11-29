# Roadmap

## Phase 1 - Project, build pipeline, tech decision, UI plan
- [x] Tech choice researched (Flutter 3.47.7) - docs/TECH_CHOICE.md
- [x] Architecture, connection options, build/install docs
- [x] Flutter project (app name "Isekai Drop", ID com.isujaykumar.isekaidrop)
- [x] One screen "Isekai Drop - Phase 1 works", dark theme, design tokens
- [x] Original placeholder icon
- [x] UI separated from transfer-engine interface (stub only)
- [x] Lint (flutter analyze) and passing tests
- [x] .gitignore for builds, secrets, release keys
- [x] Throwaway DEV signing key; versionCode = GitHub run number
- [x] GitHub Actions: Android, Windows, macOS, Linux, iOS (unsigned attempt)
- [x] README, ROADMAP, AGENTS, PRIVACY, THIRD_PARTY_NOTICES
- [x] Owner installs the APK on Android and confirms (owner said "next")
- [x] DEV key fingerprint identical over two consecutive builds (runs 1 and 2: 5b36ee…57c1)
- [x] Owner chose: iOS signing SKIPPED for now (unsigned compile-only build stays)

## Phase 2 - All UI screens with DEMO data (no networking)
- [x] Design tokens; dark / light / system theme setting, saved on the device
- [x] Separate phone (bottom bar) and desktop (side rail) layouts
- [x] Home, File Selection, Sending, Connect Device, Trusted Devices, History, Settings
- [x] Real system file picker (multi-select) with total size; desktop drag-and-drop
- [x] DEMO data engine behind the TransferEngine interface, labelled "DEMO - not a real transfer"
- [x] Empty, loading and error states; confirm before revoke / clear
- [x] Accessibility labels, 48 px touch targets, Back returns to Home
- [x] Widget tests: theme switch, navigation, revoke confirmation (+ error, clear history)
- [x] Extra smaller arm64 APK (under 25 MB) for chat attachment
- [x] Owner tests the screens on Android (owner said "next")

## Phase 3 - Secure pairing and direct transfer (same network first)
- [x] Per-install identity (ECDSA P-256 + self-signed cert), key in secure storage (fallback noted)
- [x] Discovery (UDP multicast/broadcast) + typed IP/port fallback
- [x] QR pairing - not in Phase 3; done in Phase 4 (mobile_scanner, owner decision)
- [x] Pairing by 16-digit verification code with approval on both devices
- [x] Mutual TLS 1.3 sessions, peer key pinned by fingerprint; unknown/revoked keys fail TLS
- [x] Identity change detected -> blocked until revoke + pair again
- [x] Chunked streaming, temp .part files, SHA-256 verify before finalising, safe names, no overwrite
- [x] Recipient approval for every incoming transfer; unknown devices cannot send
- [x] Real engine on Home, Connect, Send, Sending/Receiving, Trusted Devices (History was still DEMO; real since Phase 6)
- [x] Measured speed only
- [x] Tests: pairing, hashing, path traversal, tampered chunk, unknown device, revoke, identity change
- [x] Loopback benchmark on the build computer recorded (CHANGELOG.md)
- [ ] Owner tests on two real devices (NOT TESTED; see docs/DEVICE_TEST_CHECKLIST.md)

## Phase 4 - No router: Android <-> Windows and Android <-> macOS
- [x] Owner chose connection options A + B + C (docs/CONNECTION_OPTIONS.md)
- [x] A: phone-hotspot guide; B: Windows Mobile Hotspot guide (in app)
- [x] C: Android app-made local-only hotspot (permission explained first)
- [x] Guides: local network permission / firewall, keep app open, not found
- [x] QR pairing with mobile_scanner (owner decision); QR shows key fingerprint
- [x] Folder sending with structure kept; multi-file queue (one send at a time)
- [x] Pause / resume / cancel while the app stays open (both sides)
- [x] Diagnostics screen: method, link speed (Android/Windows), last error
- [x] Loopback tests: folders, hostile paths, pause/resume, queue, QR
- [x] Manual test plan (old Phase 4 plan removed in 0.12.2; replaced by docs/DEVICE_TEST_CHECKLIST.md)
- [ ] Owner runs the manual test plan and records numbers (NOT TESTED)

## Phase 5 - iPhone/iPad interoperability and platform fallbacks
- [x] Apple rules researched with real sources: docs/IOS_NOTES.md
- [x] Bonjour `_isekaidrop._tcp` (iOS/macOS advertise+browse, Android NSD advertise+browse, Windows/Linux browse only)
- [x] iOS: UDP discovery off (needs Apple multicast entitlement), IP/QR fallback, Files app (Documents), share sheet, foreground-only note
- [x] Linux build runs headless under xvfb; keyring + no-keyring fallback; XDG-folder fallback
- [ ] iOS runtime on a real iPhone: NOT TESTED (no Mac/iPhone; owner declined paid program, no signing by us)
- [ ] iOS signing: NOT DONE by owner decision (NO App Store, NO paid program, 2026-10-16)

## Phase 6 - Trusted devices, history, queues, integrity, resume
- [x] Trusted devices: Verified / Trusted / Unknown / Identity changed / Revoked; rename, Check code (re-verify), revoke, remove (all destructive actions ask)
- [x] Identity change blocks until paired again (with key-changed warning); revoked devices rejected by TLS
- [x] Send queue, clear errors, Retry, Clear finished
- [x] Resume: authenticated (sender key + transfer id), offset-based, whole file re-hashed; survives network drop and app restart (receiver state on disk, 7-day expiry)
- [x] Real persisted History (no contents; names optional, hide/delete names; clear asks); DEMO history removed
- [x] Settings: receive on/off, auto-receive (verified only, off by default, confirm), history names, visibility
- [x] Versioned migrations: trust 1->2, settings 1->2, history 0->1; tests (test/phase6_test.dart, app_test.dart)
- [ ] On-device tests (NOT TESTED on phones yet)

## Phase 7 - Benchmark against LocalSend (identical conditions)
- [x] Plan, printable steps, results template (docs/BENCHMARK_*.md); all results NOT TESTED
- [x] In-app benchmark log (measured numbers + conditions only, median/min/max, CSV export)
- [x] Code audit: docs/AUDIT.md (18 items); Security #1, #2 and Crash #17 fixed, each with a test
- [x] docs/ACCEPTANCE.md (7 PASS automated/box, 0 FAIL, 4 NOT TESTED)
- [x] RELEASE_NOTES.md draft, THIRD_PARTY_NOTICES regenerated (77 packages), README limits + friends/family steps
- [x] Release-signing workflow prepared (manual only, secrets not set): docs/RELEASE_SIGNING.md
- [ ] Owner runs the benchmark (docs/BENCHMARK_STEPS.md) -> measured results table (NOT TESTED)
- [x] Owner picks a signing option and adds secrets (done in 0.11.1, Phase 7m)

## Phase 7b - Audit fixes before the release key (0.7.1)
- [x] Audit #3-#9 fixed, one commit + test each (docs/AUDIT.md)
- [ ] Devices: Android 9 Downloads, Visible off browsing, Interrupted sends retry (NOT TESTED)

## Phase 7c - Minor audit fixes (0.8.0)
- [x] Audit #10-#16, #18 fixed or improved, plus #19 (hang) found and fixed; tests for each
- [x] Measured loopback speed and memory before/after (docs/AUDIT.md #10, #18)
- [x] Release key created by the owner
- [ ] Release workflow run (`android-release.yml`, draft only): NOT DONE - never run (an earlier tick here was wrong; CI was blocked, see CHANGELOG.md). Main builds are release-signed since 0.11.1.
- [ ] Phone measurements (speed, memory, UI smoothness) NOT TESTED

## Phase 7d - Real-device connection fixes (0.8.1)
Owner report on 0.7.1: devices do not find each other, pairing fails, sending fails (Android-Android, Android-PC; home Wi-Fi and app hotspot).
- [x] A: pairing start message (pair_hello) + 2-minute wait while the user compares; clearer dialog (AUDIT #20)
- [x] B: Diagnostics problem log (last 20), counters, multicast lock result, NSD error codes, Copy report (#21)
- [x] C: Android binds to a Wi-Fi without internet; discovery per network incl. subnet broadcast (#22)
- [x] D: address ranking for QR / My addresses (no mobile data / VPN) (#23)
- [x] E: Windows Firewall read-only check + help (#24)
- [x] Local release arm64 APK, versionCode 1001 (dev key)
- [ ] Owner tests on phones + PC; send the Diagnostics "Copy report" if it still fails (NOT TESTED)

## Phase 7e - Make the core flow work (0.9.0)
Owner: "This doesn't work... decide what's best, remove or add things and make this app work".
- [x] Search this network (direct TLS probe of the local /24) + auto-search on Connect (AUDIT #25)
- [x] Unicast reply to discovery (#26); responder saves the peer port (#27)
- [x] Error dialogs with reason + firewall hint (#28)
- [x] Removed the app-made hotspot and its location/nearby permissions (#29)
- [x] Real two-network-stack e2e (netns) on the box; env-gated tests test/e2e_peer_test.dart + e2e_client_test.dart
- [ ] Android emulator e2e (blocked: box KVM fault) - NOT TESTED
- [ ] Owner tests on phones + Windows PC (NOT TESTED)

## Phase 7f - Sending works, one-tap pairing (0.9.1)
Owner on 0.9.0: "Matching the device is still buggy and not user friendly it should be one click pair... the sending is not working even if device is verified" (send failed at 0 B: "Could not reach the other device").
- [x] Root cause 1 (reproduced): new certificates were valid only from "now"; a phone whose clock is a bit behind rejected them during the send handshake. Now valid from 2 days ago (AUDIT #31)
- [x] Root cause 2 (code review, Android 11+): picked files were re-opened via /proc/self/fd, which scoped storage can refuse. Now read through ContentResolver (#32)
- [x] Stage-specific send/receive errors in the screen and Diagnostics (#33)
- [x] One-tap pairing (TOFU), optional code check, send to an unpaired nearby device with ONE accept (#34)
- [x] Tests: test/one_tap_test.dart (11), netns e2e one-tap + both directions, 12-14.5 MB
- [ ] Real phones (NOT TESTED)

## Phase 7g - Speed (0.9.2)
Owner on 0.9.1: "Speed is only 6-10 MB/s mostly 6 I said I wanted 60-70" (OnePlus 8 + OnePlus 9, Wi-Fi 6 router with 2.4 + 5 GHz).
- [x] Stage bench + two-process e2e on the box (docs/BENCHMARK_SPEED_0.9.2.md)
- [x] Android reads 4 MiB on a background TaskQueue, 2 in flight; native SHA-256 on both sides (integrity kept)
- [x] 256 KiB data frames, sparser progress samples, Wi-Fi high-perf lock (API < 34)
- [x] Wi-Fi band + link speed in Transfer/Diagnostics, "Use 5 GHz" hint on 2.4 GHz
- [x] Rejected by measurement: overlapped receive writer (slower)
- [ ] Measure on the real phones (5 GHz vs 2.4 GHz) (NOT TESTED)
- [x] Direct link for >36 MB/s: built in 0.10.0 (Phase 7h)

## Phase 7h - Fast direct for every device pair (0.10.0)
Owner on 0.9.2: "What about other devices? Phone to phone works more speed then what about other speed build this".
- [x] Engine: direct_req/direct_ok/direct_no/direct_end over the trusted session, automatic for Android<->Android 64 MiB+, router fallback with reason (docs/CONNECTION_OPTIONS.md)
- [x] Android native: Wi-Fi Direct group (5 GHz first, then any band), LocalOnlyHotspot fallback, join by P2P connect or WifiNetworkSpecifier, link-lost events
- [x] UI: Connect > Fast direct (host QR codes, PC join form, Windows hotspot, iPhone steps), scanner reads Fast direct and Wi-Fi codes, Settings switch with permission explanation, route + band on Transfer and Diagnostics
- [x] Tests: test/direct_test.dart, direct_unit_test.dart, android_direct_test.dart, fast_direct_ui_test.dart
- [ ] Real radios: Wi-Fi Direct 5 GHz, LOHS, specifier join, PCs/iPhone joining, Windows hotspot script (NOT TESTED)
- [ ] Measure the direct speed on the OnePlus 8 + 9 (NOT TESTED)

## Phase 7i - Speed test and ARM bottlenecks (0.10.1)
Owner on 0.10.0: OnePlus 8 -> 9 over Fast direct ran at 7.5 MB/s.
- [x] Diagnostics Speed test: raw TCP, TLS lane, TLS main, sender read+hash, receiver write (Downloads/MediaStore + temp), native hash, Wi-Fi tx/rx, Copy report (docs/SPEED.md)
- [x] File data over a background-isolate TLS data lane, TransferableTypedData, 4 MiB flush window, big socket buffers
- [x] Box bench 36.0 -> 82-90 MB/s
- [ ] Run the Speed test on the OnePlus 8 + 9 and fix the slowest step (NOT TESTED)

## Phase 7j - Network bottleneck on Fast direct (0.10.2)
Owner on 0.10.1: plain TCP 6.9, TLS 7.1/8.8 MB/s; disk/hash 121-312 MB/s -> network.
- [x] Direct group asked on the router's (non-DFS 5 GHz) channel, report shows real group MHz/role/interface
- [x] Wi-Fi lock (LOW_LATENCY 34+, HIGH_PERF older) + partial wake lock during transfers and the Speed test
- [x] 4 striped TCP streams per data lane (negotiated, old apps 1)
- [x] Speed test rows: 4 streams, native Kotlin raw TCP 1/4 streams, TLS 4 streams; interface kind; MCC/router warnings
- [ ] Re-run the Speed test on the OnePlus 8 + 9 (NOT TESTED)

## Phase 7k - Windows installer (0.10.3)
- [x] Single-file Inno Setup installer `isekai-drop-windows-setup.exe` (per-user, no admin), only Windows file on latest-build
- [x] Exe version info (Isekai Drop / version); CI silent install + uninstall smoke test
- [x] Stays unsigned (owner decision); Smart App Control documented (docs/WINDOWS_INSTALL.md)
- [ ] Install on a real Windows 11 PC (NOT TESTED)

## Phase 7l - Easier screens + Windows speed findings (0.11.0)
- [x] UI spec docs/UI_SPEC_0.11.md items 1-26 (see RELEASE_NOTES for the list and what was not done)
- [x] Tests: onboarding, empty states, Send steps, 200% text at 320 dp, TalkBack labels, contrast, transfer/finished/error views
- [x] Windows Wi-Fi link + Ethernet + adapter power saving / roaming in Diagnostics and the Speed test
- [x] Auto (fastest) route from measured per-device speeds; route shown on the transfer
- [x] "Always allow this device" on the receive prompt (done in 0.12.0, D3)
- [x] Open / Show in folder on Android (done in 0.12.0, D4)
- [ ] Owner Speed test Windows -> Android with the new link line (NOT TESTED)

## Phase 7m - Release signing (0.11.1)
- [x] New release key (owner approved; old backup lost), 4 repo secrets set
- [x] android.yml: release key when secrets exist, dev key fallback with a warning, fingerprint check
- [x] Docs: README, AUDIT #35, BUILD_AND_INSTALL, RELEASE_SIGNING, PRIVACY, RELEASE_NOTES
- [ ] Owner saved the key backup (NOT DONE: the build-box copy /workspace/isekai-drop-keybackup/ is kept until the owner confirms)
- [ ] One-time uninstall + reinstall on the owner's phones (NOT TESTED)

## Phase 7n - macOS disk image on latest-build
- [x] CI builds a universal (arm64+x86_64) release app, ad-hoc signs it, packs `isekai-drop-macos.dmg`, and publishes it to latest-build with the same replace-by-stable-name logic as the other platforms
- [x] Entitlements: network client/server, user-selected read-write, Downloads read-write; Bonjour and Local Network keys already in Info.plist
- [x] docs/MAC_INSTALL.md (right-click Open / Open Anyway / `xattr -cr` fallback), README and release notes
- [ ] Running on a real Mac: NOT TESTED

## Phase 7o - 0.11.2 hotfix: phone to phone
- [x] Root cause: shared certificate subject; a receiver with 2+ paired devices refused all but one (reproduced, test/samename_0112_test.dart)
- [x] Unique subject per device; old identities renewed on first start (same device id), note on Home
- [x] Forget and pair again (sender), Needs pairing again card (receiver), replaces-pairing warning on the prompt
- [ ] Owner: update all devices, pair again, phone <-> phone send (NOT TESTED)
- [ ] Speed items from the owner's Windows Speed test (netsh parse localized, direct link Windows <-> Android, faster hashing) (OPEN, waits for the owner's Speed test results)

## Phase A (0.11.2) - security and safety (plan 0.11.1 -> 0.12.0)
- [x] A1 Android backup off (backup_rules + data_extraction_rules); no new key when the key store throws (retry once after 2 s, IdentityUnreadable screen); damaged fallback guarded
- [x] A2 Discovery input validated (id/fp/port/strings), names cleaned by runes, max 64 nearby, 5 new ids/address/10 s, max 4 updates/s; cleanSystemName
- [x] A3 pair_hello wait per address (max 2, 45 s), 60 s cooldown after Decline/expiry, Block this device + Blocked list (blocked_devices.json)
- [x] A4 secureDelete: zeros first, flush, then truncate + delete
- [x] A5 Fallback key file: create empty, mode 600, then write
- [x] A6 runZonedGuarded + FlutterError/PlatformDispatcher handlers -> Diagnostics; Copy details on the start error screen
- [ ] On real devices (owner): backup/restore, Keystore hiccup, pairing cooldown/block, error screen (NOT TESTED)

## Phase B (0.11.3) - CI for every platform
- [x] B1 .github/workflows/ci.yml (push main, pull_request, by hand, workflow_call): analyze + test
- [x] B2 android/windows/macos/ios publish jobs need ci; linux build needs ci; Android tests run once
- [x] B3 every action pinned to a full commit SHA (version in a comment)
- [x] B4 .github/dependabot.yml (github-actions + pub, weekly, minor/patch grouped)
- [x] B5 docs/BRANCH_PROTECTION.md
- [ ] Owner: turn on the ruleset from docs/BRANCH_PROTECTION.md (NOT DONE)
- [x] B6 the old connection test text file removed from the repo

## Phase C (0.11.4) - send and receive quality
- [x] C1 Android 10+ receive writes straight into a hidden Downloads item (no double copy), native SHA-256, deleted on failure; copy fallback needs 2x free space; Android 9- unchanged
- [x] C2 Sending to an unpaired device: "Does the other screen show the same code?" first; no file names before; "New device" label; PROTOCOL/PRIVACY updated
- [x] C3 "N files were not added" with the reason (unknown size, too deep, over 20000, unreadable)
- [x] C4 Android keeps read access to picked files for Retry after restart; given back when not needed
- [x] C5 Offer limits 8 TiB/file, 16 TiB total; max 5 resume states per device, partial data <= half the free space
- [x] C6 Path check with separator, peerCertificate guard, UiEnv instead of FLUTTER_TEST, Activity Result API, 30 min peer-pause cap, empty catch blocks reviewed
- [ ] On real phones (owner): C1 direct save, C2 dialog, C3 picker counts, C4 Retry after restart, C6 picker after recreation (NOT TESTED)

## Phase D (0.12.0) - daily-use features
- [x] D1 Android share sheet: Share > Isekai Drop opens the Send screen with the files ("Shared from another app"); unknown size / unreadable counted
- [x] D2 Foreground service (dataSync) + progress notification with Cancel, "incoming request" notice; notification permission asked once with an explanation
- [x] D3 "Always allow this device" (verified only), trusted_devices.json schema 3, turn off in Trusted devices
- [x] D4 Open / Show in folder after receiving on Android (FileProvider / Downloads item) and desktops; Show folder in History
- [ ] On real phones (owner): share from Gallery/Files, notification + Cancel, app in the background during a transfer, Open on Android 9 and 10+ (NOT TESTED)
- [x] Phase E started after the owner said "next"

## Phase E (0.12.1) - text, About (languages removed in 0.12.2)
- [x] E1 Send a text or link (max 8 KB, `{"t":"text"}`, protocol v1); receiver asks, Copy / Open link (never automatic); old apps -> "Update the other app"; History "Text received" only
- [x] E2 Hindi/Kannada screens were added in 0.12.1 and REMOVED in 0.12.2 at the owner's request (E2r): the app is English only
- [x] E3 Settings > About: version + build, key, latest-build link, how to update, Licences
- [ ] On real devices (owner): text between devices, Open link, About (NOT TESTED)
- [x] Phase F started after the owner said "next"

## Phase F (0.12.2) - docs clean-up (+ E2r: English only)
- [x] E2r Hindi/Kannada and the Language setting removed (owner's request); settings schema 5 drops the saved language
- [x] F1 README status line = current version; limits table and quick guide updated
- [x] F2 ARCHITECTURE: real engine and storage, no "DEMO" history
- [x] F3 PROTOCOL: built features instead of "Not yet"; text messages, confirm-before-send (C2), cooldown and blocked devices (A3)
- [x] F4 AGENTS.md split into DECISIONS.md (rules) and CHANGELOG.md (per-phase notes)
- [x] F5 ACCEPTANCE re-run and re-dated (7 PASS automated/box, 0 FAIL, 4 NOT TESTED); 1 GiB memory growth recorded as AUDIT #68 (OPEN)
- [x] F6 THIRD_PARTY_NOTICES regenerated (77 packages), all licences re-checked
- [x] F7 ROADMAP: old "Phase 8" merged here, done items ticked
- [x] F8 docs/DEVICE_TEST_CHECKLIST.md (2 Android phones + 1 Windows PC, 15 rows, all NOT TESTED until the owner fills it in)
- [x] F9 every doc link and file name checked (test/f_docs/f9_doc_links_test.dart; history docs AUDIT/CHANGELOG/RELEASE_NOTES excluded on purpose); README document list completed
- [x] Security tests for the acceptance tests (was Phase 8): ACCEPTANCE #1-#4 have automated tests (unknown, cooldown/blocked, identity change, revoke, tamper)
- [x] Real release key (was Phase 8): since 0.11.1, never committed, CI signs main builds
- [ ] Acceptance on devices: packet capture (#4), phone memory (#5, AUDIT #68), no-internet hotspot (#8), platform limits (#9), UI smoothness (#10), LocalSend comparison (#11) (NOT TESTED)
- [ ] Owner fills in docs/DEVICE_TEST_CHECKLIST.md (NOT TESTED)
- [ ] AUDIT #68 memory growth on a 1 GiB transfer (OPEN, needs a code phase)
- [ ] Next: nothing planned after Phase F - waits for the owner's device results (OPEN)

Note: the owner's phase prompts set the numbering. Spec phases 2-7 moved one step later because the owner made Phase 2 the UI phase.
