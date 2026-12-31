import Foundation
import Combine

/// Base class: a view model that refreshes its view whenever the session changes.
class SessionViewModel: ObservableObject {
    let session: MeshSession
    /// At least one @Published property is required, or objectWillChange has no subscribers.
    @Published private var revision = 0
    private var cancellable: AnyCancellable?

    init(session: MeshSession) {
        self.session = session
        cancellable = session.objectWillChange.sink { [weak self] _ in self?.revision &+= 1 }
    }
}
