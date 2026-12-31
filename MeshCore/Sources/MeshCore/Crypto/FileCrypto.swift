import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Encrypts large files in chunks so a 100 MB file never has to fit in memory.
/// Each chunk is bound to its position, so chunks cannot be reordered, dropped or cut off.
public enum FileCrypto {
    static let chunkSize = 64 * 1024
    private static let overhead = 12 + 16   // nonce + authentication tag

    public enum FileError: Error { case truncated, tooLarge }

    public static func encrypt(from source: URL, to destination: URL, key: SymmetricKey) throws {
        try process(from: source, to: destination, readSize: chunkSize) { chunk, index, isLast in
            try ChaChaPoly.seal(chunk, using: key, authenticating: aad(index, isLast)).combined
        }
    }

    public static func decrypt(from source: URL, to destination: URL, key: SymmetricKey) throws {
        do {
            try process(from: source, to: destination, readSize: chunkSize + overhead) { chunk, index, isLast in
                try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: chunk), using: key,
                                    authenticating: aad(index, isLast))
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)   // never keep half-verified output
            throw error
        }
    }

    private static func aad(_ index: UInt64, _ isLast: Bool) -> Data {
        var data = Data("meshtalk-file-v1".utf8)
        withUnsafeBytes(of: index.bigEndian) { data.append(contentsOf: $0) }
        data.append(isLast ? 1 : 0)
        return data
    }

    private static func process(from source: URL, to destination: URL, readSize: Int,
                                transform: (Data, UInt64, Bool) throws -> Data) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw FileError.truncated
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        var current = try input.read(upToCount: readSize) ?? Data()
        var index: UInt64 = 0
        while true {
            let next = try input.read(upToCount: readSize) ?? Data()
            try output.write(contentsOf: try transform(current, index, next.isEmpty))
            if next.isEmpty { return }
            current = next
            index += 1
        }
    }

    /// Never trust a file name sent by another phone.
    public static func safeFileName(_ name: String) -> String {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let cleaned = String(last.unicodeScalars.filter {
            $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        }.map(Character.init))
        let trimmed = String(cleaned.drop(while: { $0 == "." }).suffix(80))
        return trimmed.isEmpty ? "file" : trimmed
    }
}
