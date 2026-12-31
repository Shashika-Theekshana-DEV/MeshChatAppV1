# Test plan

## 1. Automated (no phones)
`swift test --package-path MeshCore` covers routing through a relay, loops, a 14-phone ring,
TTL, forged and replayed packets, floods, encryption, call signalling and encrypted storage.
GitHub Actions runs the same on every push.

## 2. Real devices
Record iOS version, iPhone model, distance, and pass/fail for each row.
Tip: to force a relay, A and C must be out of radio range of each other (walls or about 50+ m).
Check that C shows "Via 1 relay" on A before testing. MultipeerConnectivity may also use
shared Wi-Fi, so turn off joined networks (leave Wi-Fi and Bluetooth on).

| # | Steps | Expected |
|---|---|---|
| D1 | A, B open the app side by side | Each sees the other as Direct within about 15 s |
| D2 | A → B text | ✓✓ and "direct" |
| D3 | Line A — B — C; A → C text | C receives, A shows ✓✓, "1 hop relay"; B shows no message |
| D4 | On B open Settings | "Relayed for others" increases |
| D5 | Close app on B | A marks C unreachable within about 35 s |
| D6 | Reopen B | Route returns without any tap |
| D7 | A → C photo and 20 s voice note | Both arrive through B |
| D8 | A → B 20 MB file | Arrives and opens |
| D9 | A → C 20 MB file | Clear "needs a direct connection" notice |
| D10 | Voice call A ↔ B, then A ↔ C | Direct is clear; record delay and dropouts for relayed |
| D11 | Video call A ↔ B, 10 min | Record battery, temperature, frame rate |
| D12 | Delete and reinstall on A | Same user ID (Keychain normally survives reinstall) |
| D13 | 5+ phones in a crowded Wi-Fi area | Record connect time and lost messages |

## 3. Security tests
| # | Attack | How | Expected |
|---|---|---|---|
| S1 | Relay reads message | Breakpoint in `MeshNode.receive` on B, inspect bytes | No plaintext |
| S2 | Tampering | unit test `testTamperedPacketIsDropped` | Dropped |
| S3 | Fake ID | unit test `testCannotClaimAnotherUsersID` | Dropped |
| S4 | Replay | unit test `testReplayAndStalePacketsAreDropped` | Dropped |
| S5 | Flood | Add a debug loop on one phone sending junk | "Rate limited" rises, app stays usable |
| S6 | Stolen unlocked-then-backgrounded phone | Press Home, reopen | Lock screen |
| S7 | Read files from backup/container | Xcode > Devices > Download Container, open `history.bin` | Unreadable |
| S8 | Same nickname as a friend | Third phone copies the name | Different ID, no shield |
| S9 | Path traversal file name | unit test `testFileNamesAreSanitised` | Name cleaned |

## 4. Profiling (Instruments)
Allocations + Leaks (10 min chat and call), Time Profiler (on the relay during a call),
Energy Log / Xcode energy gauge (30 min idle and 10 min video), Hangs (sending a 100 MB file).
Write the numbers in your report.

## 5. Workflow
GitHub Flow: one branch per feature, pull request, tests must pass, then merge. Tag each demo build.
