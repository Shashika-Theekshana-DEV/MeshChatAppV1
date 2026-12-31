import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public struct ChatMessage: Codable, Identifiable, Equatable {
    public enum Status: String, Codable { case sending, delivered, failed, received }

    public let id: UUID
    public let chatID: String            // peer's NodeID, or ChatMessage.publicChat
    public let senderID: NodeID
    public let senderName: String
    public var text: String
    public var fileName: String?         // saved attachment inside the app's sandbox
    public let date: Date
    public var status: Status
    public var hops: Int?

    public static let publicChat = "public"

    public init(id: UUID = UUID(), chatID: String, senderID: NodeID, senderName: String, text: String,
                fileName: String? = nil, date: Date = Date(), status: Status, hops: Int? = nil) {
        self.id = id; self.chatID = chatID; self.senderID = senderID; self.senderName = senderName
        self.text = text; self.fileName = fileName; self.date = date; self.status = status; self.hops = hops
    }
}

/// Everything kept on disk (history and verified contacts) is encrypted.
public struct StoredState: Codable {
    public var messages: [ChatMessage] = []
    public var verified: Set<NodeID> = []
    public init() {}
}

public struct EncryptedStore {
    let url: URL
    let key: SymmetricKey

    public init(url: URL, key: Data) {
        self.url = url
        self.key = SymmetricKey(data: key)
    }

    public func load() throws -> StoredState {
        guard FileManager.default.fileExists(atPath: url.path) else { return StoredState() }
        let box = try ChaChaPoly.SealedBox(combined: Data(contentsOf: url))
        return try JSONDecoder().decode(StoredState.self, from: ChaChaPoly.open(box, using: key))
    }

    public func save(_ state: StoredState) throws {
        let data = try ChaChaPoly.seal(JSONEncoder().encode(state), using: key).combined
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
