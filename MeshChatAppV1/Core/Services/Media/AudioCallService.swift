import AVFoundation

/// Captures the microphone and plays the other person, as 16 kHz mono in 40 ms frames.
/// Apple voice processing gives echo cancellation and noise reduction.
final class AudioCallService {
    private static let sampleRate = 16_000.0
    private static let frameBytes = 1280          // 40 ms of 16-bit mono

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var pendingBytes = Data()             // touched only by the audio tap
    private var queuedBuffers = 0                 // touched only on main
    var isMuted = false                           // touched only on main
    var onFrame: ((Data) -> Void)?                // delivered on main
    private var speaker = false
    private var observers: [NSObjectProtocol] = []

    private let playFormat = AVAudioFormat(standardFormatWithSampleRate: AudioCallService.sampleRate,
                                           channels: 1)!

    func start(speaker: Bool) throws {
        stop()
        self.speaker = speaker
        observe()
        let audio = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.allowBluetooth]
        if speaker { options.insert(.defaultToSpeaker) }
        try audio.setCategory(.playAndRecord, mode: .voiceChat, options: options)
        try audio.setActive(true)

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        try engine.inputNode.setVoiceProcessingEnabled(true)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)

        let hardware = engine.inputNode.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: hardware.sampleRate,
                                       channels: 1, interleaved: false),
              let wire = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.sampleRate,
                                       channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: mono, to: wire)
        else { throw CocoaError(.featureUnsupported) }

        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: hardware) { [weak self] buffer, _ in
            self?.capture(buffer, mono: mono, wire: wire, converter: converter)
        }
        engine.prepare()
        try engine.start()
        player.play()
        self.engine = engine
        self.player = player
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard engine != nil else { return }
        stopEngine()
        isMuted = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// A phone call or plugging in headphones stops the engine; start it again.
    private func observe() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) {
                [weak self] note in
                // Restart only if the change really stopped the engine, to avoid a restart loop.
                guard let self, let engine = self.engine, (note.object as? AVAudioEngine) === engine,
                      !engine.isRunning else { return }
                self.restart()
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) {
                [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if raw == AVAudioSession.InterruptionType.ended.rawValue { self?.restart() }
            },
        ]
    }

    private func restart() {
        let muted = isMuted
        stopEngine()
        try? start(speaker: speaker)
        isMuted = muted
    }

    private func stopEngine() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        player?.stop()
        engine.stop()
        self.engine = nil
        player = nil
        pendingBytes = Data()
        queuedBuffers = 0
    }

    func play(_ frame: Data) {
        let count = frame.count / 2
        // Skip frames if we fall behind, so delay never grows during the call.
        guard let player, queuedBuffers < 8, count > 0, count <= 4000,
              let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(count)),
              let out = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        frame.withUnsafeBytes { raw in
            for i in 0..<count {
                out[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768
            }
        }
        queuedBuffers += 1
        player.scheduleBuffer(buffer) { [weak self] in
            DispatchQueue.main.async { if let self, self.queuedBuffers > 0 { self.queuedBuffers -= 1 } }
        }
    }

    private func capture(_ input: AVAudioPCMBuffer, mono: AVAudioFormat, wire: AVAudioFormat,
                         converter: AVAudioConverter) {
        // Voice processing can report several channels; channel 0 is the processed microphone.
        guard let source = input.floatChannelData,
              let single = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: input.frameLength) else { return }
        single.frameLength = input.frameLength
        single.floatChannelData![0].update(from: source[0], count: Int(input.frameLength))

        let capacity = AVAudioFrameCount(Double(input.frameLength) * wire.sampleRate / mono.sampleRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return single
        }
        guard error == nil, let samples = output.int16ChannelData?[0] else { return }
        pendingBytes.append(Data(bytes: samples, count: Int(output.frameLength) * 2))

        while pendingBytes.count >= Self.frameBytes {
            let frame = Data(pendingBytes.prefix(Self.frameBytes))
            pendingBytes.removeFirst(Self.frameBytes)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isMuted else { return }
                self.onFrame?(frame)
            }
        }
    }
}
