import SwiftUI
import MeshCore

struct HomeView: View {
    @StateObject private var model: HomeViewModel
    @StateObject private var call: CallViewModel
    private let lock: LockViewModel

    init(model: @autoclosure @escaping () -> HomeViewModel,
         call: @autoclosure @escaping () -> CallViewModel, lock: LockViewModel) {
        _model = StateObject(wrappedValue: model())
        _call = StateObject(wrappedValue: call())
        self.lock = lock
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(model.status, systemImage: "antenna.radiowaves.left.and.right")
                    if let notice = model.notice {
                        Text(notice).font(.footnote).foregroundStyle(.orange)
                            .onTapGesture { model.session.notice = nil }
                    }
                }
                Section("Everyone") {
                    NavigationLink(value: ChatMessage.publicChat) {
                        Label("Public channel (not private)", systemImage: "megaphone")
                    }
                }
                Section("Reachable people") {
                    ForEach(model.peers) { peer in
                        row(peer.id, name: peer.name, detail: model.route(peer))
                    }
                }
                if !model.offlineChats.isEmpty {
                    Section("Out of range") {
                        ForEach(model.offlineChats, id: \.self) { id in
                            row(id, name: model.name(id), detail: "Offline")
                        }
                    }
                }
            }
            .navigationTitle("MeshTalk")
            .navigationDestination(for: String.self) { chatID in
                ChatView(model: ChatViewModel(session: model.session, chatID: chatID))
            }
            .toolbar {
                NavigationLink {
                    SettingsView(model: SettingsViewModel(session: model.session), lock: lock)
                } label: {
                    Image(systemName: "gearshape")
                }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { model.session.callState != .idle }, set: { _ in })) {
            CallView(model: call)
        }
    }

    private func row(_ id: NodeID, name: String, detail: String) -> some View {
        NavigationLink(value: id) {
            VStack(alignment: .leading) {
                HStack {
                    Text(name)
                    if model.isVerified(id) {
                        Image(systemName: "checkmark.shield.fill").foregroundStyle(.green)
                    }
                }
                Text("\(detail) · ID \(String(id.prefix(8)))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
