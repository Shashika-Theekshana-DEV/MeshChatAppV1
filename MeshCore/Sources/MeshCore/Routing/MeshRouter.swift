import Foundation

public struct RelayStats: Equatable {
    public var received = 0
    public var delivered = 0
    public var relayed = 0
    public var duplicates = 0
    public var rejected = 0      // bad signature, stale, malformed
    public var rateLimited = 0
    public init() {}
}

/// Decides what happens to every incoming packet: deliver, relay, or drop.
/// Pure logic with no networking, so it can be fully unit tested.
public final class MeshRouter {
    public struct Decision {
        public var deliver: MeshEnvelope?
        public var forward: MeshEnvelope?
    }

    static let chatWindow: TimeInterval = 10 * 60   // allowed clock difference / message age
    static let mediaWindow: TimeInterval = 30

    public let nodeID: NodeID
    public private(set) var stats = RelayStats()
    private var limiter: RateLimiter
    private let chatSeen = DedupCache(capacity: 50_000, lifetime: 2 * chatWindow)
    private let mediaSeen = DedupCache(capacity: 20_000, lifetime: 2 * mediaWindow)

    public init(nodeID: NodeID, limiter: RateLimiter = RateLimiter()) {
        self.nodeID = nodeID
        self.limiter = limiter
    }

    /// Call for packets this phone creates, so echoes are ignored.
    public func markSent(_ envelope: MeshEnvelope, now: Date) {
        _ = cache(for: envelope).insert(key(for: envelope), now: now)
    }

    public func process(_ data: Data, fromLink link: String, now: Date) -> Decision {
        stats.received += 1
        guard limiter.allow(link: link, bytes: data.count, now: now) else {
            stats.rateLimited += 1
            return Decision()
        }
        guard var envelope = MeshEnvelope.decode(data), isFresh(envelope, now: now) else {
            stats.rejected += 1
            return Decision()
        }
        // Verify BEFORE remembering the ID, otherwise a forged packet could block the real one.
        guard envelope.isAuthentic else {
            stats.rejected += 1
            return Decision()
        }
        guard envelope.senderID != nodeID, cache(for: envelope).insert(key(for: envelope), now: now) else {
            stats.duplicates += 1
            return Decision()
        }

        envelope.ttl = min(envelope.ttl, MeshEnvelope.maxTTL)
        var decision = Decision()
        if envelope.targetID == nil || envelope.targetID == nodeID {
            decision.deliver = envelope
            stats.delivered += 1
        }
        if envelope.targetID != nodeID && envelope.ttl > 1 && envelope.hopCount < MeshEnvelope.maxTTL {
            var copy = envelope
            copy.ttl -= 1
            copy.hopCount += 1
            decision.forward = copy
            stats.relayed += 1
        }
        return decision
    }

    private func isFresh(_ envelope: MeshEnvelope, now: Date) -> Bool {
        let window = envelope.type == .media ? Self.mediaWindow : Self.chatWindow
        return abs(now.timeIntervalSince(envelope.date)) <= window
    }

    private func cache(for envelope: MeshEnvelope) -> DedupCache {
        envelope.type == .media ? mediaSeen : chatSeen
    }

    private func key(for envelope: MeshEnvelope) -> String {
        envelope.senderID + envelope.id.uuidString
    }
}
