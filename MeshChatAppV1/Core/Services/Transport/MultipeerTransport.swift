import Foundation
import MultipeerConnectivity
import MeshCore

protocol MultipeerTransportDelegate: AnyObject {
    func transportLinksChanged()
    func transportDidReceive(_ data: Data, from link: String)
    func transportDidReceiveFile(named name: String, at url: URL, from link: String)
    func transportProblem(_ message: String)
}

/// The only file that knows about MultipeerConnectivity.
/// All delegate callbacks are moved to the main thread.
final class MultipeerTransport: NSObject, MeshTransport {
    static let serviceType = "meshtalk-v1"      // must match NSBonjourServices in Info.plist
    private static let peerIDKey = "meshtalk.peerID"
    private let targetNeighbours = 5            // we stop inviting here...
    private let maxNeighbours = 7               // ...and stop accepting here (MCSession allows 8 phones)

    weak var delegate: MultipeerTransportDelegate?

    private let myPeerID = MultipeerTransport.loadPeerID()
    private var session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    private var discovered: Set<MCPeerID> = []
    private var pending: [MCPeerID: Date] = [:]
    private var retryTimer: Timer?
    private var running = false

    override init() {
        session = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: nil,
                                               serviceType: Self.serviceType)
        browser = MCNearbyServiceBrowser(peer: myPeerID, serviceType: Self.serviceType)
        super.init()
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
    }

    var localName: String { myPeerID.displayName }
    var links: [String] { session.connectedPeers.map(\.displayName) }

    func start() {
        running = true
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            self?.inviteMissingPeers()
        }
    }

    func stop() {
        running = false
        retryTimer?.invalidate()
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
        discovered = []
        pending = [:]
    }

    func send(_ data: Data, to links: [String], reliable: Bool) -> Bool {
        let peers = session.connectedPeers.filter { links.contains($0.displayName) }
        guard !peers.isEmpty else { return false }
        do {
            try session.send(data, toPeers: peers, with: reliable ? .reliable : .unreliable)
            return true
        } catch {
            return false
        }
    }

    func sendFile(at url: URL, named name: String, to link: String,
                  completion: @escaping (Error?) -> Void) -> Progress? {
        guard let peer = session.connectedPeers.first(where: { $0.displayName == link }) else { return nil }
        return session.sendResource(at: url, withName: name, toPeer: peer) { error in
            DispatchQueue.main.async { completion(error) }
        }
    }

    /// A random name, not the iPhone's name ("Shashika's iPhone" would leak identity).
    private static func loadPeerID() -> MCPeerID {
        if let data = UserDefaults.standard.data(forKey: peerIDKey),
           let saved = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: data) {
            return saved
        }
        let peerID = MCPeerID(displayName: String(UUID().uuidString.prefix(18)))
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: peerID, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: peerIDKey)
        }
        return peerID
    }

    /// Only the phone with the smaller name invites, which prevents duplicate invite loops.
    private func invite(_ peer: MCPeerID) {
        let recentlyInvited = pending[peer].map { Date().timeIntervalSince($0) < 12 } ?? false
        guard running,
              myPeerID.displayName < peer.displayName,
              session.connectedPeers.count < targetNeighbours,
              !session.connectedPeers.contains(peer),
              !recentlyInvited else { return }
        pending[peer] = Date()
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 10)
    }

    private func inviteMissingPeers() {
        discovered.forEach(invite)
    }
}

// MARK: - MCSessionDelegate
extension MultipeerTransport: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            if state != .connecting { self.pending.removeValue(forKey: peerID) }
            self.delegate?.transportLinksChanged()
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        DispatchQueue.main.async { self.delegate?.transportDidReceive(data, from: peerID.displayName) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String,
                 fromPeer peerID: MCPeerID) {
        stream.close()   // streams are not used; media travels as encrypted packets
    }

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, with progress: Progress) {
        if progress.totalUnitCount > Int64(Limits.maxDirectFile + 1_000_000) { progress.cancel() }
    }

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {
        guard error == nil, let localURL, UUID(uuidString: resourceName) != nil else { return }
        // Must be moved before this method returns, or iOS deletes it.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("in-" + UUID().uuidString)
        guard (try? FileManager.default.moveItem(at: localURL, to: kept)) != nil else { return }
        DispatchQueue.main.async {
            self.delegate?.transportDidReceiveFile(named: resourceName, at: kept, from: peerID.displayName)
        }
    }
}

// MARK: - Advertiser and browser
extension MultipeerTransport: MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // Joining the radio network grants no trust: every packet is verified by signature.
        DispatchQueue.main.async {
            let accept = self.running && self.session.connectedPeers.count < self.maxNeighbours
            invitationHandler(accept, accept ? self.session : nil)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID,
                 withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async {
            self.discovered.insert(peerID)
            self.invite(peerID)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async {
            self.discovered.remove(peerID)
            self.pending.removeValue(forKey: peerID)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        DispatchQueue.main.async {
            self.delegate?.transportProblem("Cannot advertise. Check Local Network permission in Settings.")
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        DispatchQueue.main.async {
            self.delegate?.transportProblem("Cannot search. Check Local Network permission in Settings.")
        }
    }
}
