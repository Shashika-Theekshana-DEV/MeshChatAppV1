import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum PacketType: UInt8, Codable {
    case announce = 1     // "I am here": name + prekey
    case broadcast = 2    // public channel, signed but readable by everyone
    case direct = 3       // end-to-end encrypted message or call signal
    case ack = 4          // delivery receipt
    case media = 5        // live call audio/video
}

/// The packet that travels across the mesh.
public struct MeshEnvelope: Codable {
    public static let version: UInt8 = 1
    public static let maxTTL: UInt8 = 7
    public static let maxWireSize = 400 * 1024

    public let version: UInt8
    public let id: UUID
    public let senderID: NodeID
    public let senderKey: Data
    public let targetID: NodeID?
    public let timestamp: UInt64          // milliseconds since 1970
    public let type: PacketType
    public let payload: Data
    public var signature: Data
    // Changed by relays, therefore NOT signed. Never use them for security decisions.
    public var ttl: UInt8
    public var hopCount: UInt8

    public init(id: UUID = UUID(), from identity: Identity, to targetID: NodeID?, type: PacketType,
                payload: Data, ttl: UInt8 = MeshEnvelope.maxTTL, now: Date = Date()) throws {
        self.version = MeshEnvelope.version
        self.id = id
        self.senderID = identity.nodeID
        self.senderKey = identity.publicKey
        self.targetID = targetID
        self.timestamp = UInt64(max(0, now.timeIntervalSince1970 * 1000))
        self.type = type
        self.payload = payload
        self.ttl = min(ttl, MeshEnvelope.maxTTL)
        self.hopCount = 0
        self.signature = Data()
        self.signature = try identity.signingKey.signature(for: signedBytes())
    }

    /// Length-prefixed encoding: two different packets can never produce the same bytes.
    func signedBytes() -> Data {
        var out = Data("meshtalk-envelope-v1".utf8)
        func add(_ field: Data) {
            withUnsafeBytes(of: UInt32(field.count).bigEndian) { out.append(contentsOf: $0) }
            out.append(field)
        }
        add(Data([version, type.rawValue]))
        add(Data(id.uuidString.utf8))
        add(Data(senderID.utf8))
        add(senderKey)
        add(Data((targetID ?? "").utf8))
        withUnsafeBytes(of: timestamp.bigEndian) { add(Data($0)) }
        add(payload)
        return out
    }

    public var isAuthentic: Bool {
        guard version == MeshEnvelope.version,
              senderID == Identity.nodeID(for: senderKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: senderKey) else { return false }
        return key.isValidSignature(signature, for: signedBytes())
    }

    public var date: Date { Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000) }

    public func encoded() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) -> MeshEnvelope? {
        guard data.count <= maxWireSize else { return nil }
        return try? PropertyListDecoder().decode(MeshEnvelope.self, from: data)
    }
}
