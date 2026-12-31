import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import MeshCore 

struct ChatView: View {
    @StateObject private var model: ChatViewModel
    @State private var photo: PhotosPickerItem?
    @State private var importingFile = false

    init(model: @autoclosure @escaping () -> ChatViewModel) {
        _model = StateObject(wrappedValue: model())
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.messages) { message in
                        MessageBubble(message: message,
                                      attachmentURL: model.attachmentURL(for: message),
                                      mine: model.isMine(message),
                                      play: { model.play(message) },
                                      retry: { model.retry(message) })
                            .id(message.id)
                    }
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: model.messages.count) {
                if let last = model.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom) { inputBar }
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.isPublic {
                Button { model.startCall(video: false) } label: { Image(systemName: "phone") }
                    .disabled(model.peer == nil)
                Button { model.startCall(video: true) } label: { Image(systemName: "video") }
                    .disabled(model.peer?.isDirect != true)
                NavigationLink {
                    VerifyView(model: model.makeVerifyViewModel())
                } label: {
                    Image(systemName: "checkmark.shield")
                }
            }
        }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { model.sendFile(url) }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            item.loadTransferable(type: Data.self) { result in
                DispatchQueue.main.async {
                    if case .success(let data?) = result { model.sendPhoto(data) }
                }
            }
        }
    }

    private var inputBar: some View {
        VStack(spacing: 4) {
            if let notice = model.notice {
                Text(notice).font(.caption).foregroundStyle(.orange)
                    .onTapGesture { model.dismissNotice() }
            }
            HStack(spacing: 12) {
                if !model.isPublic {
                    PhotosPicker(selection: $photo, matching: .images) { Image(systemName: "photo") }
                    Button { importingFile = true } label: { Image(systemName: "paperclip") }
                    Button { model.toggleRecording() } label: {
                        Image(systemName: model.isRecording ? "stop.circle.fill" : "mic")
                            .foregroundStyle(model.isRecording ? Color.red : Color.accentColor)
                    }
                }
                TextField("Message", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Button { model.send() } label: { Image(systemName: "paperplane.fill") }
                    .disabled(model.draft.isEmpty)
            }
        }
        .padding(10)
        .background(.bar)
    }
}
