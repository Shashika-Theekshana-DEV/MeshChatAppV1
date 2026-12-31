import XCTest
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
@testable import MeshCore

final class MeshTests: XCTestCase {
    private func line() -> SimNetwork {
        SimNetwork(["A", "B", "C"], links: [("A", "B"), ("B", "C")])
    }

    func testAReachesCThroughBAndGetsReceipt() throws {
        let net = line()
        XCTAssertEqual(net["A"].node.peers[net.id("C")]?.hops, 1)
        XCTAssertEqual(net["A"].node.peers[net.id("C")]?.isDirect, false)

        let id = try net["A"].node.send(.text("hello C"), to: net.id("C"))
        net.run()

        XCTAssertEqual(net["C"].inbox.map(\.content), [.text("hello C")])
        XCTAssertEqual(net["C"].inbox.first?.hops, 1)
        XCTAssertTrue(net["B"].inbox.isEmpty, "the relay must not receive the message")
        XCTAssertEqual(net["A"].delivered[id], 1)
        XCTAssertGreaterThan(net["B"].node.stats.relayed, 0)
    }

    func testPlaintextNeverAppearsOnTheWire() throws {
        let net = line()
        net.wire = []
        try net["A"].node.send(.text("TOP-SECRET-123"), to: net.id("C"))
        net.run()
        let needle = Data("TOP-SECRET-123".utf8)
        XCTAssertFalse(net.wire.contains { $0.range(of: needle) != nil })
    }

    func testLoopingTopologyDeliversExactlyOnce() throws {
        let names = (0..<8).map { "n\($0)" }
        var links: [(String, String)] = []
        for i in 0..<8 { for j in (i + 1)..<8 where i < j { links.append((names[i], names[j])) } }
        let net = SimNetwork(names, links: links)
        try net["n0"].node.broadcast(text: "everyone")
        XCTAssertLessThan(net.run(), 100, "flooding must stop")
        for name in names.dropFirst() { XCTAssertEqual(net[name].inbox.count, 1) }
    }

    func testTwentyPeopleInARing() throws {
        let names = (0..<14).map { "n\($0)" }
        let links = (0..<14).map { (names[$0], names[($0 + 1) % 14]) }
        let net = SimNetwork(names, links: links)
        try net["n0"].node.send(.text("far"), to: net.id("n7"))
        net.run()
        XCTAssertEqual(net["n7"].inbox.count, 1)
        XCTAssertEqual(net["n7"].inbox.first?.hops, 6)
    }

    func testTTLLimitsDistance() throws {
        let names = (0..<10).map { "n\($0)" }
        let net = SimNetwork(names, links: (0..<9).map { (names[$0], names[$0 + 1]) })
        XCTAssertNotNil(net["n0"].node.peers[net.id("n7")])
        XCTAssertNil(net["n0"].node.peers[net.id("n8")], "more than 7 hops away")
    }

    func testTamperedPacketIsDropped() throws {
        let identity = Identity()
        let router = MeshRouter(nodeID: "me")
        let now = Date()
        var envelope = try MeshEnvelope(from: identity, to: nil, type: .broadcast,
                                        payload: Data("pay 10".utf8), now: now)
        XCTAssertTrue(envelope.isAuthentic)
        let tampered = try JSONSerialization.jsonObject(with: JSONEncoder().encode(envelope)) as! [String: Any]
        var changed = tampered
        changed["payload"] = Data("pay 99".utf8).base64EncodedString()
        let forged = try JSONDecoder().decode(MeshEnvelope.self,
                                              from: JSONSerialization.data(withJSONObject: changed))
        XCTAssertFalse(forged.isAuthentic)
        XCTAssertNil(router.process(try forged.encoded(), fromLink: "x", now: now).deliver)
        // The forged copy must not stop the genuine one.
        XCTAssertNotNil(router.process(try envelope.encoded(), fromLink: "x", now: now).deliver)
        // Relays may change ttl without breaking the signature.
        envelope.ttl = 2
        XCTAssertTrue(envelope.isAuthentic)
    }

