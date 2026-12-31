import Foundation

public struct Peer: Identifiable, Equatable {
    public let id: NodeID
    public let publicKey: Data
    public var name: String
    public var prekey: Data
    public var hops: Int              // 0 = direct neighbour
    public var link: String?          // set only for direct neighbours
    public var lastSeen: Date
    var announcedAt: UInt64

    public var isDirect: Bool { link != nil }
}

public struct IncomingMessage {
    public let id: UUID
    public let senderID: NodeID
    public let content: DirectContent
    public let isBroadcast: Bool
    public let hops: Int
    public let date: Date
}

public struct IncomingMedia {
    public let senderID: NodeID
    public let payload: Data
}

public enum NodeError: Error { case unknownPeer, tooLarge, noLinks }

/// One phone in the mesh. All methods must be called on the same thread (the main thread in the app).
public final class MeshNode {
    static let peerTimeout: TimeInterval = 35

    public let identity: Identity
    public var displayName: String
    public private(set) var peers: [NodeID: Peer] = [:]
    public var stats: RelayStats { router.stats }

    public var onPeersChanged: (() -> Void)?
    public var onMessage: ((IncomingMessage) -> Void)?
    public var onDelivered: ((UUID, Int) -> Void)?
    public var onMedia: ((IncomingMedia) -> Void)?

    private weak var transport: MeshTransport?
    private let router: MeshRouter
    private let prekeys: PrekeyRing
    private let clock: () -> Date
    private var awaitingAck: [UUID: NodeID] = [:]

    public init(identity: Identity, displayName: String, transport: MeshTransport,
                clock: @escaping () -> Date = Date.init) {
        self.identity = identity
        self.displayName = displayName
        self.transport = transport
        self.clock = clock
        self.router = MeshRouter(nodeID: identity.nodeID)
        self.prekeys = PrekeyRing(now: clock())
    }

    // MARK: - Presence

    /// Call every ~10 seconds, and whenever a new neighbour connects.
    public func announce() {
        let now = clock()
        let body = Announce(name: String(displayName.prefix(Limits.maxNameLength)),
                            prekey: prekeys.currentPublicKey(now: now),
                            via: transport?.localName ?? "")
        guard let data = try? JSONEncoder().encode(body) else { return }
        _ = try? originate(.announce, to: nil, payload: data, reliable: true)
    }

    public func expirePeers() {
        let now = clock()
        let stale = peers.values.filter { now.timeIntervalSince($0.lastSeen) > Self.peerTimeout }
        guard !stale.isEmpty else { return }
        stale.forEach { peers.removeValue(forKey: $0.id) }
        onPeersChanged?()
    }

    public func linksChanged() {
        let live = Set(transport?.links ?? [])
        for (id, peer) in peers where peer.link.map({ !live.contains($0) }) ?? false {
            peers[id]?.link = nil
        }
        announce()
        onPeersChanged?()
    }

    // MARK: - Sending

    @discardableResult
    public func send(_ content: DirectContent, to target: NodeID, id: UUID = UUID()) throws -> UUID {
        guard let peer = peers[target] else { throw NodeError.unknownPeer }
        switch content {
        case .text(let text) where text.utf8.count > Limits.maxTextBytes: throw NodeError.tooLarge
        case .attachment(let a) where a.data.count > Limits.maxInlineAttachment: throw NodeError.tooLarge
        default: break
        }
        let plaintext = try Wire.encode(content)
        let context = Self.context(id: id, from: identity.nodeID, to: target)
        let sealed = try Sealer.seal(plaintext, to: peer.prekey, context: context)
        awaitingAck[id] = target
        try originate(.direct, to: target, payload: Wire.encode(sealed), id: id, reliable: true)
        return id
    }

    @discardableResult
    public func broadcast(text: String, id: UUID = UUID()) throws -> UUID {
        guard text.utf8.count <= Limits.maxTextBytes else { throw NodeError.tooLarge }
        try originate(.broadcast, to: nil, payload: Data(text.utf8), id: id, reliable: true)
        return id
    }

    /// Live media: fast and unreliable. The payload must already be encrypted.
    public func sendMedia(_ payload: Data, to target: NodeID) throws {
        try originate(.media, to: target, payload: payload, reliable: false)
    }

