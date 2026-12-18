# Device test checklist (0.12.2)

For the owner, on real devices: **Phone A** and **Phone B** (Android) and
**PC** (Windows 10/11). Install the newest files from
https://github.com/CAPPY7/isekai-drop/releases/tag/latest-build on all
three and check that Settings > About Isekai Drop shows the same version
and build on each. Same Wi-Fi for all, unless the row says otherwise.
Write PASS or FAIL in the Result column (leave NOT TESTED if skipped) and
anything odd in Notes. If something fails, Settings > Diagnostics > Copy
report and paste it into Notes (it has no file names or device names).

| # | Test | Devices | Steps | Expected | Result (PASS / FAIL / NOT TESTED) | Notes |
|---|---|---|---|---|---|---|
| 1 | Find | A, B, PC | Open the app on all three; stay on Nearby. | Each device sees the other two within about 10 s (if not: Devices > Pair with a QR code > Search this network). | NOT TESTED | |
| 2 | Pair phone-phone | A, B | On A tap B in Nearby. On B check the 16-digit code matches A, tap Accept. | Both list each other under Devices, and in Settings > Trusted devices. | NOT TESTED | |
| 3 | Pair phone-PC with QR | A, PC | On PC open Devices > Pair with a QR code. On A: Devices > Pair with a QR code > scan the QR. Accept on PC. | Paired; shown as Verified on A. | NOT TESTED | |
| 4 | Send 10 MB | A -> B | Nearby > Send files > Pick files (a 10 MB file) > B > Send. Accept on B. | Arrives in Downloads/Isekai Drop on B, same size; History on both says Completed. | NOT TESTED | Time: |
| 5 | Send 1 GB | A -> PC | Nearby > Send files, send a 1 GB file to PC, accept on PC. | Arrives in Downloads\Isekai Drop on PC, same size; speed shown only while moving. | NOT TESTED | Time / speed: |
| 6 | Send a folder | PC -> A | On PC: drop a folder (with sub-folders, about 50 files) or Pick a folder > A. Accept on A. | Same folder structure in Downloads/Isekai Drop on A; all files present. | NOT TESTED | |
| 7 | Pause and resume | A -> B | Start a 1 GB send. Tap Pause on A, wait 1 minute, tap Resume. Then Pause and Resume on B. | Stops while paused, continues afterwards, completes; file is the same size. | NOT TESTED | |
| 8 | Kill the app, then resume | A -> B | Start a 1 GB send. At about 50%, swipe Isekai Drop away on B. Open it again. On A tap Retry (Home > Interrupted sends if A was closed). | Continues from where it stopped (not from 0) and completes; hash check passes. | NOT TESTED | % when killed / where it continued: |
| 9 | Screen off (background) | A -> B | Start a 1 GB send, press Home on A, turn both screens off for 2 minutes. | A notification shows progress (no file or device names); the send keeps going or finishes; Cancel in the notification works on a second try. | NOT TESTED | |
| 10 | Share sheet | A -> B | In Gallery (or Files) select 2 photos > Share > Isekai Drop. | Send screen opens with the 2 photos ("Shared from another app"); sending to B works. | NOT TESTED | |
| 11 | Send a text or link | A -> B | Nearby > Send files > Text, paste a web link, send to B. Accept on B. | B shows the text only after Accept; Copy works; Open link opens the browser only when tapped. History on B says "Text received" (no text). | NOT TESTED | |
| 12 | Revoke | A, B | On B: Settings > Trusted devices > A > Revoke (confirm). Then send a file from A to B. | The send is refused ("not trusted"); nothing arrives on B; pairing again works. | NOT TESTED | |
| 13 | Block | A, B | On B remove A. From A send to B; on B tap "Block this device". Try again from A. | No second question on B; A is told the other device said no. Unblock in Settings > Trusted devices on B, then pairing works again. | NOT TESTED | |
| 14 | Backup and restore | A (or a spare phone) | Make an Android backup (Settings > Google > Backup, or phone-to-phone copy) and restore it (or reinstall the app). Open Isekai Drop. | The app starts without an error. It is a new device: no old pairings or history are restored (backup is off on purpose); pairing with B again works. | NOT TESTED | |
| 15 | Update over the old app | A, PC | Install the newer build over the existing one (no uninstall). | Pairings, history and settings are still there. | NOT TESTED | |

What is not on this page: iPhone/iPad and Mac (no devices; NOT TESTED),
Fast direct speed runs (docs/BENCHMARK_STEPS.md), packet capture.
