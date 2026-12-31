import Foundation
import UIKit
import MeshCore

/// Saves received and sent files with iOS Data Protection (unreadable while the phone is locked).
enum AttachmentStore {
    static var directory: URL {
        let url = URL.documentsDirectory.appendingPathComponent("Attachments", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete])
        return url
    }

    static func url(for fileName: String) -> URL { directory.appendingPathComponent(fileName) }

    static func newName(for original: String) -> String {
        "\(UUID().uuidString.prefix(8))-\(FileCrypto.safeFileName(original))"
    }

    static func save(_ data: Data, name: String) throws -> String {
        let fileName = newName(for: name)
        try data.write(to: url(for: fileName), options: [.atomic, .completeFileProtection])
        return fileName
    }

    static func wipe() { try? FileManager.default.removeItem(at: directory) }

    /// Shrinks a photo so it can cross relays. Redrawing also removes GPS and camera metadata.
    static func compressedPhoto(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        for (maxSide, quality) in [(1280.0, 0.6), (1024.0, 0.5), (800.0, 0.4), (640.0, 0.3)] {
            let scale = min(1, maxSide / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let jpeg = UIGraphicsImageRenderer(size: size, format: format)
                .jpegData(withCompressionQuality: quality) { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
            if jpeg.count <= Limits.maxInlineAttachment { return jpeg }
        }
        return nil
    }
}
