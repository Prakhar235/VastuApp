import AVFoundation
import SwiftUI

/// A tap-to-record voice note for the chat. Unlike CallerListener it doesn't
/// stop when the user pauses: it records until stop() (send) or cancel(),
/// then hands the whole recording over as a 16 kHz mono WAV for
/// VastuAgent.transcribe. Same limits as Android's VoiceRecorder.
@MainActor
final class VoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    /// Seconds recorded so far.
    @Published private(set) var seconds = 0
    /// Mic loudness, 0…1, for the wave bars.
    @Published private(set) var level: CGFloat = 0

    var onRecorded: ((Data) -> Void)?
    var onTooShort: (() -> Void)?

    private static let sampleRate = 16_000.0
    private static let maxSamples = 60 * 16_000 // cap a voice note at ~60 s
    private static let minSamples = 7_200 // under ~0.45 s is a mis-tap, not a question

    private let engine = AVAudioEngine()
    private var samples: [Int16] = []

    /// Asks for the mic if needed, then starts. `onDenied` runs if it's refused.
    func start(onDenied: @escaping () -> Void) {
        guard !isRecording else { return }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                if granted { self.begin() } else { onDenied() }
            }
        }
    }

    private func begin() {
        guard !isRecording else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0,
              let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.sampleRate, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: inFormat, to: outFormat) else { return }
        samples = []
        seconds = 0
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] buffer, _ in
            guard let chunk = CallerListener.convert(buffer, with: converter, to: outFormat) else { return }
            var sum = 0.0
            for s in chunk { sum += Double(s) * Double(s) }
            let rms = (sum / Double(max(chunk.count, 1))).squareRoot()
            DispatchQueue.main.async { self?.append(chunk, rms: rms) }
        }
        engine.prepare()
        do {
            try engine.start()
            isRecording = true
        } catch {
            input.removeTap(onBus: 0)
            print("VoiceRecorder: couldn't start the mic: \(error)")
        }
    }

    private func append(_ chunk: [Int16], rms: Double) {
        guard isRecording else { return }
        samples += chunk
        level = CGFloat(min(1, rms / 3000))
        seconds = samples.count / Int(Self.sampleRate)
        if samples.count >= Self.maxSamples { stop() }
    }

    /// Stops and sends what was said.
    func stop() {
        guard isRecording else { return }
        let recorded = samples
        finish()
        if recorded.count < Self.minSamples { onTooShort?() } else { onRecorded?(CallerListener.toWav([recorded])) }
    }

    /// Stops and throws the recording away.
    func cancel() {
        guard isRecording else { return }
        finish()
    }

    private func finish() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRecording = false
        samples = []
        seconds = 0
        level = 0
    }
}
