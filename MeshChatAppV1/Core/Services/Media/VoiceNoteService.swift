import AVFoundation

/// Records short voice notes (max 60 s, small enough to cross relays) and plays them.
final class VoiceNoteService {
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?

    func startRecording() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try audio.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("note-\(UUID().uuidString).m4a")
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 24_000,
        ])
        guard recorder.record(forDuration: 60) else { throw CocoaError(.featureUnsupported) }
        self.recorder = recorder
    }

    /// Returns the recording and removes the temporary file.
    func stopRecording() -> Data? {
        guard let recorder else { return nil }
        recorder.stop()
        self.recorder = nil
        defer { try? FileManager.default.removeItem(at: recorder.url) }
        return try? Data(contentsOf: recorder.url)
    }

    func play(_ url: URL) {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }
}
