import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum MediaKind: UInt8, Codable { case audio = 1, video = 2 }

struct MediaPacket: Codable {
    let callID: UUID
    let kind: MediaKind
    let sequence: UInt64
    let box: Data
}

public struct CallInfo: Equatable {
    public let id: UUID
    public let peerID: NodeID
    public let video: Bool
    public let outgoing: Bool
}

/// Call signalling and media encryption. Audio/video hardware lives in the app.
public final class CallController {
    static let ringTimeout: TimeInterval = 30
    static let silenceTimeout: TimeInterval = 15

    public private(set) var machine = CallStateMachine()
    public private(set) var call: CallInfo?
    public var state: CallState { machine.state }

    public var onChange: (() -> Void)?
    public var onFrame: ((MediaKind, Data) -> Void)?

    private let node: MeshNode
    private let clock: () -> Date
    private var key: SymmetricKey?
    private var sendSequence: [MediaKind: UInt64] = [:]
    private var lastReceived: [MediaKind: UInt64] = [:]
    private var lastActivity = Date()

    public init(node: MeshNode, clock: @escaping () -> Date = Date.init) {
        self.node = node
        self.clock = clock
    }

    /// Video needs a direct connection; audio may travel over relays.
    public func start(with peerID: NodeID, video: Bool) throws {
        guard state == .idle, let peer = node.peers[peerID] else { return }
        let newKey = SymmetricKey(size: .bits256)
        let id = UUID()
        let useVideo = video && peer.isDirect
        try node.send(.call(.offer(callID: id, video: useVideo, key: newKey.withUnsafeBytes { Data($0) })),
                      to: peerID)
        prepare(CallInfo(id: id, peerID: peerID, video: useVideo, outgoing: true), key: newKey)
        machine.handle(.dial)
        onChange?()
    }

    public func accept() {
        guard let call, !call.outgoing, state == .ringing else { return }
        try? node.send(.call(.answer(callID: call.id, accepted: true)), to: call.peerID)
        machine.handle(.accept)
        lastActivity = clock()
        onChange?()
    }

    public func hangUp() {
        guard let call, state != .idle, state != .ended else { return }
        if !call.outgoing && state == .ringing {
            try? node.send(.call(.answer(callID: call.id, accepted: false)), to: call.peerID)
        } else {
            try? node.send(.call(.hangup(callID: call.id)), to: call.peerID)
        }
        finish()
    }

    public func handle(_ signal: CallSignal, from sender: NodeID) {
        switch signal {
        case let .offer(id, video, keyData):
            guard keyData.count == 32 else { return }
            guard state == .idle else {   // busy
                try? node.send(.call(.answer(callID: id, accepted: false)), to: sender)
                return
            }
            prepare(CallInfo(id: id, peerID: sender, video: video, outgoing: false),
                    key: SymmetricKey(data: keyData))
            machine.handle(.incoming)
        case let .answer(id, accepted):
            guard isCurrent(id, sender), call?.outgoing == true, state == .ringing else { return }
            guard accepted else { finish(); return }
            machine.handle(.accept)
            lastActivity = clock()
        case let .hangup(id):
            guard isCurrent(id, sender), state != .ended else { return }
            finish()
            return
        }
        onChange?()
    }

    public func send(_ frame: Data, kind: MediaKind) {
        guard let call, let key, state == .connecting || state == .inCall else { return }
        let sequence = (sendSequence[kind] ?? 0) + 1
        sendSequence[kind] = sequence
        guard let box = try? ChaChaPoly.seal(frame, using: key, authenticating:
                aad(call.id, node.identity.nodeID, kind, sequence)).combined,
              let packet = try? Self.encoder.encode(
                MediaPacket(callID: call.id, kind: kind, sequence: sequence, box: box))
        else { return }
        try? node.sendMedia(packet, to: call.peerID)
    }

    public func receive(_ media: IncomingMedia) {
        guard let call, let key, media.senderID == call.peerID,
              state == .connecting || state == .inCall,
              let packet = try? PropertyListDecoder().decode(MediaPacket.self, from: media.payload),
              packet.callID == call.id,
              packet.sequence > lastReceived[packet.kind] ?? 0,      // drop replays and late frames
              let box = try? ChaChaPoly.SealedBox(combined: packet.box),
              let frame = try? ChaChaPoly.open(box, using: key, authenticating:
                  aad(call.id, media.senderID, packet.kind, packet.sequence))
        else { return }
        lastReceived[packet.kind] = packet.sequence
        lastActivity = clock()
        if state == .connecting {
            machine.handle(.mediaStarted)
            onChange?()
        }
        onFrame?(packet.kind, frame)
    }

    /// Call once a second to end unanswered or dropped calls.
    public func tick() {
        let idle = clock().timeIntervalSince(lastActivity)
        if state == .ringing && idle > Self.ringTimeout { hangUp() }
        if (state == .connecting || state == .inCall) && idle > Self.silenceTimeout { hangUp() }
    }

    private static let encoder: PropertyListEncoder = {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return e
    }()

    private func prepare(_ info: CallInfo, key: SymmetricKey) {
        call = info
        self.key = key
        sendSequence = [:]
        lastReceived = [:]
        lastActivity = clock()
    }

    private func isCurrent(_ id: UUID, _ sender: NodeID) -> Bool {
        call?.id == id && call?.peerID == sender
    }

    private func finish() {
        machine.handle(.end)
        key = nil
        onChange?()           // UI sees .ended and stops the hardware
        machine.handle(.reset)
        call = nil
        onChange?()
    }

    private func aad(_ id: UUID, _ sender: NodeID, _ kind: MediaKind, _ sequence: UInt64) -> Data {
        Data("\(id.uuidString)|\(sender)|\(kind.rawValue)|\(sequence)".utf8)
    }
}
