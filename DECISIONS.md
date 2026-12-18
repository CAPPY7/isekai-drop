# Decisions (rules that stay true)

Current rules for anyone changing this repo. Per-phase history: CHANGELOG.md.
Last checked: 0.12.4 (2026-12-18).

## Project
- Framework: **Flutter 3.47.7 stable / Dart 3.13.5** (docs/TECH_CHOICE.md).
  On the build box Flutter is at /home/box/tools/flutter (reinstall 3.47.7
  there if missing).
- App name "Isekai Drop", package/bundle ID `com.isujaykumar.isekaidrop`,
  Dart package `isekaidrop`. Repo: `CAPPY7/isekai-drop` (public).
- **English only** (0.12.2, owner's decision). No translations, no
  flutter_localizations / intl. Plain, simple English in the UI.

## Code layout
- UI (`lib/ui/`) talks only to the `TransferEngine` interface
  (`lib/engine/transfer_engine.dart`). The real engine is `IsekaiEngine` in
  `lib/engine/core/engine.dart`; platform glue in
  `lib/engine/platform_engine.dart`; native parts in
  `android/app/src/main/kotlin/` (MainActivity, TransferService, MediaWriter,
  DirectLinks) and the Apple Runner projects. Protocol: docs/PROTOCOL.md.
- Navigation: `lib/ui/shell.dart`. Phone = bottom bar (Nearby, History,
  Devices, Settings). Send and pairing open from Nearby ("Send files") and
  Devices ("Pair with a QR code"); they are not tabs. Desktop (>= 900 px) =
  side rail, and the first screen is the send desk. Back on any other
  screen goes to Nearby.
- Settings: `lib/settings/settings_controller.dart` (shared_preferences),
  schema 5 with step-by-step migrations (4 = 0.12.1 language, dropped in 5).
- Stored files: see docs/ARCHITECTURE.md "Data" (JSON files with
  `schema_version`, atomic writes, migrations; never lose user data).
- Design tokens: `lib/ui/theme/design_tokens.dart`. Theme follows the
  system by default. Touch targets at least 48 px. Text at 200% must fit
  at 320 dp width (tested).
- Tests use `UiEnv` / `IsekaiDropApp(showOnboarding:, animations:,
  readPlatform:)`, never `FLUTTER_TEST` checks. Empty `catch (_) {}` only
  for pure clean-up (test/c6_empty_catch_test.dart).

## Security rules (do not weaken)
- No home-made cryptography: TLS 1.3 from dart:io (BoringSSL), keys with
  basic_utils / pointycastle, SHA-256 from package:crypto.
- Certificates: `notBefore` = now - 2 days (clock skew), 3650 days valid.
- Keep `pair_hello`, `_flushOrClosed` (flush before close) and
  `TCP_NODELAY` on every connection.
- Do NOT raise `kMaxHandshakes` (8) or `kMaxSessions` (32). Pairing limits
  (`kPairHelloWait` 45 s, `kMaxPairHelloWaits` 2, `kPairCooldown` 60 s) and
  blocked devices: docs/PROTOCOL.md.
- Unknown devices can never send; they must pair first. Auto-receive and
  "Always allow this device" only for VERIFIED devices. A text message is
  always asked, never auto-accepted, never logged or stored.
- No file names, device names, IP addresses, keys or text contents in logs
  or Diagnostics. Notifications show no names.
- Android share intake: only `content://` links from other apps.

## Signing, CI and releases
- **Never touch signing.** Android release key since 0.11.1 (GitHub
  secrets `ISEKAI_RELEASE_*`, never committed; docs/RELEASE_SIGNING.md).
  The DEV keystore `android/app/isekai-drop-dev.jks` is only a fallback for
  local/CI builds without the secrets. The signing block of
  `.github/workflows/android.yml` is hash-checked by
  test/ci_workflows_test.dart: do not edit android.yml.
- versionCode = `github.run_number` (`--build-number`); the arm64 APK uses
  `force-version-code-ignoring-abi=true` so it matches the universal APK.
  The app shows it through Flutter's `appBuildNumber` (About screen).
- `.github/workflows/ci.yml` is the one analyze + test job; every platform
  workflow calls it. Workflows have `permissions: {}` at the top, build
  jobs `contents: read`, only `publish` jobs `contents: write`.
- All actions pinned by 40-hex SHA (`# vX.Y.Z` comment); the expected
  table is in test/ci_workflows_test.dart.
- Release `latest-build` (prerelease, "Latest test build (not a real
  release)"): stable asset names replaced by each build
  (`.github/scripts/latest_build.sh`), one line per platform in the
  release text. One concurrency group per platform.
- Windows stays unsigned (never add a Smart App Control bypass); macOS dmg
  is ad-hoc signed, not notarized; iOS signing skipped (owner decision),
  the unsigned .ipa build stays.
- Repo settings (branch protection) are the owner's; never change them.

## Working rules
- Re-read ROADMAP.md and this file before every phase; stop after each
  phase and wait for the owner's "next".
- Failing test first, then the fix; `flutter analyze` and `flutter test`
  must pass (`.tools/check.sh` locally, git-excluded). One commit per
  item, message "<item id>: <short text>".
- Every phase: new docs/AUDIT.md rows (numbering continues), a
  RELEASE_NOTES.md entry and a pubspec version bump.
- Write **NOT TESTED** for anything not tried on a real device. Never call
  a build ready unless a GitHub Actions run produced it.
- Packages: existing ones first; only MIT / BSD / Apache-2.0 (ask before
  anything else, never GPL/AGPL without approval); list every shipped
  package in THIRD_PARTY_NOTICES.md (regenerate from
  `flutter pub deps --no-dev`).
- GitHub token: only from the environment at run time; never in files,
  remotes, logs or memory; search the repo for it at the end of each phase.
- Stop and ask the owner after 5 failed workflow runs in a row, and before
  deleting anything, force-pushing or changing repo settings.
