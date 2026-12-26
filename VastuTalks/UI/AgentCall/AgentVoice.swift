import AVFoundation
import FirebaseAuth

/// Anayra's spoken voice. She normally speaks with a human-sounding voice
/// made on the server by the anayraVoice Cloud Function (functions/voice.js
/// on the Android branch), fetched a sentence or two at a time so she
/// starts quickly. When that can't be reached, the system's built-in
/// text-to-speech takes over so she is never silent. `isSpeaking` lets the
/// call screen keep the mic closed so she doesn't hear herself. Use from
/// the main thread.
///
/// Each utterance also gets a generous timeout, so a synthesizer that
/// never reports "done" can't leave her stuck "speaking" (which would
/// keep the mic closed forever).
final class AgentVoice: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private(set) var isSpeaking = false {
        didSet { if isSpeaking != oldValue { onSpeakingChanged?(isSpeaking) } }
    }
    var onSpeakingChanged: ((Bool) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var pending: [ObjectIdentifier: DispatchWorkItem] = [:]
    private let voice = AVSpeechSynthesisVoice(language: "en-IN") ?? AVSpeechSynthesisVoice(language: "en-US")
    private let hindiVoice = AVSpeechSynthesisVoice(language: "hi-IN")

    /// Replies being spoken or waiting their turn.
    private var replies: [UUID: Task<Void, Never>] = [:]
    private var lastReply: Task<Void, Never>?
    private var downloads: [Task<Data?, Never>] = []
    private var player: AVAudioPlayer?
    private var playbackEnded: CheckedContinuation<Void, Never>?
    private var useDeviceUntil = Date.distantPast

    private static let endpoint = URL(string: "https://asia-south1-vastu-app-1075f.cloudfunctions.net/anayraVoice")!

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ reply: String) {
        let text = reply.replacingOccurrences(of: "**", with: "") // highlighting is for the chat; don't read it out
        // Hindi replies are in Devanagari, which the English voice can't read.
        let isHindi = text.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) }
        let id = UUID()
        let previous = lastReply
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self = self, !Task.isCancelled else { return }
            await self.sayAll(Self.speechPieces(text), isHindi: isHindi)
            self.replies.removeValue(forKey: id)
            self.updateSpeaking()
        }
        replies[id] = task
        lastReply = task
        updateSpeaking()
    }

    @MainActor
    private func sayAll(_ pieces: [String], isHindi: Bool) async {
        guard !pieces.isEmpty else { return }
        // After a failure stay with the phone's voice for a while, rather
        // than making every reply wait and switching voices back and forth.
        if Date() < useDeviceUntil {
            await sayOnDevice(pieces.joined(separator: " "), isHindi: isHindi)
            return
        }
        var next: Task<Data?, Never>? = download(pieces[0], isHindi: isHindi)
        for i in pieces.indices {
            let audio = await next?.value
            if Task.isCancelled { return }
            guard let audio = audio, let player = try? AVAudioPlayer(data: audio) else {
                useDeviceUntil = Date().addingTimeInterval(60)
                await sayOnDevice(pieces[i...].joined(separator: " "), isHindi: isHindi)
                return
            }
            // Fetch the next piece while this one plays.
            next = i + 1 < pieces.count ? download(pieces[i + 1], isHindi: isHindi) : nil
            await play(player)
            if Task.isCancelled { return }
        }
        downloads.removeAll()
    }

    private func download(_ text: String, isHindi: Bool) -> Task<Data?, Never> {
        let task = Task<Data?, Never> {
            do {
                guard let user = Auth.auth().currentUser else { return nil }
                var request = URLRequest(url: Self.endpoint, timeoutInterval: 8)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let token = try await user.getIDToken()
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text, "lang": isHindi ? "hi" : "en"])
                let (data, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code != 200 { print("AgentVoice: anayraVoice HTTP \(code)") }
                return code == 200 ? data : nil
            } catch {
                print("AgentVoice: natural voice failed: \(error)")
                return nil
            }
        }
        downloads.append(task)
        return task
    }

    /// Plays one piece and returns when it ends or is stopped.
    @MainActor
    private func play(_ player: AVAudioPlayer) async {
        Self.prepareAudio()
        player.delegate = self
        self.player = player
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            playbackEnded = done
            guard player.play() else { endPlayback(of: player); return }
            // A phone call can pause playback without it ever "finishing".
            DispatchQueue.main.asyncAfter(deadline: .now() + player.duration + 2) { [weak self] in
                self?.endPlayback(of: player)
            }
        }
    }

    private func endPlayback(of ended: AVAudioPlayer) {
        guard ended === player else { return }
        ended.stop()
        player = nil
        let done = playbackEnded
        playbackEnded = nil
        done?.resume()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.endPlayback(of: player) }
    }

    /// Speaks with the system voice and returns once it's been said.
    @MainActor
    private func sayOnDevice(_ text: String, isHindi: Bool) async {
        speakOnDevice(text, isHindi: isHindi)
        while !pending.isEmpty && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Splits a reply at sentence ends: a short first piece so she starts soon, longer ones after.
    static func speechPieces(_ text: String) -> [String] {
        let marked = text.replacingOccurrences(of: "([.!?।])\\s+", with: "$1\n", options: .regularExpression)
        var pieces: [String] = []
        var current = ""
        for line in marked.components(separatedBy: .newlines) {
            let sentence = line.trimmingCharacters(in: .whitespaces)
            if sentence.isEmpty { continue }
            current += current.isEmpty ? sentence : " " + sentence
            if current.count >= (pieces.isEmpty ? 40 : 200) {
                pieces.append(current)
                current = ""
            }
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private func updateSpeaking() { isSpeaking = !replies.isEmpty || !pending.isEmpty }

    private func speakOnDevice(_ text: String, isHindi: Bool) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = isHindi ? (hindiVoice ?? voice) : voice
        let id = ObjectIdentifier(utterance)
        let timeout = DispatchWorkItem { [weak self] in self?.finished(id) }
        pending[id] = timeout
        updateSpeaking()
        Self.prepareAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4 + Double(text.count) * 0.12, execute: timeout)
        synthesizer.speak(utterance)
    }

    /// Makes sure she can be heard. The default audio setting follows the
    /// ring/silent switch, so with the phone on silent (as most are) her
    /// voice in the chat screen was muted. A call already uses playAndRecord,
    /// which plays through the speaker either way; leave that alone.
    private static func prepareAudio() {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord && session.category != .playback {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        }
        try? session.setActive(true)
    }

    func stop() {
        replies.values.forEach { $0.cancel() }
        replies.removeAll()
        downloads.forEach { $0.cancel() }
        downloads.removeAll()
        if let player = player { endPlayback(of: player) }
        synthesizer.stopSpeaking(at: .immediate)
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
        updateSpeaking()
    }

    private func finished(_ id: ObjectIdentifier) {
        pending.removeValue(forKey: id)?.cancel()
        updateSpeaking()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { self.finished(id) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { self.finished(id) }
    }
}
