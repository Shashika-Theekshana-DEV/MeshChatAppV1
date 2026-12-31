import SwiftUI
import MeshCore

struct SettingsView: View {
    @StateObject private var model: SettingsViewModel
    private let lock: LockViewModel
    @State private var confirmWipe = false

    init(model: @autoclosure @escaping () -> SettingsViewModel, lock: LockViewModel) {
        _model = StateObject(wrappedValue: model())
        self.lock = lock
    }

    var body: some View {
        List {
            Section("My user ID") {
                Text(model.myID).font(.footnote.monospaced()).textSelection(.enabled)
            }
            Section("Mesh telemetry") {
                LabeledContent("Packets received", value: "\(model.stats.received)")
                LabeledContent("Delivered to me", value: "\(model.stats.delivered)")
                LabeledContent("Relayed for others", value: "\(model.stats.relayed)")
                LabeledContent("Duplicates dropped", value: "\(model.stats.duplicates)")
                LabeledContent("Rejected", value: "\(model.stats.rejected)")
                LabeledContent("Rate limited", value: "\(model.stats.rateLimited)")
            }
            Section {
                Button("Lock now") { lock.lock() }
                Button("Erase all data and identity", role: .destructive) { confirmWipe = true }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("This cannot be undone.", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) { lock.wipeEverything() }
        }
    }
}
