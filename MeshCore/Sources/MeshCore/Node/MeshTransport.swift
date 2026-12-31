import Foundation

/// A "link" is one directly connected phone. The app implements this with
/// MultipeerConnectivity; tests implement it in memory.
public protocol MeshTransport: AnyObject {
    /// The name neighbours see for this phone's link.
    var localName: String { get }
    var links: [String] { get }
    func send(_ data: Data, to links: [String], reliable: Bool) -> Bool
}
