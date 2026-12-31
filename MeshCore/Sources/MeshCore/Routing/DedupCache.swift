import Foundation

/// Remembers recently seen packet IDs (bounded in time and size).
public final class DedupCache {
    private var seen: [String: Date] = [:]
    private var order: [String] = []
    private var head = 0
    private let capacity: Int
    private let lifetime: TimeInterval

    public init(capacity: Int, lifetime: TimeInterval) {
        self.capacity = capacity
        self.lifetime = lifetime
    }

    public var count: Int { seen.count }

    /// Returns false if the key was already seen.
    public func insert(_ key: String, now: Date) -> Bool {
        while head < order.count, let date = seen[order[head]],
              seen.count >= capacity || now.timeIntervalSince(date) > lifetime {
            seen.removeValue(forKey: order[head])
            head += 1
        }
        if head > 1024 && head * 2 > order.count {
            order.removeFirst(head)
            head = 0
        }
        guard seen[key] == nil else { return false }
        seen[key] = now
        order.append(key)
        return true
    }
}
