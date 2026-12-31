import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// A user's ID is the hash of their public signing key, so nobody can claim
/// another person's ID without also having that person's private key.
public typealias NodeID = String

public struct Identity {
    public let signingKey: Curve25519.Signing.PrivateKey
    public let publicKey: Data
    public let nodeID: NodeID

    public init(signingKey: Curve25519.Signing.PrivateKey = .init()) {
        self.signingKey = signingKey
        self.publicKey = signingKey.publicKey.rawRepresentation
        self.nodeID = Identity.nodeID(for: publicKey)
    }

    public init(rawKey: Data) throws {
        self.init(signingKey: try Curve25519.Signing.PrivateKey(rawRepresentation: rawKey))
    }

    public static func nodeID(for publicKey: Data) -> NodeID {
        SHA256.hash(data: publicKey).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Both phones compute the same digits. Two users compare them face to face
    /// to be sure nobody is pretending to be their friend (like Signal safety numbers).
    public static func safetyNumber(_ a: Data, _ b: Data) -> String {
        let ordered = a.lexicographicallyPrecedes(b) ? a + b : b + a
        let digest = Array(SHA256.hash(data: ordered))
        return stride(from: 0, to: 30, by: 5).map { i in
            let value = digest[i..<i + 5].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            return String(format: "%05llu", value % 100_000)
        }.joined(separator: " ")
    }
}
