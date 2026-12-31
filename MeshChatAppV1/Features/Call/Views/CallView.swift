import SwiftUI
import UIKit

struct CallView: View {
    @ObservedObject var model: CallViewModel

    var body: some View {
        VStack(spacing: 24) {
            Text(model.name).font(.largeTitle.bold())
            Text(model.identityLine).font(.footnote.monospaced())
            Text(model.status).foregroundStyle(.secondary)

            if model.isVideo {
                ZStack(alignment: .bottomTrailing) {
                    frame(model.remoteVideo)
                    frame(model.localVideo).frame(width: 100, height: 130).padding(8)
                }
            } else {
                Spacer()
                Image(systemName: "person.circle.fill").font(.system(size: 120))
            }
            Spacer()

            HStack(spacing: 50) {
                if model.isIncomingRinging {
                    button("phone.fill", color: .green) { model.accept() }
                } else {
                    button(model.isMuted ? "mic.slash.fill" : "mic.fill", color: .gray) { model.toggleMute() }
                }
                button("phone.down.fill", color: .red) { model.hangUp() }
            }
        }
        .padding()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private func frame(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16))
        } else {
            RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.2))
        }
    }

    private func button(_ icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title).foregroundStyle(.white)
                .frame(width: 72, height: 72).background(color, in: Circle())
        }
    }
}
