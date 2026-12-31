import SwiftUI
import UIKit
import ImageIO
import MeshCore

struct MessageBubble: View {
    let message: ChatMessage
    let mine: Bool
    let play: () -> Void
    let retry: () -> Void

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                if !mine && message.chatID == ChatMessage.publicChat {
                    Text("\(message.senderName) · \(String(message.senderID.prefix(6)))")
                        .font(.caption.bold())
                }
                content
                HStack(spacing: 6) {
                    Text(message.date, style: .time)
                    if let hops = message.hops { Text(hops == 0 ? "direct" : "\(hops) hop relay") }
                    if mine { Text(statusText) }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(mine ? Color.blue.opacity(0.18) : Color.gray.opacity(0.18),
                        in: RoundedRectangle(cornerRadius: 14))
            .onTapGesture { if message.status == .failed { retry() } }
            if !mine { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder private var content: some View {
        if let file = message.fileName {
            let url = AttachmentStore.url(for: file)
            if file.hasSuffix(".jpg"), let image = thumbnail(url) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 220)
            } else if file.hasSuffix(".m4a") {
                Button(action: play) { Label("Voice note", systemImage: "play.circle.fill") }
            } else {
                ShareLink(item: url) { Label(message.text, systemImage: "doc") }
            }
        } else {
            // verbatim: never turn text from another phone into tappable links
            Text(verbatim: message.text)
        }
    }

    /// Decodes at a small size, so a picture with huge dimensions cannot exhaust memory.
    private func thumbnail(_ url: URL) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }

    private var statusText: String {
        switch message.status {
        case .sending: return "sending…"
        case .delivered: return "✓✓"
        case .failed: return "not confirmed, tap to retry"
        case .received: return ""
        }
    }
}
