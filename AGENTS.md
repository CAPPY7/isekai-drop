# Notes for the builder

Scope: ONLY this repo (/workspace/isekai-drop). Before every phase re-read
ROADMAP.md and this file, then work one item at a time and stop after the
phase until the owner says "next".

Read these:
- **DECISIONS.md** - the rules that stay true (layout, security limits,
  signing/CI, licences, token, testing). Follow them.
- **CHANGELOG.md** - builder notes per phase (history, oldest first).
- ROADMAP.md - what is done and what is next.
- docs/AUDIT.md - every problem found, with evidence and the fix.
- docs/PROTOCOL.md, docs/ARCHITECTURE.md, PRIVACY.md - how it works.
- docs/DEVICE_TEST_CHECKLIST.md - what the owner tests on real devices.

The five rules most often needed:
1. Failing test first; `flutter analyze` + `flutter test` must pass.
2. Never touch signing or `.github/workflows/android.yml`.
3. No names, IPs, keys or text contents in logs or Diagnostics.
4. Only MIT / BSD / Apache-2.0 packages, listed in THIRD_PARTY_NOTICES.md.
5. Say NOT TESTED for anything not tried on a real device.
