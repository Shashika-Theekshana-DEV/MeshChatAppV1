import Foundation

public struct Announce: Codable {
    public let name: String
    public let prekey: Data
    /// The sender's own link name. Signed, so a relay cannot pose as the sender's direct link
    /// just by resetting the unsigned hop count.
    public let via: String
}

public struct Attachment: Codable, Equatable {
    public enum Kind: String, Codable { case file, photo, voiceNote }
    public let kind: Kind
    public let name: String
    public let data: Data
    public init(kind: Kind, name: String, data: Data) {
        self.kind = kind; self.name = name; self.data = data
    }
}

/// Sent encrypted before a large file, so only the recipient gets the file key.
public struct FileOffer: Codable, Equatable {
    public let transferID: UUID
    public let name: String
    public let size: Int
    public let key: Data
    public init(transferID: UUID, name: String, size: Int, key: Data) {
        self.transferID = transferID; self.name = name; self.size = size; self.key = key
    }
}

public enum CallSignal: Codable, Equatable {
    case offer(callID: UUID, video: Bool, key: Data)
    case answer(callID: UUID, accepted: Bool)
    case hangup(callID: UUID)
}

/// What is inside an encrypted `direct` packet.
public enum DirectContent: Codable, Equatable {
    case text(String)
    case attachment(Attachment)
    case fileOffer(FileOffer)
    case call(CallSignal)
    case fileReceived(UUID)     // large file decrypted and saved
}

public struct Ack: Codable {
    public let messageID: UUID
    public let hops: UInt8
}

public enum Limits {
    public static let maxTextBytes = 8 * 1024
    public static let maxInlineAttachment = 256 * 1024
    public static let maxDirectFile = 100 * 1024 * 1024
    public static let maxNameLength = 32
    public static let maxPeers = 500
}

/// Compact binary encoding (raw bytes are not inflated to Base64).
enum Wire {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(value)
    }
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try PropertyListDecoder().decode(type, from: data)
    }
}
