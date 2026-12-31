# Security design

This is a student prototype. It uses standard Apple cryptography, but the protocol is
custom and has not had a professional audit. Do not call it "as secure as Signal".

## What protects what

| Goal | How |
|---|---|
| User ID cannot be faked | ID = SHA-256 of the Ed25519 public key (first 128 bits). Every packet is signed. |
| Relays cannot read private messages | X25519 + HKDF-SHA256 + ChaCha20-Poly1305 to the recipient |
| Old traffic stays private | Recipient prekey lives only in memory and rotates every 30 minutes (up to 3 kept) |
| Calls | Random key per call, sent inside an encrypted message; every frame is authenticated |
| Large files | Random key per file, chunked encryption that detects cutting and reordering |
| Replay | Duplicate cache (in memory) + timestamp window |
| Flooding | TTL limit, per-neighbour rate limit, packet size limit |
| Keys on the phone | Keychain, this device only, needs Face ID / Touch ID / passcode |
| History | Encrypted file + iOS Data Protection |
| Impersonation by name | Safety number comparison, then "Verified" shield |

## Why biometrics are not the user ID

iOS never gives an app the face or fingerprint. It only answers "the owner passed".
So biometrics unlock the private key, and the key is the identity.

## What is NOT protected

- **Metadata:** relays and listeners see sender ID, recipient ID, time and size.
- **Presence:** anyone nearby running the protocol sees your nickname and ID. The stable ID can be tracked.
- **Not a Double Ratchet:** someone who captures traffic AND takes the recipient's prekey from memory can read
  messages sent to that prekey.
- **First contact:** until you compare safety numbers, a stranger can use your friend's nickname.
- **Public channel:** readable by everyone.
- **Received attachments:** protected by iOS Data Protection, not by the app's own encryption.
- **Replay after a restart:** the duplicate cache resets on lock, so a public-channel message less than
  10 minutes old can be shown again. Private messages cannot be opened again (new prekey).
- **Direct-link posing:** a modified app that also copies a neighbour's radio name may receive that
  person's calls or large files. It cannot decrypt them.
- **Jamming and dropping:** a hostile relay can drop packets, or create many identities to add noise.
- **Hop count and TTL** are not signed (relays must change them), so hop badges are only informative.
- **A compromised or jailbroken iPhone** is out of scope.

## Before you publish

App Store release needs the export-compliance answers about encryption.
