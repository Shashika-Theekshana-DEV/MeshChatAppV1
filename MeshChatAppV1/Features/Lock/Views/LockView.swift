import SwiftUI

struct LockView: View {
    @ObservedObject var model: LockViewModel

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield.fill").font(.system(size: 64)).foregroundStyle(.tint)
            Text("MeshTalk").font(.largeTitle.bold())
            Text("Offline, end-to-end encrypted chat").foregroundStyle(.secondary)
            TextField("Your nickname", text: $model.displayName)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.go)
                .onSubmit { model.unlock() }
            Button("Unlock") { model.unlock() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canUnlock)
            if let error = model.errorText {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding(32)
    }
}
