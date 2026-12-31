import SwiftUI
import MeshCore

struct VerifyView: View {
    @ObservedObject var session: MeshSession
    let peerID: NodeID

    var body: some View {
        List {
            if let peer = session.peers.first(where: { $0.id == peerID }) {
                Section("Safety number") {
                    Text(Identity.safetyNumber(session.myPublicKey, peer.publicKey))
                        .font(.title2.monospaced())
                }
                Section {
                    Text("Meet face to face. If both phones show the same number, turn this on.")
                    Toggle("Verified", isOn: Binding(
                        get: { session.verified.contains(peerID) },
                        set: { session.setVerified(peerID, $0) }))
                }
            } else {
                Text("This person must be in range to show the safety number.")
            }
            Section("User ID") { Text(peerID).font(.footnote.monospaced()).textSelection(.enabled) }
        }
        .navigationTitle("Verify")
    }
}
