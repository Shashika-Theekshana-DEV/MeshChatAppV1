import SwiftUI

struct VerifyView: View {
    @StateObject private var model: VerifyViewModel

    init(model: @autoclosure @escaping () -> VerifyViewModel) {
        _model = StateObject(wrappedValue: model())
    }

    var body: some View {
        List {
            if let safetyNumber = model.safetyNumber {
                Section("Safety number") {
                    Text(safetyNumber)
                        .font(.title2.monospaced())
                }
                Section {
                    Text("Meet face to face. If both phones show the same number, turn this on.")
                    Toggle("Verified", isOn: Binding(
                        get: { model.isVerified },
                        set: { model.isVerified = $0 }
                    ))
                }
            } else {
                Text("This person must be in range to show the safety number.")
            }
            Section("User ID") {
                Text(model.peerID)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("Verify")
    }
}
