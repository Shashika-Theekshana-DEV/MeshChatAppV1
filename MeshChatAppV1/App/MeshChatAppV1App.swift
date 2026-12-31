import SwiftUI

@main
struct MeshChatAppV1APP: App {
    @StateObject private var lock = LockViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView(lock: lock)
                // Hide chats in the app switcher snapshot.
                if scenePhase != .active && lock.session != nil {
                    Color(.systemBackground).ignoresSafeArea()
                    Image(systemName: "lock.fill").font(.largeTitle)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                // iOS suspends the radios in the background, so lock and drop keys from memory.
                if phase == .background { lock.lock() }
            }
        }
    }
}







