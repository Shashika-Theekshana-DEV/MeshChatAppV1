import Foundation
import Combine
import UIKit
import AVFoundation
import CryptoKit
import MeshCore

/// Connects the pure mesh core to the radios, storage, camera and microphone.
/// Exists only while the app is unlocked. Use from the main thread.
final class MeshSession: ObservableObject {
    @Published private(set) var peers: [Peer] = []
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var verified: Set<NodeID> = []
    @Published private(set) var neighbourCount = 0
    @Published private(set) var stats = RelayStats()
    @Published private(set) var callState: CallState = .idle
    @Published private(set) var call: CallInfo?
    @Published private(set) var localVideo: UIImage?
    @Published private(set) var remoteVideo: UIImage?
    @Published private(set) var isMuted = false
    @Published var notice: String?

    let identity: Identity
    private let transport = MultipeerTransport()
    private let node: MeshNode
    private let calls: CallController
    private let store: EncryptedStore
    private let audio = AudioCallService()
    private let video = VideoCallService()
    private var timer: Timer?
    private var tickCount = 0
    private var saveScheduled = false
    private var stopped = false
    /// Large transfers: nil while sending, then the time the radio transfer finished.
    private var largeTransfers: [UUID: Date?] = [:]
    private var historyReadable = true
    private var mediaRunning = false
    private var offers: [UUID: (offer: FileOffer, sender: NodeID, date: Date)] = [:]
    private var arrived: [UUID: (url: URL, link: String, date: Date)] = [:]

    static var historyURL: URL { URL.applicationSupportDirectory.appendingPathComponent("history.bin") }

    init(identity: Identity, storageKey: Data, displayName: String) {
        self.identity = identity
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        store = EncryptedStore(url: Self.historyURL, key: storageKey)
        node = MeshNode(identity: identity, displayName: displayName, transport: transport)
        calls = CallController(node: node)

        do {
            let saved = try store.load()
            messages = saved.messages
            verified = saved.verified
        } catch {
            historyReadable = false       // keep the old file instead of overwriting it
            notice = "Saved history could not be decrypted. New messages will not be saved."
        }
        wire()
    }

    func start() {
        transport.start()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        calls.hangUp()
        stopMedia()
        timer?.invalidate()
        transport.stop()
        save()
        stopped = true            // a delayed save must not rewrite history after "Erase"
    }

    var myPublicKey: Data { identity.publicKey }

    // MARK: - Messages

    func sendText(_ text: String, to chatID: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard text.utf8.count <= Limits.maxTextBytes else { notice = "Message is too long."; return }
        let id = UUID()
        append(ChatMessage(id: id, chatID: chatID, senderID: identity.nodeID, senderName: "Me",
                           text: text, status: .sending))
        do {
            if chatID == ChatMessage.publicChat {
                try node.broadcast(text: text, id: id)
                update(id) { $0.status = .delivered }
            } else {
                try node.send(.text(text), to: chatID, id: id)
            }
        } catch {
            update(id) { $0.status = .failed }
        }
    }

    func retry(_ message: ChatMessage) {
        guard message.status == .failed, message.fileName == nil else { return }
        messages.removeAll { $0.id == message.id }
        sendText(message.text, to: message.chatID)
    }

    // MARK: - Files

    /// Small files travel through the mesh. Large files need a direct neighbour.
    func sendAttachment(_ data: Data, name: String, kind: Attachment.Kind, to peerID: NodeID) {
        guard data.count <= Limits.maxDirectFile else { notice = "File is larger than 100 MB."; return }
        guard let peer = node.peers[peerID] else { notice = "This person is out of range."; return }
        guard let fileName = try? AttachmentStore.save(data, name: name) else {
            notice = "Could not save the file."; return
        }
        let id = UUID()
        append(ChatMessage(id: id, chatID: peerID, senderID: identity.nodeID, senderName: "Me",
                           text: name, fileName: fileName, status: .sending))

        if data.count <= Limits.maxInlineAttachment {
            do {
                try node.send(.attachment(Attachment(kind: kind, name: name, data: data)), to: peerID, id: id)
            } catch {
                update(id) { $0.status = .failed }
            }
        } else if let link = peer.link {
            sendLargeFile(id: id, fileName: fileName, name: name, size: data.count, to: peerID, link: link)
        } else {
            update(id) { $0.status = .failed }
            notice = "Large files need a direct connection. Move closer (relayed limit is 256 KB)."
        }
    }

