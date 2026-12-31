import Foundation
import Combine
import LocalAuthentication
import MeshCore

/// Face ID / Touch ID / passcode unlocks the keys. Biometrics are never sent anywhere
/// and are not the user ID (iOS does not give apps the face or fingerprint data).
final class LockViewModel: ObservableObject {
    @Published private(set) var session: MeshSession?
    @Published var displayName = UserDefaults.standard.string(forKey: "meshtalk.name") ?? ""
    @Published var errorText: String?
    @Published private(set) var busy = false

    var canUnlock: Bool { !busy && !displayName.trimmingCharacters(in: .whitespaces).isEmpty }

    func unlock() {
        guard canUnlock else { return }
        busy = true
        errorText = nil
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: "Unlock your MeshTalk keys") { success, error in
            DispatchQueue.main.async {
                self.busy = false
                guard success else {
                    self.errorText = error?.localizedDescription ?? "Unlock failed."
                    return
                }
                self.openSession(context)
            }
        }
    }

    func lock() {
        session?.stop()
        session = nil
    }

    func wipeEverything() {
        lock()
        KeychainService.wipe()
        AttachmentStore.wipe()
        try? FileManager.default.removeItem(at: MeshSession.historyURL)
        UserDefaults.standard.removeObject(forKey: "meshtalk.name")
        UserDefaults.standard.removeObject(forKey: "meshtalk.peerID")
        displayName = ""
    }

    private func openSession(_ context: LAContext) {
        do {
            let identity = try Identity(rawKey: KeychainService.loadOrCreate(account: "identity", context: context))
            let storageKey = try KeychainService.loadOrCreate(account: "storage", context: context)
            let name = String(displayName.trimmingCharacters(in: .whitespaces).prefix(Limits.maxNameLength))
            UserDefaults.standard.set(name, forKey: "meshtalk.name")
            let session = MeshSession(identity: identity, storageKey: storageKey, displayName: name)
            session.start()
            self.session = session
        } catch {
            errorText = error.localizedDescription
        }
    }
}
