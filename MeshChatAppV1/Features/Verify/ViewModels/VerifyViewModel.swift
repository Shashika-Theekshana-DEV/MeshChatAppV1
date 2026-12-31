import Foundation
import MeshCore

final class VerifyViewModel: SessionViewModel {
    let peerID: NodeID

    init(session: MeshSession, peerID: NodeID) {
        self.peerID = peerID
        super.init(session: session)
    }

    var safetyNumber: String? {
        guard let peer = session.peers.first(where: { $0.id == peerID }) else { return nil }
        return Identity.safetyNumber(session.myPublicKey, peer.publicKey)
    }

    var isVerified: Bool {
        get { session.verified.contains(peerID) }
        set { session.setVerified(peerID, newValue) }
    }
}