    private func originate(_ type: PacketType, to target: NodeID?, payload: Data,
                           id: UUID = UUID(), reliable: Bool) throws {
        let envelope = try MeshEnvelope(id: id, from: identity, to: target, type: type,
                                        payload: payload, now: clock())
        let data = try envelope.encoded()
        guard data.count <= MeshEnvelope.maxWireSize else { throw NodeError.tooLarge }
        router.markSent(envelope, now: clock())
        guard let transport, !transport.links.isEmpty else { throw NodeError.noLinks }
        // Shortcut: if the target is a neighbour, send only to them.
        let links: [String]
        if let target, let direct = peers[target]?.link, transport.links.contains(direct), type == .media {
            links = [direct]
        } else {
            links = transport.links
        }
        guard transport.send(data, to: links, reliable: reliable) else { throw NodeError.noLinks }
    }

    // MARK: - Receiving

    public func receive(_ data: Data, fromLink link: String) {
        let decision = router.process(data, fromLink: link, now: clock())

        if let forward = decision.forward, let transport {
            let others = transport.links.filter { $0 != link }   // never send back where it came from
            if !others.isEmpty, let bytes = try? forward.encoded() {
                _ = transport.send(bytes, to: others, reliable: forward.type != .media)
            }
        }
        if let envelope = decision.deliver {
            handle(envelope, fromLink: link)
        }
    }

    private func handle(_ envelope: MeshEnvelope, fromLink link: String) {
        let hops = Int(envelope.hopCount)
        switch envelope.type {
        case .announce:
            guard let body = try? JSONDecoder().decode(Announce.self, from: envelope.payload),
                  body.prekey.count == 32,
                  peers[envelope.senderID] != nil || peers.count < Limits.maxPeers else { return }
            let old = peers[envelope.senderID]
            guard envelope.timestamp >= old?.announcedAt ?? 0 else { return }   // ignore replayed old prekeys
            // A relayed copy may overtake the direct one: keep a live direct link.
            let directLink = hops == 0 && body.via == link ? link : old?.link
            peers[envelope.senderID] = Peer(
                id: envelope.senderID, publicKey: envelope.senderKey,
                name: String(body.name.prefix(Limits.maxNameLength)), prekey: body.prekey,
                hops: directLink == nil ? hops : 0, link: directLink, lastSeen: clock(),
                announcedAt: envelope.timestamp)
            // A newcomer needs our keys too; don't wait for the next timer.
            // Only for neighbours, so a flood of fake identities is not amplified.
            if old == nil && hops == 0 { announce() }
            onPeersChanged?()

        case .broadcast:
            guard envelope.targetID == nil, envelope.payload.count <= Limits.maxTextBytes,
                  let text = String(data: envelope.payload, encoding: .utf8) else { return }
            onMessage?(IncomingMessage(id: envelope.id, senderID: envelope.senderID, content: .text(text),
                                       isBroadcast: true, hops: hops, date: envelope.date))

        case .direct:
            guard envelope.targetID == identity.nodeID,
                  let sealed = try? Wire.decode(SealedPayload.self, from: envelope.payload),
                  let plain = try? prekeys.open(sealed, context: Self.context(
                      id: envelope.id, from: envelope.senderID, to: identity.nodeID)),
                  let content = try? Wire.decode(DirectContent.self, from: plain) else { return }
            onMessage?(IncomingMessage(id: envelope.id, senderID: envelope.senderID, content: content,
                                       isBroadcast: false, hops: hops, date: envelope.date))
            if let ack = try? JSONEncoder().encode(Ack(messageID: envelope.id, hops: envelope.hopCount)) {
                _ = try? originate(.ack, to: envelope.senderID, payload: ack, reliable: true)
            }

        case .ack:
            // Only the real recipient may confirm delivery.
            guard envelope.targetID == identity.nodeID,
                  let ack = try? JSONDecoder().decode(Ack.self, from: envelope.payload),
                  awaitingAck[ack.messageID] == envelope.senderID else { return }
            awaitingAck.removeValue(forKey: ack.messageID)
            onDelivered?(ack.messageID, Int(ack.hops))

        case .media:
            guard envelope.targetID == identity.nodeID else { return }
            onMedia?(IncomingMedia(senderID: envelope.senderID, payload: envelope.payload))
        }
    }

    static func context(id: UUID, from: NodeID, to: NodeID) -> Data {
        Data("meshtalk-direct-v1|\(id.uuidString)|\(from)|\(to)".utf8)
    }
}
