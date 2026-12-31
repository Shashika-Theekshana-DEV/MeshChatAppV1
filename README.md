# MeshTalk (MeshChatAppV1)

Offline, multi-hop, end-to-end encrypted chat for iPhone. SwiftUI + MVVM, Apple frameworks only.

## Folder structure

```
MeshTalk/
├── MeshCore/                          Swift package: Model layer, no UI, unit tested
│   ├── Package.swift
│   ├── Sources/MeshCore/
│   │   ├── Crypto/
│   │   │   ├── Identity.swift         user ID, signing key, safety number
│   │   │   ├── SealedBox.swift        end-to-end encryption, rotating prekeys
│   │   │   └── FileCrypto.swift       chunked file encryption, safe file names
│   │   ├── Protocol/
│   │   │   ├── MeshEnvelope.swift     signed packet (id, sender, target, ttl, hops...)
│   │   │   └── Payloads.swift         message types and size limits
│   │   ├── Routing/
│   │   │   ├── MeshRouter.swift       verify, deduplicate, deliver or relay
│   │   │   ├── DedupCache.swift
│   │   │   └── RateLimiter.swift
│   │   ├── Node/
│   │   │   ├── MeshNode.swift         presence, send, receive, receipts
│   │   │   └── MeshTransport.swift    radio interface
│   │   ├── Call/
│   │   │   ├── CallStateMachine.swift idle → ringing → connecting → inCall → ended
│   │   │   └── CallController.swift   call signalling and media encryption
│   │   └── Storage/
│   │       └── EncryptedStore.swift   encrypted history on disk
│   └── Tests/MeshCoreTests/
│       ├── Support.swift              simulated multi-phone network
│       └── MeshTests.swift            22 tests
├── MeshChatAppV1/                     iOS app target
│   ├── App/MeshChatAppV1App.swift
│   ├── Views/                         View layer
│   │   ├── RootView.swift   LockView.swift   HomeView.swift   ChatView.swift
│   │   ├── MessageBubble.swift   CallView.swift   VerifyView.swift   SettingsView.swift
│   ├── ViewModels/                    ViewModel layer
│   │   ├── SessionViewModel.swift   LockViewModel.swift   HomeViewModel.swift
│   │   ├── ChatViewModel.swift   CallViewModel.swift   SettingsViewModel.swift
│   ├── Services/                      iPhone hardware and system
│   │   ├── MeshSession.swift          joins the core to the services
│   │   ├── MultipeerTransport.swift   MultipeerConnectivity
│   │   ├── KeychainService.swift      Face ID protected keys
│   │   ├── AttachmentStore.swift      files and photo compression
│   │   ├── AudioCallService.swift     microphone and speaker
│   │   ├── VideoCallService.swift     camera
│   │   └── VoiceNoteService.swift
│   └── Info.plist
├── docs/SECURITY.md
├── docs/TESTING.md
└── .github/workflows/test.yml
```

## Setup in Xcode

1. Commit your current project first, so you can go back.
2. Copy the `MeshCore` folder next to your `.xcodeproj`.
3. Xcode: File > Add Package Dependencies > Add Local > choose `MeshCore`. Add the `MeshCore` library to the app target.
4. Delete `ContentView.swift`, `MeshManager.swift` and the old `MeshChatAppV1App.swift`.
5. Drag `App`, `Views`, `ViewModels` and `Services` into the yellow/blue `MeshChatAppV1` folder in Xcode.
6. Replace your `Info.plist` with the one here (same location). The Bonjour names changed, so the old file will not work.
7. Target > Build Settings:
   - iOS Deployment Target: **17.0** or later
   - Swift Language Version: **Swift 5**
   - Default Actor Isolation: **nonisolated** (new Xcode projects default to MainActor; this code expects nonisolated)
8. Signing & Capabilities: choose your Team. No extra capability is needed.
9. Run on real iPhones. Each needs a passcode. Allow Local Network, Bluetooth, Microphone and Camera.

The simulator cannot prove radio behaviour.

## Run the tests

    swift test --package-path MeshCore

## Features

| Feature | Direct | Through relays |
|---|---|---|
| Private text + delivery receipt | yes | yes (up to 7 links) |
| Photo (auto-compressed), voice note, small file ≤ 256 KB | yes | yes |
| Large file ≤ 100 MB | yes | no |
| Voice call | yes | experimental |
| Video call (about 320 px, 10 fps) | yes | no |
| Public channel (signed, not private) | yes | yes |

## Known limits

- Works while the app is open. iOS suspends this radio networking in the background, and the app locks itself.
- No store-and-forward: both people must be reachable at that moment.
- One iPhone holds at most 8 in a MultipeerConnectivity session (this app keeps about 5 to 7 neighbours). Larger groups depend on relaying, and have not been load tested on real phones.
- Phone clocks must agree within 10 minutes (30 seconds for calls). Keep "Set Automatically" on.
