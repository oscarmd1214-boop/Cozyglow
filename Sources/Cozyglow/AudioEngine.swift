import Foundation
import ScreenCaptureKit
import AVFoundation
import Combine

/// Capture le son du système via ScreenCaptureKit et publie un niveau 0...1.
/// Rien n'est enregistré : seul le niveau instantané est calculé puis jeté.
final class AudioEngine: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate {
    @Published var level: CGFloat = 0

    private var stream: SCStream?
    private var running = false
    private var smoothed: CGFloat = 0
    private let sampleQueue = DispatchQueue(label: "app.cozyglow.audio")

    func start() {
        guard !running else { return }
        running = true
        Task { await self.setup() }
    }

    func stop() {
        running = false
        stream?.stopCapture { _ in }
        stream = nil
        DispatchQueue.main.async { self.level = 0 }
        smoothed = 0
    }

    @available(macOS 13.0, *)
    private func setup() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false,
                                                                               onScreenWindowsOnly: false)
            guard let display = content.displays.first else { running = false; return }

            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 44100
            config.channelCount = 2
            // Dimensions minimales obligatoires même en audio seul.
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

            let s = SCStream(filter: filter, configuration: config, delegate: self)
            try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
            try await s.startCapture()
            self.stream = s
        } catch {
            NSLog("Cozyglow: audio capture indisponible (\(error.localizedDescription))")
            running = false
            DispatchQueue.main.async { self.level = 0 }
        }
    }

    // MARK: SCStreamOutput
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .audio, running else { return }
        guard let rms = Self.rms(from: sampleBuffer) else { return }

        // Compression douce + lissage pour un rendu agréable.
        let scaled = min(1.0, CGFloat(rms) * 6.0)
        smoothed = smoothed * 0.8 + scaled * 0.2
        let out = smoothed
        DispatchQueue.main.async { self.level = out }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("Cozyglow: audio stream arrêté (\(error.localizedDescription))")
        running = false
    }

    // MARK: RMS d'un CMSampleBuffer audio (Float32)
    private static func rms(from sampleBuffer: CMSampleBuffer) -> Float? {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return nil }
        var lengthAtOffset = 0
        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0,
                                          lengthAtOffsetOut: &lengthAtOffset,
                                          totalLengthOut: &totalLength,
                                          dataPointerOut: &dataPointer) == kCMBlockBufferNoErr,
              let ptr = dataPointer else { return nil }

        let count = totalLength / MemoryLayout<Float32>.size
        guard count > 0 else { return nil }

        var sum: Float = 0
        ptr.withMemoryRebound(to: Float32.self, capacity: count) { floats in
            for i in 0..<count {
                let v = floats[i]
                if v.isFinite { sum += v * v }
            }
        }
        return (sum / Float(count)).squareRoot()
    }
}
