import AVFoundation
import CoreImage
import ImageIO

/// Front camera, scaled down to about 320 px wide JPEG at 10 frames per second.
final class VideoCallService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "meshtalk.camera")
    private let capture = AVCaptureSession()
    private let context = CIContext()
    private var configured = false        // touched only on `queue`
    private var lastFrame = Date.distantPast
    var onFrame: ((Data) -> Void)?        // delivered on main

    func start() {
        queue.async {
            if !self.configured { self.configure() }
            if self.configured && !self.capture.isRunning { self.capture.startRunning() }
        }
    }

    func stop() {
        queue.async { if self.capture.isRunning { self.capture.stopRunning() } }
    }

    private func configure() {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: camera) else { return }
        capture.beginConfiguration()
        defer { capture.commitConfiguration() }
        capture.sessionPreset = .vga640x480
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard capture.canAddInput(input), capture.canAddOutput(output) else { return }
        capture.addInput(input)
        capture.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        configured = true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard Date().timeIntervalSince(lastFrame) >= 0.1,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = Date()
        let image = CIImage(cvPixelBuffer: pixels)
        let scale = 320 / image.extent.width
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = context.jpegRepresentation(
            of: small, colorSpace: CGColorSpaceCreateDeviceRGB(), options: [quality: 0.4]) else { return }
        DispatchQueue.main.async { self.onFrame?(jpeg) }
    }
}
