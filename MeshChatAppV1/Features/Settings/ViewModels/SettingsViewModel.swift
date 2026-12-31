import Foundation
import MeshCore

final class SettingsViewModel: SessionViewModel {
    var myID: String { session.identity.nodeID }
    var stats: RelayStats { session.stats }
}
