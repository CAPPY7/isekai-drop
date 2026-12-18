# Isekai Drop

A free, private app for sending files **directly** between your own devices
(and friends' and family's). No cloud upload, no accounts, no ads.

**Status: 0.12.4 test build (not a public release).** Encrypted direct transfers on the same Wi-Fi or hotspot. The first pairing checks a code, or uses a QR scan; later sends to that device stay one tap. Files and folders, pause/resume, resume after an interruption, trusted and blocked devices, real history, a benchmark log, text/link sending (since 0.12.1), Android share sheet and background transfers with a notification (since 0.12.0), Settings > About. English only. The phone look was updated in 0.12.4 (nearby radar, four tabs). A large transfer keeps its memory use low, and installer files warn you before they open. Most of this is checked only by automatic tests on the build computer; see docs/DEVICE_TEST_CHECKLIST.md, docs/ACCEPTANCE.md and docs/AUDIT.md. Nothing has been benchmarked against LocalSend yet (docs/BENCHMARK_PLAN.md). Real phones: NOT TESTED.

## What works where (honest limits)
| Platform | Install | Finds others | Others find it | Limits |
|---|---|---|---|---|
| Android 8+ | APK from latest-build (signed with the owner's release key) | UDP + Bonjour | yes | Use the phone's normal hotspot when there is no router (Connect > No Wi-Fi router?). Android 10+ saves straight into Downloads/Isekai Drop; Android 9 and older copy there at the end. A notification keeps a transfer going when you switch apps (Cancel button); swiping the app away still stops it. Share > Isekai Drop from other apps. Background running, share sheet and Open on real phones: NOT TESTED. |
| iPhone / iPad | UNSIGNED .ipa, sideloaded with **your own** Apple ID (AltStore/Sideloadly). Free Apple ID = 7-day expiry, 3 devices. NOT TESTED | Bonjour only | yes (Bonjour) | Must allow Local Network. **Foreground only**: transfers stop in the background. Windows/Linux PCs don't appear: scan their QR code or type their address. No folder picking. Received text has Copy but no Open link. |
| Windows 10/11 | `isekai-drop-windows-setup.exe` on latest-build (unsigned) | UDP + Bonjour (browse) | UDP only | SmartScreen warns (More info > Run anyway); Smart App Control (if On) blocks it, see docs/WINDOWS_INSTALL.md. Allow it in the firewall prompt. iPhones can't find it automatically. |
| macOS 12+ (Apple Silicon including M5, and Intel) | `isekai-drop-macos.dmg` on latest-build (ad-hoc signed, not notarized) | UDP + Bonjour | yes | First open: right-click > Open, or System Settings > Privacy & Security > Open Anyway. See docs/MAC_INSTALL.md. Local Network permission on macOS 15+. NOT TESTED on a Mac. |
| Linux x64 | tar.gz from Actions | UDP + Bonjour (browse) | UDP only | Needs GTK 3 and libsecret. Without an unlocked keyring the device key is stored in a private file (mode 600) instead. Open TCP 47820 and UDP 47821 in the firewall. Tested only headless on the build box. |

What changed in each version: RELEASE_NOTES.md. Coming from 0.11.0 or older on Android? **Uninstall the old app once** (it used the old dev key), then install (see "Security note" below).

Speed: no speed is promised. Shown speeds are measured live. Real results depend on your devices and Wi-Fi.

## Friends and family: how to give them the app
The repo is **public**: send them the link
`https://github.com/CAPPY7/isekai-drop/releases/tag/latest-build` (no GitHub
account needed), or send them the file yourself through any messenger or
cloud drive. They install it as in "Install on Android" from step 3 (Windows or Mac:
see "Other platforms").
Tell them: the app is a test version (not from the Play Store). Pairing is one tap: they tap your device and you tap Accept (comparing the 16-digit code or scanning the QR code is optional but safer on shared Wi-Fi, see PRIVACY.md). They should only accept files from people they know.
Updates install over the old app (same release key since 0.11.1, docs/RELEASE_SIGNING.md); pairings and history stay.

Earlier phases: Phase 3 had real, encrypted sending on the same Wi-Fi or hotspot with code pairing and approval; Phase 4 added folders, pause/resume, queue, QR and hotspot options.

## Send a file between two devices (quick guide)
1. Install and open Isekai Drop on both devices. Put both on the same Wi-Fi.
2. On device A tap **Connect**. Scan B's QR code, or tap B when it appears
   in the list. (Address and port are under **Advanced**.)
3. B asks "Accept A?": tap **Accept** on B. (Optional but safer on shared
   Wi-Fi: check that both screens show the same 16-digit code, or use the QR code.)
4. On A tap **Send**: 1 **Pick files**, 2 pick B, 3 tap **Send** at the bottom.
5. On B tap **Accept**. (No router? See Connect > "No Wi-Fi router?".) Received files go to **Downloads/Isekai Drop** (Android)
   or **Downloads/Isekai Drop** folder (Windows/Mac/Linux).

## How it works (no computer needed by you)
1. Code changes are pushed to this public GitHub repo.
2. GitHub Actions (GitHub's free build computers) automatically builds the apps.
3. The Android app (APK, the Android install file), the Windows installer, the
   Mac disk image and the unsigned iPhone file are published to the release
   called **latest-build**.

> The repo is **public**: the release page and downloads work without a
> GitHub account. These are TEST builds (Android: signed with the owner's
> release key, see "Security note" below; Windows and Mac: not
> Microsoft/Apple-signed).

## Install on Android (first time)
1. On your phone, open Chrome.
2. Open `https://github.com/CAPPY7/isekai-drop/releases/tag/latest-build`.
3. Under **Assets**, tap `isekai-drop-android-arm64.apk` (smaller, works on
   most phones from about 2017 on). If it says "App not installed", use
   `isekai-drop-android-universal.apk` instead (works on all phones). Each new
   build replaces these files; the build number is in the release text.
4. When Chrome warns about the file, tap **Download anyway**.
5. Tap **Open** when the download finishes.
6. If asked, tap **Settings**, turn on **Allow from this source**, then go back.
7. Tap **Install**. Then tap **Open**.

## Install on iPhone (UNSIGNED .ipa - NOT TESTED)
The iPhone file is **UNSIGNED**. We do not sign it. You sign it yourself with your own free Apple ID. With a free Apple ID the app stops opening after **7 days**; repeat the steps (or refresh) to keep it working.
These steps have NOT been tested by us.

Get the file: open the "latest-build" release on GitHub and download `isekai-drop-ios-unsigned.ipa` (always the newest build).

AltStore (Windows 10+ or macOS 11+):
1. Install AltServer from https://altstore.io/ on your computer.
2. Connect the iPhone by cable and tap "Trust" on the phone.
3. Use AltServer to install AltStore on the iPhone, signing in with your Apple ID.
4. On the iPhone: Settings > General > VPN & Device Management > trust your Apple ID.
5. Copy the .ipa to the iPhone, open AltStore > My Apps > "+", and pick the .ipa.
6. Open AltStore every few days to refresh the app before the 7 days run out.

Sideloadly (Windows or macOS):
1. Install Sideloadly from https://sideloadly.io/.
2. Connect the iPhone by cable and tap "Trust".
3. Drag the .ipa into Sideloadly, type your Apple ID, and press Start.
4. On the iPhone: Settings > General > VPN & Device Management > trust your Apple ID.
5. After 7 days, repeat step 3.

First start on iPhone: allow "Local Network" when asked. Keep the app open while sending.

## Update
Repeat the same steps with the newer APK. It installs over the old one and
keeps your data, because every test build is signed with the same key.
In the app, Settings > About Isekai Drop shows the version, build number
and a link to the latest test build.

## Troubleshooting
| Problem | Fix |
|---|---|
| Page shows 404 | Check the link: `https://github.com/CAPPY7/isekai-drop/releases/tag/latest-build` (no login needed). |
| "App not installed" | An older copy signed differently is installed. Uninstall Isekai Drop, then install again. |
| "Install blocked" | Allow "Install unknown apps" for Chrome (Settings → Apps → Chrome → Install unknown apps). |
| Play Protect warning | Tap **More details → Install anyway**. It is warning because the app is not from the Play Store. |
| Devices do not find each other | Some Wi-Fi networks (guest/office/"AP isolation") block devices from seeing each other. Tap Connect > Search this network, use a phone hotspot instead, or type the address. On Windows allow Isekai Drop in the firewall prompt. |
| No APK in Assets | The latest build may still be running or failed. Check the **Actions** tab. |

## Security note: signing key (new in 0.11.1)
From 0.11.1 the APKs on the latest-build release are signed with the
owner's private **release key**. Check: certificate SHA-256
`8131623f17c711dc42322f2ba9b6426edd298de27f783ffdbd30d04e30a9049b`
(`apksigner verify --print-certs app.apk`).
**One-time reinstall:** if you have 0.11.0 or older (signed with the old,
public dev key), uninstall Isekai Drop first, then install 0.11.1 and pair
again. Received files stay; pairings and history are lost. Later updates
install normally. The dev key in this repo (`android/app/isekai-drop-dev.jks`)
is only for local test builds; CI uses it only if the release secrets are
missing, and then says so in the run.

## Other platforms
1. **Windows 10/11:** download **`isekai-drop-windows-setup.exe`** from the
   **latest-build** release (one file), run it, click Install. No admin
   needed; it installs to `%LOCALAPPDATA%\Programs\Isekai Drop` with a Start
   menu entry (desktop icon optional) and an uninstaller (Settings > Apps).
   Allow the firewall prompt (Private networks).
   - It is **NOT code-signed** (decision: it stays unsigned for now).
     SmartScreen ("Windows protected your PC"): click **More info > Run anyway**.
   - **Windows 11 Smart App Control** (if On) may block unsigned apps, the
     installer and the app, with no "Run anyway" button. Then the only way
     is to turn Smart App Control off (Windows Security > App & browser
     control > Smart App Control settings; your choice, it lowers
     protection). Details: `docs/WINDOWS_INSTALL.md`.

2. **macOS 12+** (MacBook Air M5 and other Apple Silicon or Intel Macs):
   download **`isekai-drop-macos.dmg`** from the **latest-build** release
   (no GitHub account needed), open it, drag **Isekai Drop** to
   **Applications**, then **right-click the app > Open** the first time
   (or System Settings > Privacy & Security > **Open Anyway**). If Mac
   says the app is damaged, see `docs/MAC_INSTALL.md`. NOT TESTED on a
   real Mac. Allow Local Network if asked.
3. Linux: the Linux build is a CI artifact only (Actions tab, newest green
   run > `isekai-drop-linux`; you must be logged into GitHub).
   `tar xzf isekai-drop-linux-x64.tar.gz`, then run `./isekaidrop` inside
   the folder.
iPhone: see "Install on iPhone" above.

## Documents
- `docs/SPECIFICATION.txt`: what the app must do
- `docs/TECH_CHOICE.md`, `docs/ARCHITECTURE.md`, `docs/CONNECTION_OPTIONS.md`, `docs/BUILD_AND_INSTALL.md`, `docs/WINDOWS_INSTALL.md`, `docs/MAC_INSTALL.md`
- `ROADMAP.md`, `AGENTS.md` (short entry), `DECISIONS.md`, `CHANGELOG.md`, `PRIVACY.md`, `THIRD_PARTY_NOTICES.md`, `RELEASE_NOTES.md`
- `docs/DEVICE_TEST_CHECKLIST.md` (what to test on real devices), `docs/PROTOCOL.md`, `docs/SPEED.md`, `docs/BRANCH_PROTECTION.md`
- Older plans kept for reference: `docs/UI_SPEC_0.11.md`, `docs/BENCHMARK_SPEED_0.9.2.md`
- `docs/AUDIT.md` (bug list), `docs/ACCEPTANCE.md`, `docs/BENCHMARK_PLAN.md`, `docs/BENCHMARK_STEPS.md`, `docs/BENCHMARK_RESULTS_TEMPLATE.md`, `docs/RELEASE_SIGNING.md`, `docs/IOS_NOTES.md`
