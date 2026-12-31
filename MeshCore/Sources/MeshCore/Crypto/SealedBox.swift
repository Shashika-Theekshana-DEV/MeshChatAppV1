import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// End-to-end encryption for one recipient. Relay phones only see ciphertext.
///
/// Each message uses a new sender key (ephemeral X25519) and the recipient's
/// short-lived "prekey", which exists only in memory. After the recipient restarts
/// the app or the prekey rotates out, recorded traffic can no longer be decrypted.
public struct SealedPayload: Codable {
    public let ephemeralKey: Data
    public let prekey: Data
    public let box: Data
}

public enum SealedBoxError: Error { case unknownPrekey }

public enum Sealer {
    public static func seal(_ plaintext: Data, to prekey: Data, context: Data) throws -> SealedPayload {
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: prekey)
        let ephemeralPublic = ephemeral.publicKey.rawRepresentation
        let key = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
            .hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeralPublic + prekey,
                                     sharedInfo: context, outputByteCount: 32)
        let box = try ChaChaPoly.seal(plaintext, using: key, authenticating: context)
        return SealedPayload(ephemeralKey: ephemeralPublic, prekey: prekey, box: box.combined)
    }

    public static func open(_ payload: SealedPayload, with privateKey: Curve25519.KeyAgreement.PrivateKey,
                            context: Data) throws -> Data {
        let ephemeral = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: payload.ephemeralKey)
        let key = try privateKey.sharedSecretFromKeyAgreement(with: ephemeral)
            .hkdfDerivedSymmetricKey(using: SHA256.self, salt: payload.ephemeralKey + payload.prekey,
                                     sharedInfo: context, outputByteCount: 32)
        return try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: payload.box), using: key, authenticating: context)
    }
}

/// Holds the current prekey and a few older ones, so messages in flight still open.
public final class PrekeyRing {
    private var keys: [(key: Curve25519.KeyAgreement.PrivateKey, created: Date)]
    private let lifetime: TimeInterval
    private let keep = 3

    public init(now: Date = Date(), lifetime: TimeInterval = 30 * 60) {
        self.lifetime = lifetime
        keys = [(Curve25519.KeyAgreement.PrivateKey(), now)]
    }

    public func currentPublicKey(now: Date) -> Data {
        if now.timeIntervalSince(keys[0].created) > lifetime {
            keys.insert((Curve25519.KeyAgreement.PrivateKey(), now), at: 0)
            if keys.count > keep { keys.removeLast() }
        }
        return keys[0].key.publicKey.rawRepresentation
    }

    public func open(_ payload: SealedPayload, context: Data) throws -> Data {
        guard let match = keys.first(where: { $0.key.publicKey.rawRepresentation == payload.prekey }) else {
            throw SealedBoxError.unknownPrekey
        }
        return try Sealer.open(payload, with: match.key, context: context)
    }
}
