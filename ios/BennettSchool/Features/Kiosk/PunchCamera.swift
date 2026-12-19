import AVFoundation
import CoreImage
import ImageIO

/// Keeps the front camera running while the kiosk is unlocked so each punch
/// can grab a still instantly and silently. If the camera is unavailable or
/// permission is denied, captures return nil and punches proceed without one.
final class PunchCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "com.bscdecatur.portal.punch-camera")
    private let context = CIContext()

    // Touched only on `queue`.
    private var configured = false
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var latestFrame: CVPixelBuffer?
    private var latestFrameTime = Date.distantPast

    /// A frame older than this is treated as stale and never uploaded.
    private let maxFrameAge: TimeInterval = 2

    func start() async {
        let granted: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: granted = true
        case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .video)
        default: granted = false
        }
        guard granted else { return }

        queue.async {
            self.configureIfNeeded()
            if self.configured && !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.latestFrame = nil
            self.latestFrameTime = .distantPast
        }
    }

    /// The most recent camera frame as a JPEG, or nil if none is fresh.
    func captureJPEG() async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let frame = self.latestFrame,
                      Date().timeIntervalSince(self.latestFrameTime) <= self.maxFrameAge,
                      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                    continuation.resume(returning: nil)
                    return
                }
                let data = self.context.jpegRepresentation(
                    of: CIImage(cvPixelBuffer: frame),
                    colorSpace: colorSpace,
                    options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.8]
                )
                continuation.resume(returning: data)
            }
        }
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device) else { return }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        guard session.canAddInput(input), session.canAddOutput(output) else { return }
        session.addInput(input)

        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)

        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        configured = true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Keep frames upright however the device is mounted.
        if let angle = rotation?.videoRotationAngleForHorizonLevelCapture,
           connection.videoRotationAngle != angle,
           connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        latestFrame = CMSampleBufferGetImageBuffer(sampleBuffer)
        latestFrameTime = Date()
    }
}