    func testCannotClaimAnotherUsersID() throws {
        let alice = Identity(), mallory = Identity()
        let real = try MeshEnvelope(from: mallory, to: nil, type: .broadcast, payload: Data())
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(real)) as! [String: Any]
        json["senderID"] = alice.nodeID
        let fake = try JSONDecoder().decode(MeshEnvelope.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(fake.isAuthentic)
    }

    func testReplayAndStalePacketsAreDropped() throws {
        let router = MeshRouter(nodeID: "me")
        let now = Date()
        let data = try MeshEnvelope(from: Identity(), to: nil, type: .broadcast,
                                    payload: Data("x".utf8), now: now).encoded()
        XCTAssertNotNil(router.process(data, fromLink: "a", now: now).deliver)
        XCTAssertNil(router.process(data, fromLink: "b", now: now).deliver)
        XCTAssertNil(MeshRouter(nodeID: "me").process(data, fromLink: "a", now: now + 3600).deliver)
    }

    func testGarbageAndFloodAreRejected() {
        let router = MeshRouter(nodeID: "me", limiter: RateLimiter(packetBurst: 5, packetRate: 1))
        let now = Date()
        for _ in 0..<50 { _ = router.process(Data("junk".utf8), fromLink: "bad", now: now) }
        XCTAssertEqual(router.stats.rejected, 5)
        XCTAssertEqual(router.stats.rateLimited, 45)
    }

    func testOnlyTheRightPrekeyOpensAMessage() throws {
        let mine = PrekeyRing(), other = PrekeyRing()
        let context = Data("ctx".utf8)
        let sealed = try Sealer.seal(Data("hi".utf8), to: mine.currentPublicKey(now: Date()), context: context)
        XCTAssertEqual(try mine.open(sealed, context: context), Data("hi".utf8))
        XCTAssertThrowsError(try other.open(sealed, context: context))
        XCTAssertThrowsError(try mine.open(sealed, context: Data("other".utf8)))
    }

    func testOldPrekeysAreForgotten() throws {
        var now = Date()
        let ring = PrekeyRing(now: now, lifetime: 60)
        let sealed = try Sealer.seal(Data("old".utf8), to: ring.currentPublicKey(now: now), context: Data())
        for _ in 0..<3 { now += 61; _ = ring.currentPublicKey(now: now) }
        XCTAssertThrowsError(try ring.open(sealed, context: Data()))
    }

    func testRelayCannotPoseAsDirectLink() throws {
        let network = SimNetwork(["A"], links: [])
        let a = network["A"]
        let c = Identity()
        let body = Announce(name: "C", prekey: PrekeyRing().currentPublicKey(now: Date()), via: "C")
        // B forwards C's announce but leaves the hop count at 0.
        let envelope = try MeshEnvelope(from: c, to: nil, type: .announce,
                                        payload: JSONEncoder().encode(body), now: a.network.now)
        a.node.receive(try envelope.encoded(), fromLink: "B")
        XCTAssertNotNil(network["A"].node.peers[c.nodeID])
        XCTAssertNil(network["A"].node.peers[c.nodeID]?.link)
    }

    func testPeersExpire() {
        let net = line()
        net.now += 60
        net["A"].node.expirePeers()
        XCTAssertTrue(net["A"].node.peers.isEmpty)
    }

    func testSizeLimits() {
        let net = line()
        let big = Attachment(kind: .file, name: "a", data: Data(count: Limits.maxInlineAttachment + 1))
        XCTAssertThrowsError(try net["A"].node.send(.attachment(big), to: net.id("C")))
    }

    func testLargestInlineAttachmentCrossesARelay() throws {
        let net = line()
        let bytes = Data((0..<Limits.maxInlineAttachment).map { _ in UInt8.random(in: 0...255) })
        let file = Attachment(kind: .photo, name: "p.jpg", data: bytes)
        // Double Base64 inside JSON must still fit in one packet.
        try net["A"].node.send(.attachment(file), to: net.id("C"))
        net.run()
        XCTAssertEqual(net["C"].inbox.first?.content, .attachment(file))
    }

