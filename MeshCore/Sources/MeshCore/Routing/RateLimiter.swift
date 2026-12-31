import Foundation

/// Token bucket per neighbour, so one noisy or hostile phone cannot flood the mesh.
public struct RateLimiter {
    private struct Bucket { var packets: Double; var bytes: Double; var last: Date }
    private var buckets: [String: Bucket] = [:]
    let packetBurst: Double, packetRate: Double, byteBurst: Double, byteRate: Double

    public init(packetBurst: Double = 400, packetRate: Double = 200,
                byteBurst: Double = 4_000_000, byteRate: Double = 1_000_000) {
        self.packetBurst = packetBurst; self.packetRate = packetRate
        self.byteBurst = byteBurst; self.byteRate = byteRate
    }

    public mutating func allow(link: String, bytes: Int, now: Date) -> Bool {
        var b = buckets[link] ?? Bucket(packets: packetBurst, bytes: byteBurst, last: now)
        let elapsed = max(0, now.timeIntervalSince(b.last))
        b.packets = min(packetBurst, b.packets + elapsed * packetRate)
        b.bytes = min(byteBurst, b.bytes + elapsed * byteRate)
        b.last = now
        let ok = b.packets >= 1 && b.bytes >= Double(bytes)
        if ok { b.packets -= 1; b.bytes -= Double(bytes) }
        buckets[link] = b
        return ok
    }
}
