import SwiftUI

struct RootView: View {
    @ObservedObject var lock: LockViewModel

    var body: some View {
        if let session = lock.session {
            HomeView(model: HomeViewModel(session: session), call: CallViewModel(session: session), lock: lock)
                .id(ObjectIdentifier(session))
        } else {
            LockView(model: lock)
        }
    }
}
