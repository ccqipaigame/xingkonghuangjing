import AVFoundation
import Combine
import CoreVideo
import Foundation

final class CameraService: NSObject, ObservableObject {
    let session = AVCaptureSession()
    var onFrame: ((CVPixelBuffer) -> Void)?

    private let sessionQueue = DispatchQueue(label: "stage.camera.session")
    private let frameQueue = DispatchQueue(label: "stage.camera.frames")
    private var configured = false
    private var device: AVCaptureDevice?
    private var fastShutter = true

    private let targetFrameRate = 60.0
    private let fastShutterDuration = CMTime(value: 1, timescale: 250)

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted { self?.configureAndStart() }
            }
        default:
            break
        }
    }

    func stop() {
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func setFastShutter(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.fastShutter = enabled
            self.applyShutter()
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                do { try self.configureSession() } catch {
                    print("[StarShow] 相机配置失败：\(error)")
                    return
                }
                self.configureHighFrameRate()
                self.applyShutter()
                self.configured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1280x720

        guard let device = AVCaptureDevice.default(
            .builtInWideAngleCamera, for: .video, position: .back
        ) else { throw CameraError.noCamera }
        self.device = device

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.inputRejected }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String:
                kCVPixelFormatType_32BGRA
        ]
        output.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(output) else { throw CameraError.outputRejected }
        session.addOutput(output)
        output.connection(with: .video)?.videoOrientation = .portrait
    }

    /// Switch to a 1280x720 format that supports the target frame rate. A card
    /// in a normal-speed riffle is visible for only a few 30 fps frames.
    private func configureHighFrameRate() {
        guard let device else { return }
        let format = device.formats.first { format in
            let size = CMVideoFormatDescriptionGetDimensions(
                format.formatDescription
            )
            guard size.width == 1280, size.height == 720 else { return false }
            return format.videoSupportedFrameRateRanges.contains {
                $0.maxFrameRate >= self.targetFrameRate
            }
        }
        guard let format else {
            print("[StarShow] 未找到 720p \(Int(targetFrameRate))fps 格式，保持默认帧率")
            return
        }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            let frameDuration = CMTime(
                value: 1, timescale: CMTimeScale(targetFrameRate)
            )
            device.activeVideoMinFrameDuration = frameDuration
            device.activeVideoMaxFrameDuration = frameDuration
            device.unlockForConfiguration()
            session.connections.forEach { connection in
                if connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
            }
            print("[StarShow] 相机帧率设为 \(Int(targetFrameRate))fps")
        } catch {
            print("[StarShow] 设置帧率失败：\(error)")
        }
    }

    /// Auto exposure stays on; only the longest allowed exposure is capped so
    /// ISO compensates instead of the shutter smearing a moving card.
    private func applyShutter() {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if fastShutter {
                device.activeMaxExposureDuration = CMTimeMaximum(
                    fastShutterDuration, device.activeFormat.minExposureDuration
                )
            } else {
                device.activeMaxExposureDuration = .invalid
            }
            device.unlockForConfiguration()
            print("[StarShow] 高速快门：\(fastShutter ? "开" : "关")")
        } catch {
            print("[StarShow] 设置快门失败：\(error)")
        }
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(buffer)
    }
}

private enum CameraError: Error {
    case noCamera, inputRejected, outputRejected
}
