import Foundation
import MeshCore

final class HomeViewModel: SessionViewModel {
    var peers: [Peer] { session.peers }
    var notice: String? { session.notice }
    var isInCall: Bool { session.callState != .idle }

    /// People we have history with who are not reachable now.
    var offlineChats: [NodeID] {
        let online = Set(session.peers.map(\.id))
        return Array(Set(session.messages.map(\.chatID)))
            .filter { $0 != ChatMessage.publicChat && !online.contains($0) }
            .sorted()
    }

    var status: String {
        session.neighbourCount == 0
            ? "Searching for nearby iPhones…"
            : "\(session.neighbourCount) direct · \(session.peers.count) reachable"
    }

    func name(_ id: NodeID) -> String { session.name(of: id) }
    func isVerified(_ id: NodeID) -> Bool { session.verified.contains(id) }
    func dismissNotice() { session.notice = nil }

    func route(_ peer: Peer) -> String {
        peer.hops == 0 ? "Direct" : "Via \(peer.hops) relay\(peer.hops == 1 ? "" : "s")"
    }

    func makeChatViewModel(for chatID: String) -> ChatViewModel {
        ChatViewModel(session: session, chatID: chatID)
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(session: session)
    }
}
