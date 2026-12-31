import Foundation
import UIKit
import MeshCore

final class CallViewModel: SessionViewModel {
    var name: String { session.call.map { session.name(of: $0.peerID) } ?? "" }
    var identityLine: String {
        guard let id = session.call?.peerID else { return "" }
        return "ID \(id.prefix(8)) · \(session.verified.contains(id) ? "Verified ✓" : "NOT verified")"
    }
    var isVideo: Bool { session.call?.video ?? false }
    var isIncomingRinging: Bool { session.callState == .ringing && session.call?.outgoing == false }
    var isMuted: Bool { session.isMuted }
    var localVideo: UIImage? { session.localVideo }
    var remoteVideo: UIImage? { session.remoteVideo }

    var status: String {
        switch session.callState {
        case .idle, .ended: return "Call ended"
        case .ringing: return isIncomingRinging ? "Incoming \(isVideo ? "video" : "voice") call" : "Ringing…"
        case .connecting: return "Connecting…"
        case .inCall: return "End-to-end encrypted"
        }
    }

    func accept() { session.acceptCall() }
    func hangUp() { session.hangUp() }
    func toggleMute() { session.toggleMute() }
}
