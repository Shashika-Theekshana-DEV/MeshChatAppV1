import Foundation
import Combine
import AVFoundation
import MeshCore

final class ChatViewModel: SessionViewModel {
    let chatID: String
    @Published var draft = ""
    @Published private(set) var isRecording = false
    private let voice = VoiceNoteService()

    init(session: MeshSession, chatID: String) {
        self.chatID = chatID
        super.init(session: session)
    }

    var isPublic: Bool { chatID == ChatMessage.publicChat }
    var title: String {
        if isPublic { return "Public channel" }
        return session.name(of: chatID) + (session.verified.contains(chatID) ? " ✓" : " (unverified)")
    }
    var messages: [ChatMessage] { session.messages.filter { $0.chatID == chatID } }
    var peer: Peer? { session.peers.first { $0.id == chatID } }
    var notice: String? { session.notice }

    func isMine(_ message: ChatMessage) -> Bool { message.senderID == session.identity.nodeID }
    func dismissNotice() { session.notice = nil }

    func attachmentURL(for message: ChatMessage) -> URL? {
        message.fileName.map { AttachmentStore.url(for: $0) }
    }

    func makeVerifyViewModel() -> VerifyViewModel {
        VerifyViewModel(session: session, peerID: chatID)
    }

    func send() {
        session.sendText(draft, to: chatID)
        draft = ""
    }

    func retry(_ message: ChatMessage) { session.retry(message) }
    func startCall(video: Bool) { session.startCall(with: chatID, video: video) }

    func sendPhoto(_ data: Data) {
        guard let jpeg = AttachmentStore.compressedPhoto(data) else {
            session.notice = "Could not read that photo."
            return
        }
        session.sendAttachment(jpeg, name: "photo.jpg", kind: .photo, to: chatID)
    }

    func sendFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Limits.maxDirectFile, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            session.notice = "File is too large or unreadable."
            return
        }
        session.sendAttachment(data, name: url.lastPathComponent, kind: .file, to: chatID)
    }

    func toggleRecording() {
        if isRecording {
            isRecording = false
            if let data = voice.stopRecording() {
                session.sendAttachment(data, name: "voice.m4a", kind: .voiceNote, to: chatID)
            }
            return
        }
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted, self.session.callState == .idle else { return }
                self.isRecording = (try? self.voice.startRecording()) != nil
            }
        }
    }

    func play(_ message: ChatMessage) {
        guard let file = message.fileName, session.callState == .idle else { return }
        voice.play(AttachmentStore.url(for: file))
    }
}
