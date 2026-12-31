import Foundation
@testable import MeshCore

/// An in-memory radio network, so routing can be tested without iPhones.
final class SimNetwork {
    final class Node: MeshTransport {
        let name: String
        unowned let network: SimNetwork
        var neighbours: [String] = []
        var node: MeshNode!
        var calls: CallController!
        var inbox: [IncomingMessage] = []
        var delivered: [UUID: Int] = [:]
        var frames: [Data] = []
        var links: [String] { neighbours }
        var localName: String { name }

        init(name: String, network: SimNetwork) {
            self.name = name
            self.network = network
        }

        func send(_ data: Data, to links: [String], reliable: Bool) -> Bool {
            for link in links where neighbours.contains(link) {
                network.queue.append((name, link, data))
            }
            return true
        }
    }

    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var nodes: [String: Node] = [:]
    var queue: [(from: String, to: String, data: Data)] = []
    var wire: [Data] = []

    init(_ names: [String], links: [(String, String)]) {
        for name in names {
            let sim = Node(name: name, network: self)
            sim.node = MeshNode(identity: Identity(), displayName: name, transport: sim,
                                clock: { [unowned self] in self.now })
            sim.calls = CallController(node: sim.node, clock: { [unowned self] in self.now })
            sim.node.onMessage = { [unowned sim] message in
                sim.inbox.append(message)
                if case .call(let signal) = message.content { sim.calls.handle(signal, from: message.senderID) }
            }
            sim.node.onDelivered = { [unowned sim] id, hops in sim.delivered[id] = hops }
            sim.node.onMedia = { [unowned sim] in sim.calls.receive($0) }
            sim.calls.onFrame = { [unowned sim] _, frame in sim.frames.append(frame) }
            nodes[name] = sim
        }
        for (a, b) in links {
            nodes[a]!.neighbours.append(b)
            nodes[b]!.neighbours.append(a)
        }
        for name in names { nodes[name]!.node.announce() }
        run()
    }

    subscript(_ name: String) -> Node { nodes[name]! }
    func id(_ name: String) -> NodeID { nodes[name]!.node.identity.nodeID }

    @discardableResult
    func run(limit: Int = 100_000) -> Int {
        var processed = 0
        while !queue.isEmpty && processed < limit {
            let packet = queue.removeFirst()
            wire.append(packet.data)
            nodes[packet.to]!.node.receive(packet.data, fromLink: packet.from)
            processed += 1
        }
        return processed
    }
}