    private func sendLargeFile(id: UUID, fileName: String, name: String, size: Int,
                               to peerID: NodeID, link: String) {
        largeTransfers[id] = .some(nil)
        let key = SymmetricKey(size: .bits256)
        let source = AttachmentStore.url(for: fileName)
        let encrypted = FileManager.default.temporaryDirectory.appendingPathComponent("out-\(id.uuidString)")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = (try? FileCrypto.encrypt(from: source, to: encrypted, key: key)) != nil
            DispatchQueue.main.async {
                guard let self else { return }
                let offer = FileOffer(transferID: id, name: name, size: size,
                                      key: key.withUnsafeBytes { Data($0) })
                let finish: (Bool) -> Void = { success in
                    try? FileManager.default.removeItem(at: encrypted)
                    // Success only means the bytes left; wait for the recipient's receipt.
                    if success {
                        if self.largeTransfers[id] != nil { self.largeTransfers[id] = .some(Date()) }
                    } else {
                        self.largeTransfers[id] = nil
                        self.update(id) { $0.status = .failed }
                    }
                }
                guard ok, (try? self.node.send(.fileOffer(offer), to: peerID)) != nil,
                      let progress = self.transport.sendFile(
                        at: encrypted, named: id.uuidString, to: link,
                        completion: { finish($0 == nil) })
                else { finish(false); return }
                self.notice = "Sending \(name) (\(progress.totalUnitCount / 1024) KB)…"
            }
        }
    }

    private func finishIncomingFile(_ transferID: UUID) {
        guard let pending = offers[transferID], let file = arrived[transferID],
              node.peers[pending.sender]?.link == file.link else { return }
        offers[transferID] = nil
        arrived[transferID] = nil
        let fileName = AttachmentStore.newName(for: pending.offer.name)
        let destination = AttachmentStore.url(for: fileName)
        let key = SymmetricKey(data: pending.offer.key)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = (try? FileCrypto.decrypt(from: file.url, to: destination, key: key)) != nil
            try? FileManager.default.removeItem(at: file.url)
            if ok {
                try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                       ofItemAtPath: destination.path)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard ok else { self.notice = "A received file failed its security check."; return }
                self.append(ChatMessage(
                    id: transferID, chatID: pending.sender, senderID: pending.sender,
                    senderName: self.name(of: pending.sender),
                    text: FileCrypto.safeFileName(pending.offer.name), fileName: fileName,
                    status: .received, hops: 0))
                _ = try? self.node.send(.fileReceived(transferID), to: pending.sender)
            }
        }
    }

    // MARK: - Calls

    func startCall(with peerID: NodeID, video wantsVideo: Bool) {
        requestPermissions(video: wantsVideo) { [weak self] granted in
            guard let self else { return }
            guard granted else { self.notice = "Allow microphone and camera in Settings."; return }
            do { try self.calls.start(with: peerID, video: wantsVideo) }
            catch { self.notice = "Could not reach this person." }
        }
    }

    func acceptCall() {
        guard let call else { return }
        requestPermissions(video: call.video) { [weak self] granted in
            guard let self, self.call?.id == call.id else { return }
            if granted { self.calls.accept() } else { self.calls.hangUp() }
        }
    }

    func hangUp() { calls.hangUp() }

    func toggleMute() {
        isMuted.toggle()
        audio.isMuted = isMuted
    }

    private func requestPermissions(video: Bool, then completion: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { mic in
            guard mic, video else {
                DispatchQueue.main.async { completion(mic) }
                return
            }
            AVCaptureDevice.requestAccess(for: .video) { camera in
                DispatchQueue.main.async { completion(camera) }
            }
        }
    }

    private func callChanged() {
        callState = calls.state
        call = calls.call
        switch calls.state {
        case .connecting, .inCall: startMedia()
        case .ended, .idle: stopMedia()
        case .ringing: break
        }
    }

    private func startMedia() {
        guard !mediaRunning, let call = calls.call else { return }
        mediaRunning = true
        do {
            try audio.start(speaker: call.video)
            if call.video { video.start() }
        } catch {
            notice = "Audio could not start."
            DispatchQueue.main.async { self.calls.hangUp() }
        }
    }

    private func stopMedia() {
        guard mediaRunning else { return }
        mediaRunning = false
        audio.stop()
        video.stop()
        localVideo = nil
        remoteVideo = nil
        isMuted = false
    }

    // MARK: - Trust

    func name(of peerID: NodeID) -> String {
        node.peers[peerID]?.name
            ?? messages.last(where: { $0.senderID == peerID })?.senderName
            ?? "User \(peerID.prefix(6))"
    }

    func setVerified(_ peerID: NodeID, _ value: Bool) {
        if value { verified.insert(peerID) } else { verified.remove(peerID) }
        scheduleSave()
    }

    // MARK: - Internals

    private func wire() {
        transport.delegate = self
        node.onPeersChanged = { [weak self] in self?.refreshPeers() }
        node.onMessage = { [weak self] in self?.handle($0) }
        node.onDelivered = { [weak self] id, hops in
            self?.update(id) { $0.status = .delivered; $0.hops = hops }
        }
        node.onMedia = { [weak self] in self?.calls.receive($0) }
        calls.onChange = { [weak self] in self?.callChanged() }
        calls.onFrame = { [weak self] kind, data in
            switch kind {
            case .audio: self?.audio.play(data)
            case .video: self?.remoteVideo = UIImage(data: data)
            }
        }
        audio.onFrame = { [weak self] in self?.calls.send($0, kind: .audio) }
        video.onFrame = { [weak self] data in
            guard let self, self.mediaRunning else { return }
            self.localVideo = UIImage(data: data)
            self.calls.send(data, kind: .video)
        }
    }

    private func handle(_ incoming: IncomingMessage) {
        let chatID = incoming.isBroadcast ? ChatMessage.publicChat : incoming.senderID
        func add(_ text: String, file: String? = nil) {
            append(ChatMessage(id: incoming.id, chatID: chatID, senderID: incoming.senderID,
                               senderName: name(of: incoming.senderID), text: text, fileName: file,
                               date: Date(), status: .received, hops: incoming.hops))
        }
        switch incoming.content {
        case .text(let text):
            add(text)
        case .attachment(let attachment):
            guard attachment.data.count <= Limits.maxInlineAttachment,
                  let file = try? AttachmentStore.save(attachment.data, name: attachment.name) else { return }
            add(FileCrypto.safeFileName(attachment.name), file: file)
        case .fileOffer(let offer):
            guard offer.key.count == 32, offer.size <= Limits.maxDirectFile, offers.count < 20 else { return }
            offers[offer.transferID] = (offer, incoming.senderID, Date())
            finishIncomingFile(offer.transferID)
        case .call(let signal):
            calls.handle(signal, from: incoming.senderID)
        case .fileReceived(let transferID):
            // Only the person we sent it to may confirm it.
            guard largeTransfers[transferID] != nil,
                  messages.contains(where: { $0.id == transferID && $0.chatID == incoming.senderID })
            else { return }
            largeTransfers[transferID] = nil
            update(transferID) { $0.status = .delivered; $0.hops = 0 }
        }
    }

    private func tick() {
        tickCount += 1
        calls.tick()
        if tickCount % 10 == 1 { node.announce() }
        node.expirePeers()
        stats = node.stats

        let now = Date()
        for message in messages where message.status == .sending && largeTransfers[message.id] == nil
            && now.timeIntervalSince(message.date) > 15 {
            update(message.id) { $0.status = .failed }
        }
        for (id, finished) in largeTransfers {
            guard let finished, now.timeIntervalSince(finished) > 60 else { continue }
            largeTransfers[id] = nil
            update(id) { $0.status = .failed }
        }
        for (id, file) in arrived where now.timeIntervalSince(file.date) > 60 {
            try? FileManager.default.removeItem(at: file.url)
            arrived[id] = nil
        }
        offers = offers.filter { now.timeIntervalSince($0.value.date) < 30 * 60 }
    }

    private func refreshPeers() {
        neighbourCount = transport.links.count
        peers = node.peers.values.sorted { ($0.hops, $0.name, $0.id) < ($1.hops, $1.name, $1.id) }
    }

    private func append(_ message: ChatMessage) {
        messages.append(message)
        if messages.count > 2000 { messages.removeFirst(messages.count - 2000) }
        scheduleSave()
    }

    private func update(_ id: UUID, _ change: (inout ChatMessage) -> Void) {
        // Only our own messages can change; an incoming one may not reuse our ID to edit them.
        guard let index = messages.firstIndex(where: { $0.id == id && $0.senderID == identity.nodeID })
        else { return }
        change(&messages[index])
        scheduleSave()
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.save() }
    }

    private func save() {
        saveScheduled = false
        guard historyReadable, !stopped else { return }
        var state = StoredState()
        state.messages = messages
        state.verified = verified
        do { try store.save(state) } catch { notice = "Could not save history." }
    }
}

extension MeshSession: MultipeerTransportDelegate {
    func transportLinksChanged() {
        node.linksChanged()
        refreshPeers()
    }

    func transportDidReceive(_ data: Data, from link: String) {
        node.receive(data, fromLink: link)
    }

    func transportDidReceiveFile(named name: String, at url: URL, from link: String) {
        guard let id = UUID(uuidString: name), arrived.count < 10 else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        arrived[id] = (url, link, Date())
        finishIncomingFile(id)
    }

    func transportProblem(_ message: String) { notice = message }
}