    func testCallThroughRelay() throws {
        let net = line()
        try net["A"].calls.start(with: net.id("C"), video: true)
        XCTAssertEqual(net["A"].calls.call?.video, false, "video is direct-only")
        net.run()
        XCTAssertEqual(net["C"].calls.state, .ringing)
        net["C"].calls.accept()
        net.run()
        XCTAssertEqual(net["A"].calls.state, .connecting)

        net.wire = []
        net["A"].calls.send(Data("AUDIO-FRAME".utf8), kind: .audio)
        net.run()
        XCTAssertEqual(net["C"].frames, [Data("AUDIO-FRAME".utf8)])
        XCTAssertEqual(net["C"].calls.state, .inCall)
        XCTAssertFalse(net.wire.contains { $0.range(of: Data("AUDIO-FRAME".utf8)) != nil })

        net["C"].calls.hangUp()
        net.run()
        XCTAssertEqual(net["A"].calls.state, .idle)
    }

    func testBusyAndTimeout() throws {
        let net = SimNetwork(["A", "B", "C"], links: [("A", "B"), ("B", "C"), ("A", "C")])
        try net["A"].calls.start(with: net.id("B"), video: false)
        net.run()
        try net["C"].calls.start(with: net.id("B"), video: false)
        net.run()
        XCTAssertEqual(net["C"].calls.state, .idle)
        net.now += 31
        net["A"].calls.tick()
        net.run()
        XCTAssertEqual(net["B"].calls.state, .idle)
    }

    func testIllegalCallTransitions() {
        var machine = CallStateMachine()
        XCTAssertFalse(machine.handle(.accept))
        XCTAssertFalse(machine.handle(.mediaStarted))
        XCTAssertEqual(machine.state, .idle)
    }

    func testFileEncryptionDetectsTruncation() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plain = dir.appendingPathComponent("p"), enc = dir.appendingPathComponent("e"),
            out = dir.appendingPathComponent("o")
        let key = SymmetricKey(size: .bits256)
        for size in [0, 1, 65536, 200_000] {
            let bytes = Data((0..<size).map { UInt8(truncatingIfNeeded: $0) })
            try bytes.write(to: plain)
            try FileCrypto.encrypt(from: plain, to: enc, key: key)
            try FileCrypto.decrypt(from: enc, to: out, key: key)
            XCTAssertEqual(try Data(contentsOf: out), bytes)
        }
        try Data(contentsOf: enc).prefix(65536 + 28).write(to: enc)   // drop the later chunks
        XCTAssertThrowsError(try FileCrypto.decrypt(from: enc, to: out, key: key))
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
    }

    func testFileNamesAreSanitised() {
        XCTAssertEqual(FileCrypto.safeFileName("../../Library/x.plist"), "x.plist")
        XCTAssertEqual(FileCrypto.safeFileName(".."), "file")
        XCTAssertEqual(FileCrypto.safeFileName("a\u{202E}gpj.exe"), "agpj.exe")
    }

    func testStoreIsEncryptedOnDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = EncryptedStore(url: url, key: Data(repeating: 7, count: 32))
        var state = StoredState()
        state.messages = [ChatMessage(chatID: "x", senderID: "y", senderName: "z",
                                      text: "PRIVATE-NOTE", status: .received)]
        try store.save(state)
        XCTAssertNil(try Data(contentsOf: url).range(of: Data("PRIVATE-NOTE".utf8)))
        XCTAssertEqual(try store.load().messages, state.messages)
        XCTAssertThrowsError(try EncryptedStore(url: url, key: Data(repeating: 8, count: 32)).load())
    }

    func testSafetyNumberMatchesOnBothPhones() {
        let a = Identity(), b = Identity()
        XCTAssertEqual(Identity.safetyNumber(a.publicKey, b.publicKey),
                       Identity.safetyNumber(b.publicKey, a.publicKey))
    }
}
