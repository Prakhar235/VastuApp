import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI

/// The text chat with Anayra: the same agent as the call (VastuAgent in
/// chat mode, so she writes fuller answers instead of speaking), in
/// English or Hindi (the switch in the header). A photo shared here — from
/// the camera or the gallery — comes back marked up with a numbered list
/// of what she found; a home scan (RoomScanView) arrives through
/// RoomScanHandoff with its marked photo and read.
///
/// Her replies name the classical texts behind the advice, can look up web
/// pages that back it up, take thumbs up/down or a report, and are read
/// aloud. The chat is saved on the phone (AgentChatStore) as it goes, and
/// picked up again next time — both the messages and what the model
/// remembers. A call with her continues this chat and saves back into it.
@MainActor
final class AgentChatViewModel: ObservableObject {
    @Published private(set) var messages: [AgentChatMessage] = []
    @Published private(set) var pendingTurns = 0
    /// True while a question is held back because there's no internet.
    @Published private(set) var waitingForInternet = false
    var isTyping: Bool { pendingTurns > 0 && !waitingForInternet }
    @Published var input = ""
    /// False until the saved chat has been read, so nothing typed gets mixed into it.
    @Published private(set) var isLoaded = false
    @Published var photoToReview: CapturedPhoto?
    @Published var videoToReview: CapturedVideo?
    @Published var mediaSource: MediaSource?
    @Published var toast: String?
    /// Thumbs up/down or "reported" per reply, by message id (this visit only).
    @Published private(set) var feedback: [Int: String] = [:]
    /// Replies whose web search is running, and ones where it found nothing.
    @Published private(set) var searchingLinks: Set<Int> = []
    @Published private(set) var noLinksFound: Set<Int> = []
    /// True while a recorded voice note is being turned into text.
    @Published private(set) var transcribing = false
    /// Every new reply, for the screen to read aloud as well as show.
    let spokenReplies = PassthroughSubject<String, Never>()

    private let store = AgentChatStore()
    private var agent = VastuAgent(mode: .chat)
    /// Bumped by startNewChat(), so a reply still on its way to the old chat is dropped.
    private var chatGeneration = 0
    private var savedMarkable: [UIImage] = []
    private var nextId = 0
    private var turnChain: Task<Void, Never>?
    private var saveChain: Task<Void, Never>?
    private var handoff: AnyCancellable?
    private var callSaves: AnyCancellable?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        Task {
            let store = self.store
            let saved = await Task.detached { store.load() }.value
            if let saved = saved, !saved.messages.isEmpty {
                await show(saved)
                isLoaded = true
                // Questions she never got to (the chat was closed while offline): answer them now.
                let trailing = saved.messages.reversed().prefix { $0.sender == .user && $0.image == nil }.reversed()
                for m in trailing { ask(m.text) { [agent] in await agent.reply(m.text) } }
            } else {
                isLoaded = true
                ask(nil) { [agent] in await agent.greet() }
            }
            handoff = RoomScanHandoff.shared.$pending.compactMap { $0 }.receive(on: DispatchQueue.main).sink { [weak self] _ in
                if let scan = RoomScanHandoff.shared.take() { self?.addRoomScan(scan) }
            }
        }
        // A call started from this chat added to it: pick that up for when they come back.
        callSaves = AgentChatStore.callSaves.sink { [weak self] in self?.reloadAfterCall() }
    }

    private func show(_ saved: AgentChatStore.Saved) async {
        messages = saved.messages
        nextId = (saved.messages.map(\.id).max() ?? -1) + 1
        await agent.restore(historyJson: saved.history, images: saved.markable)
        savedMarkable = saved.markable
    }

    private func reloadAfterCall() {
        enqueue { [self] in
            let store = self.store
            guard let saved = await Task.detached(operation: { store.load() }).value else { return }
            chatGeneration += 1 // drop a reply still on its way to the chat as it was
            await show(saved)
        }
    }

    /// Runs one step at a time, in order (agent turns and room scans).
    private func enqueue(_ step: @escaping @MainActor () async -> Void) {
        let previous = turnChain
        turnChain = Task {
            await previous?.value
            await step()
        }
    }

    /// Puts a finished home scan into the chat and into her memory of it.
    private func addRoomScan(_ scan: RoomScanHandoff.Scan) {
        let generation = chatGeneration
        enqueue { [self] in
            guard generation == chatGeneration, let first = scan.walls.first else { return }
            await agent.attachRoomScan(walls: scan.walls, analysis: scan.analysis)
            add(tr("I scanned my \(scan.analysis.room.lowercased()) with a video", "मैंने वीडियो से अपना \(scan.analysis.room) स्कैन किया"),
                .user, image: first.image.scaledDown(toMaxSide: 480))
            let photo = scan.analysis.findings.first?.photo ?? 0
            store.saveReport(messageId: nextId, walls: scan.walls, analysis: scan.analysis)
            add(scan.analysis.asText(), .agent,
                image: scan.analysis.markedPhoto(walls: scan.walls, photo: photo)?.scaledDown(toMaxSide: 1024), hasReport: true)
        }
    }

    /// Clears the chat (on screen and on the phone) and has her greet afresh.
    func startNewChat() {
        chatGeneration += 1
        store.clear()
        messages = []
        nextId = 0
        savedMarkable = []
        agent = VastuAgent(mode: .chat)
        ask(nil) { [agent] in await agent.greet() }
    }

    private func add(_ text: String, _ sender: ChatSender, image: UIImage? = nil, hasReport: Bool = false,
                     sources: [String] = [], question: String = "") {
        messages.append(AgentChatMessage(id: nextId, text: text, sender: sender, image: image, hasReport: hasReport,
                                         sources: sources, question: question))
        nextId += 1
        save()
    }

    private func save() {
        let snapshot = messages
        let agent = self.agent
        let previous = saveChain
        saveChain = Task {
            await previous?.value
            let images = await agent.markable
            let history = await agent.exportHistory()
            let unchanged = images.count == savedMarkable.count && zip(images, savedMarkable).allSatisfy { $0 === $1 }
            if !unchanged {
                store.saveMarkable(images)
                savedMarkable = images
            }
            store.save(messages: snapshot, history: history, markableCount: images.count)
        }
    }

    /// Runs one agent turn at a time, posting her reply (and marked photo) to
    /// the chat and handing it to spokenReplies. `question` is kept with the
    /// reply for its "Show web sources" search.
    private func ask(_ question: String?, _ request: @escaping () async -> AgentTurn) {
        let generation = chatGeneration
        pendingTurns += 1
        enqueue { [weak self] in
            // Offline: keep the question and answer it when the internet is back (the greeting has a
            // canned one). Gives up if the chat is closed (it's asked again next time) or started afresh.
            while question != nil, !Connectivity.shared.online, self?.chatGeneration == generation {
                self?.waitingForInternet = true
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard let self = self else { return }
            self.waitingForInternet = false
            if generation == self.chatGeneration {
                let turn = await request()
                if generation == self.chatGeneration {
                    self.add(turn.chatText, .agent, image: turn.markedPhoto, sources: turn.sources, question: question ?? "")
                    self.spokenReplies.send(turn.chatText)
                }
            }
            self.pendingTurns -= 1
        }
    }

    func sendTyped() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, isLoaded else { return }
        input = ""
        send(text)
    }

    private func send(_ text: String) {
        add(text, .user)
        ask(text) { [agent] in await agent.reply(text) }
    }

    /// Turns a recorded voice note (16 kHz WAV) into text and sends it.
    func sendVoice(_ wav: Data) {
        guard isLoaded else { return }
        transcribing = true
        Task {
            let text = await agent.transcribe(wav)
            transcribing = false
            if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { send(text) }
            else { toast = tr("Couldn't catch that — try again.", "सुनाई नहीं दिया — फिर से बोलें।") }
        }
    }

    func toggleFeedback(_ messageId: Int, _ value: String) {
        if feedback[messageId] == value { feedback[messageId] = nil } else { feedback[messageId] = value }
    }

    /// "Report this answer": goes to the team (Firestore answerReports). A
    /// reply reported as harmful gets Anayra's safety note straight after it.
    func reportAnswer(_ messageId: Int, reason: String, note: String) {
        guard let message = messages.first(where: { $0.id == messageId }) else { return }
        feedback[messageId] = "reported"
        if let uid = Auth.auth().currentUser?.uid {
            Firestore.firestore().collection("answerReports").addDocument(data: [
                "uid": uid,
                "reason": reason,
                "note": String(note.prefix(900)),
                "question": String(message.question.prefix(1000)),
                "answer": String(message.text.prefix(5000)),
                "language": AgentLanguagePref.isHindi ? "hi" : "en",
                "createdAt": FieldValue.serverTimestamp()
            ]) { error in if let error = error { print("AgentChat: couldn't send the report: \(error)") } }
        }
        if reason == "harm" {
            add(tr("Thanks for flagging that. Please don’t make any structural or electrical changes based on my earlier answer. Check with a qualified engineer before any such change. A verified Vastu expert can also review your home with you.",
                   "इसे बताने के लिए धन्यवाद। मेरे पिछले जवाब के आधार पर कोई भी ढाँचागत या बिजली से जुड़ा बदलाव न करें। ऐसे किसी भी बदलाव से पहले किसी योग्य इंजीनियर से सलाह लें। एक सत्यापित वास्तु विशेषज्ञ भी आपके घर की समीक्षा कर सकते हैं।"),
                .agent)
        }
    }

    /// "Show web sources": searches the web for pages backing up that reply and puts them under it.
    func showWebLinks(_ messageId: Int) {
        guard let message = messages.first(where: { $0.id == messageId }),
              !searchingLinks.contains(messageId), !message.question.isEmpty else { return }
        let generation = chatGeneration
        searchingLinks.insert(messageId)
        noLinksFound.remove(messageId)
        Task {
            let links = await agent.findWebLinks(question: message.question, answer: message.text)
            searchingLinks.remove(messageId)
            guard generation == chatGeneration, let index = messages.firstIndex(where: { $0.id == messageId }) else { return }
            if links.isEmpty { noLinksFound.insert(messageId); return }
            messages[index].links = links
            save()
        }
    }

    /// The full room report saved with a scan message, for its score card.
    func loadReport(_ messageId: Int) async -> RoomScanHandoff.Scan? {
        let store = self.store
        return await Task.detached { store.loadReport(messageId: messageId) }.value
    }

    func sendPhoto(question: String, facing: PhotoFacing?) {
        guard let photo = photoToReview, isLoaded else { return }
        photoToReview = nil
        let asked = question.isEmpty ? defaultQuestion : question
        postMedia(photo.image, caption: asked +
                  (facing.map { tr(" · camera facing \($0.direction.label)", " · कैमरा \($0.direction.label) की ओर") } ?? ""))
        ask(asked) { [agent] in await agent.reviewPhoto(photo.image, question: question, facing: facing) }
    }

    func sendVideo(question: String, facing: PhotoFacing?) {
        guard let video = videoToReview, isLoaded else { return }
        videoToReview = nil
        try? FileManager.default.removeItem(at: video.file) // only the frames are needed from here on
        let seconds = max(1, Int(video.durationSeconds))
        let asked = question.isEmpty ? defaultQuestion : question
        postMedia(video.frames[0], caption: tr("Video (\(seconds)s): ", "वीडियो (\(seconds) सेकंड): ") + asked +
                  (facing.map { tr(" · started facing \($0.direction.label)", " · शुरुआत \($0.direction.label) की ओर") } ?? ""))
        ask(asked) { [agent] in await agent.reviewVideo(frames: video.frames, durationSeconds: seconds, question: question, facing: facing) }
    }

    func discardVideo(retake: Bool) {
        if let file = videoToReview?.file { try? FileManager.default.removeItem(at: file) }
        videoToReview = nil
        if retake { openMedia(.video) }
    }

    func openMedia(_ source: MediaSource) {
        MediaPermissions.openCamera(source, open: { self.mediaSource = $0 }, onError: { self.toast = $0 })
    }

    private func postMedia(_ preview: UIImage, caption: String) {
        add(caption, .user, image: preview.scaledDown(toMaxSide: 480))
    }

    private var defaultQuestion: String {
        tr("What does Vastu say about this space?", "इस जगह के बारे में वास्तु क्या कहता है?")
    }
}

/// Speaks her replies and publishes whether she's talking, for the banner.
@MainActor
private final class ChatVoice: ObservableObject {
    @Published private(set) var isSpeaking = false
    private let voice = AgentVoice()

    init() {
        voice.onSpeakingChanged = { [weak self] on in DispatchQueue.main.async { self?.isSpeaking = on } }
    }

    func speak(_ text: String) { voice.speak(Self.spokenForm(text)) }
    func stop() { voice.stop() }

    /// A chat reply as it should be read out: no markdown, bullets or emoji.
    private static func spokenForm(_ text: String) -> String {
        let plain = text.replacingOccurrences(of: "[*#_`]", with: "", options: .regularExpression)
        let lines = plain.components(separatedBy: "\n").map { line -> String in
            var l = line.trimmingCharacters(in: .whitespaces)
            for prefix in ["- ", "• "] where l.hasPrefix(prefix) { l = String(l.dropFirst(prefix.count)) }
            return l
        }
        let scalars = lines.joined(separator: "\n").unicodeScalars.filter {
            !($0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000))
        }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct AgentChatView: View {
    let onBack: () -> Void
    let onScanRoom: () -> Void
    /// Opens the full room report saved with that chat message.
    let onOpenReport: (_ messageId: Int) -> Void
    /// "Ask a verified expert" under a reported answer.
    let onAskExpert: () -> Void

    @StateObject private var vm = AgentChatViewModel()
    @StateObject private var paid = PaidSession(kind: .agent, targetId: "anayra", label: "Chat with \(AnanyaAgent.name)", pauseInBackground: true)
    @StateObject private var recorder = VoiceRecorder()
    @StateObject private var voice = ChatVoice()
    @ObservedObject private var language = AgentLanguagePref.shared
    @State private var attachOpen = false
    @State private var addMoneyOpen = false
    @State private var reportingId: Int?
    @State private var sessionStart = Date()
    @State private var disconnectedAt: Date?
    @State private var lowDismissed = false

    var body: some View {
        ZStack {
            SoftWashBackground()
            VStack(spacing: 0) {
                ChatHeader(onBack: onBack)
                    .background(Color.white.opacity(0.8).shadow(color: .black.opacity(0.1), radius: 8, y: 2).ignoresSafeArea(edges: .top))
                FreeMinutesBar(session: paid)
                OfflineStrip(text: tr("You're offline. \(AnanyaAgent.name) will reply when you're back online.",
                                      "आप ऑफ़लाइन हैं। ऑनलाइन आते ही \(AnanyaAgent.nameHi) जवाब देंगी।"))
                ZStack(alignment: .bottom) {
                    messagesAndComposer
                    // Out of free minutes and balance: the composer is covered until money is added.
                    if paid.outOfBalance { OutOfBalanceBar { addMoneyOpen = true } }
                }
            }

            if paid.lowBalance && !lowDismissed && !paid.outOfBalance {
                VStack {
                    LowBalanceBanner(text: tr("Your balance is running low. Add credits to continue this session.",
                                              "आपका बैलेंस कम है। सत्र जारी रखने के लिए क्रेडिट जोड़ें।"),
                                     onAddCredits: { addMoneyOpen = true }, onDismiss: { lowDismissed = true })
                        .padding(.top, 112)
                    Spacer()
                }
            }
            if let at = disconnectedAt {
                SessionEndedDialog(call: false, durationSeconds: Int(at.timeIntervalSince(sessionStart)), cost: paid.sessionCost) {
                    disconnectedAt = nil
                    onBack()
                }
            }
            if let id = reportingId {
                ReportAnswerSheet(onDismiss: { reportingId = nil }) { reason, note in
                    reportingId = nil
                    vm.reportAnswer(id, reason: reason, note: note)
                    vm.toast = tr("Thanks. Our team will review this answer.", "धन्यवाद, हमारी टीम इस जवाब की जाँच करेगी")
                }
            }
            if addMoneyOpen {
                AddMoneySheet(onDismiss: { addMoneyOpen = false },
                              message: tr("Your free minutes for today are used up. Add money to keep chatting with \(AnanyaAgent.name) at ₹\(paid.ratePerMin)/min.",
                                          "आज के मुफ़्त मिनट खत्म हो गए। \(AnanyaAgent.nameHi) से बात जारी रखने के लिए पैसे जोड़ें (₹\(paid.ratePerMin)/मिनट)।"))
            }
            if attachOpen {
                AttachSheet(
                    onDismiss: { attachOpen = false },
                    onPhoto: { attachOpen = false; vm.openMedia(.camera) },
                    onVideo: { attachOpen = false; vm.openMedia(.video) },
                    onGallery: { attachOpen = false; vm.openMedia(.gallery) },
                    onScanRoom: { attachOpen = false; onScanRoom() }
                )
            }
            if let photo = vm.photoToReview {
                CaptureReviewSheet(
                    frames: [photo.image], exifHeading: photo.exifHeading, isVideo: false, agentName: AnanyaAgent.name,
                    onRetake: { vm.photoToReview = nil; vm.openMedia(.camera) }, onDismiss: { vm.photoToReview = nil },
                    onSend: { vm.sendPhoto(question: $0, facing: $1) }
                )
            }
            if let video = vm.videoToReview {
                CaptureReviewSheet(
                    frames: video.frames, exifHeading: nil, isVideo: true, agentName: AnanyaAgent.name,
                    onRetake: { vm.discardVideo(retake: true) }, onDismiss: { vm.discardVideo(retake: false) },
                    onSend: { vm.sendVideo(question: $0, facing: $1) }
                )
            }
        }
        .toast($vm.toast)
        .mediaPicker($vm.mediaSource, onPhoto: { vm.photoToReview = $0 }, onVideo: { vm.videoToReview = $0 }, onError: { vm.toast = $0 })
        .onAppear {
            vm.start()
            paid.setActive(true)
            recorder.onRecorded = { [weak vm] in vm?.sendVoice($0) }
            recorder.onTooShort = { [weak vm] in vm?.toast = tr("Hold on — that was too short. Tap record and speak.", "बहुत छोटा था — रिकॉर्ड दबाकर बोलें।") }
        }
        .onDisappear {
            paid.stop()
            voice.stop()
            recorder.cancel()
        }
        .onReceive(vm.spokenReplies) { voice.speak($0) }
        // Stop talking once the user asks something new (typed, photo, prompt…)…
        .onChange(of: vm.messages.last?.id) { _ in if vm.messages.last?.sender == .user { voice.stop() } }
        // …or leaves the app.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in voice.stop() }
        .onChange(of: paid.outOfBalance) { out in
            if out { voice.stop(); disconnectedAt = Date() }
        }
    }

    private var messagesAndComposer: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(vm.messages) { m in
                            messageRow(m).id(m.id)
                        }
                        if vm.isTyping { TypingRow().id(-1) }
                    }
                    .padding(17.5)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.messages.count) { _ in scrollToEnd(proxy) }
                .onChange(of: vm.isTyping) { _ in scrollToEnd(proxy) }
                .onAppear { scrollToEnd(proxy, animated: false) }
            }
            composer
        }
    }

    private func messageRow(_ m: AgentChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if m.hasReport {
                ScoreCard(load: { await vm.loadReport(m.id) },
                          onRemedies: {
                              vm.input = tr("Remedies for the problems in this room", "इस कमरे की समस्याओं के उपाय बताएं")
                              vm.sendTyped()
                          },
                          onOpenReport: { onOpenReport(m.id) })
            }
            DesignBubble(message: m)
            if m.sender == .agent && (!m.sources.isEmpty || !m.links.isEmpty) {
                SourcesBlock(message: m, searching: vm.searchingLinks.contains(m.id),
                             noneFound: vm.noLinksFound.contains(m.id)) { vm.showWebLinks(m.id) }
            }
            // Feedback on her real answers (not the greeting or the safety note, which have no question).
            if m.sender == .agent && (!m.question.isEmpty || m.hasReport) {
                AnswerFeedbackRow(
                    state: vm.feedback[m.id],
                    onUp: { vm.toggleFeedback(m.id, "up") },
                    onDown: {
                        if vm.feedback[m.id] != "down" { vm.toast = tr("Thanks for the feedback", "धन्यवाद, आपकी प्रतिक्रिया मिल गई") }
                        vm.toggleFeedback(m.id, "down")
                    },
                    onReport: { reportingId = m.id },
                    onAskExpert: onAskExpert
                )
            }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let target: Int? = vm.isTyping ? -1 : vm.messages.last?.id
        guard let id = target else { return }
        if animated { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } else { proxy.scrollTo(id, anchor: .bottom) }
    }

    private var quickPrompts: some View {
        let prompts = [
            tr("Best direction for main door?", "मुख्य दरवाज़े की दिशा?"),
            tr("Bedroom Vastu tips", "बेडरूम वास्तु टिप्स"),
            tr("Kitchen placement", "रसोई की जगह"),
            tr("Home office desk", "होम ऑफिस डेस्क")
        ]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(prompts, id: \.self) { p in
                    Button { vm.input = p; vm.sendTyped() } label: {
                        Text(p).font(.vt(10.5, .semibold)).foregroundColor(.vastuPrimary)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Capsule().fill(Color(hex: 0xFAF5FF)))
                            .overlay(Capsule().stroke(Color(hex: 0xE9D5FF), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 17.5)
        }
        .padding(.bottom, 12)
    }

    private var transcribingBanner: some View {
        HStack(spacing: 10) {
            ProgressView().scaleEffect(0.7).tint(.vastuPrimary).frame(width: 14, height: 14)
            Text(tr("Turning your recording into text…", "आपकी रिकॉर्डिंग को टेक्स्ट में बदल रही हूँ…"))
                .font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFAF5FF)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xE9D5FF), lineWidth: 1))
        .padding(.horizontal, 17.5).padding(.bottom, 10)
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if !vm.isTyping { quickPrompts }
            if vm.transcribing { transcribingBanner }
            if recorder.isRecording {
                RecordingBanner(recorder: recorder)
            } else if voice.isSpeaking {
                SpeakingBanner { voice.stop() }
            }
            inputRow.padding(.horizontal, 17.5)
        }
        .padding(.vertical, 17.5)
        .background(Color.white.opacity(0.8).shadow(color: .black.opacity(0.05), radius: 10, y: -2).ignoresSafeArea(edges: .bottom))
    }

    private var inputRow: some View {
        let recording = recorder.isRecording
        let canSend = !vm.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !recording
        return HStack(spacing: 7) {
            ZStack(alignment: .topLeading) {
                if vm.input.isEmpty {
                    Text(tr("Type or speak your question…", "सवाल लिखें या बोलें…")).font(.vt(12.25, .regular)).foregroundColor(.textHint)
                }
                TextField("", text: $vm.input, axis: .vertical)
                    .font(.vt(12.25, .regular)).foregroundColor(.textPrimary).tint(.vastuPrimary)
                    .lineLimit(1...4)
                    .submitLabel(.send)
                    .onSubmit { vm.sendTyped() }
            }
            .padding(.horizontal, 14).padding(.vertical, 10.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7FAFC)))
            ComposerButton(icon: "camera", label: tr("Camera or upload", "कैमरा या अपलोड"), bg: Color(hex: 0xF1EFF8), tint: .vastuPrimary) {
                attachOpen = true
            }
            // Record: tap to start, tap again to stop and send what was said as text.
            ComposerButton(icon: recording ? "stop.fill" : "mic",
                           label: recording ? tr("Stop and send recording", "रिकॉर्डिंग रोकें और भेजें") : tr("Record", "रिकॉर्ड करें"),
                           bg: recording ? Color(hex: 0xEF4444) : Color(hex: 0xF1EFF8), tint: recording ? .white : .vastuPrimary,
                           enabled: !vm.transcribing) {
                if recording { recorder.stop() } else {
                    voice.stop()
                    hideKeyboard()
                    recorder.start { vm.toast = tr("Allow the microphone to record your question.", "सवाल रिकॉर्ड करने के लिए माइक की अनुमति दें।") }
                }
            }
            Button { vm.sendTyped() } label: {
                Image(systemName: "paperplane.fill").font(.system(size: 16)).foregroundColor(.white)
                    .frame(width: 39, height: 39)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(LinearGradient(colors: [.vastuPrimary, Color(hex: 0x4F46E5)], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: Color(hex: 0xA855F7).opacity(0.3), radius: 8, y: 3))
                    .opacity(canSend ? 1 : 0.5)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(tr("Send", "भेजें"))
        }
    }
}

// MARK: - Header and billing bar

/// Anayra's square avatar from the design: violet gradient tile with the compass mark.
struct AnayraAvatar: View {
    let size: CGFloat
    var radius: CGFloat = 14
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(LinearGradient(colors: [Color(hex: 0xC084FC), Color(hex: 0x4F46E5)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(CompassMark(size: size * 0.62))
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }
}

/// Back, Anayra · Online, then the EN | हिं toggle. (Voice is a recorded note in the composer, not a live call.)
private struct ChatHeader: View {
    let onBack: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Image(systemName: "chevron.left").font(.system(size: 19, weight: .semibold)).foregroundColor(.textPrimary)
                    .frame(width: 34, height: 34).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Back", "वापस"))
            AnayraAvatar(size: 38.5)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(Color(hex: 0x10B981)).frame(width: 9, height: 9).padding(2.5).background(Circle().fill(Color.white))
                        .offset(x: 2, y: 2)
                }
                .padding(.leading, 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr(AnanyaAgent.name, AnanyaAgent.nameHi)).font(.vt(12.25, .bold)).foregroundColor(.textPrimary).lineLimit(1)
                HStack(spacing: 0) {
                    Circle().fill(Color(hex: 0x51CF66)).frame(width: 5.25, height: 5.25)
                    Text(tr(" Online", " ऑनलाइन")).font(.vt(10.5, .medium)).foregroundColor(.textSecondary)
                }
            }
            .padding(.leading, 10.5)
            Spacer(minLength: 8)
            DesignLangToggle()
        }
        .padding(.horizontal, 17.5).padding(.vertical, 10.5)
    }
}

/// The design's dark bar under the header: time in this chat, the free
/// minutes left today counting down (then the per-minute rate and what this
/// chat has cost), the wallet balance and a progress bar. Charges happen on
/// the server, see PaidSession.
struct FreeMinutesBar: View {
    @ObservedObject var session: PaidSession
    @ObservedObject private var wallet = Wallet.shared
    @State private var started = Date()
    @State private var elapsed = 0
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let left = session.freeLeftSeconds
        let free = session.isFree
        let rate = session.ratePerMin
        let freeTotal = max(wallet.freeSecondsPerDay, 1)
        let freeMins = freeTotal / 60
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                chip(Color.white.opacity(0.12)) {
                    Image(systemName: "clock").font(.system(size: 12)).foregroundColor(.white)
                    Text(" " + mmss(elapsed)).font(.vt(12, .bold)).foregroundColor(.white)
                }
                chip(free ? Color(hex: 0x22C55E).opacity(0.18) : Color(hex: 0xFFD93D).opacity(0.18)) {
                    Text(free ? tr("Free · \(mmss(left)) left", "मुफ़्त · \(mmss(left)) बाकी")
                              : tr("₹\(rate)/min · ₹\(session.sessionCost)", "₹\(rate)/मिनट · ₹\(session.sessionCost)"))
                        .font(.vt(11, .bold)).foregroundColor(free ? Color(hex: 0x86EFAC) : Color(hex: 0xFFD93D))
                }
                Spacer(minLength: 0)
                chip(Color.white.opacity(0.2)) {
                    Image(systemName: "wallet.pass").font(.system(size: 12)).foregroundColor(.white)
                    Text(" " + wallet.balanceText).font(.vt(12, .bold)).foregroundColor(.white)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.14))
                    RoundedRectangle(cornerRadius: 2).fill(free ? Color(hex: 0x22C55E) : Color(hex: 0xFFD93D))
                        .frame(width: geo.size.width * (free ? min(1, max(0, CGFloat(left) / CGFloat(freeTotal))) : 1))
                }
            }
            .frame(height: 4)
            Text(free ? tr("First \(freeMins) min free each day, then ₹\(rate)/min from your balance", "हर दिन पहले \(freeMins) मिनट मुफ़्त, फिर ₹\(rate)/मिनट आपके बैलेंस से कटेगा")
                      : tr("Now charging ₹\(rate)/min from your balance", "₹\(rate)/मिनट शुल्क लागू — बैलेंस से कट रहा है"))
                .font(.vt(10.5, .regular)).foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 17.5).padding(.top, 10).padding(.bottom, 12)
        .background(LinearGradient(colors: [Color(hex: 0x1A202C), Color(hex: 0x312E81)], startPoint: .leading, endPoint: .trailing))
        .onReceive(ticker) { _ in elapsed = Int(Date().timeIntervalSince(started)) }
    }

    private func mmss(_ s: Int) -> String { String(format: "%02d:%02d", s / 60, s % 60) }

    private func chip<C: View>(_ bg: Color, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 0, content: content)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(bg))
    }
}

/// Covers the composer once the free minutes and the wallet have run out.
private struct OutOfBalanceBar: View {
    let onAddMoney: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Text(tr("Free minutes used up. Add money to keep chatting.", "मुफ़्त मिनट खत्म। बात जारी रखने के लिए पैसे जोड़ें।"))
                .font(.vt(12.5, .regular)).foregroundColor(.textPrimary)
            Spacer(minLength: 0)
            Button(action: onAddMoney) {
                Text(tr("Add money", "पैसे जोड़ें")).font(.vt(13, .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [Color(hex: 0x7C3AED), Color(hex: 0x4F46E5)], startPoint: .leading, endPoint: .trailing)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 17.5).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(Color.white.ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - Messages

private struct DesignBubble: View {
    let message: AgentChatMessage
    @State private var fullScreen = false

    var body: some View {
        let mine = message.sender == .user
        HStack {
            if mine { Spacer(minLength: 60) }
            content(mine)
                .padding(.horizontal, 14).padding(.vertical, 10.5)
                .background(background(mine))
            if !mine { Spacer(minLength: 60) }
        }
    }

    private func content(_ mine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image = message.image {
                let ratio = min(1.6, max(0.6, image.size.width / max(image.size.height, 1)))
                let width: CGFloat = mine ? 200 : 250
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: width, height: width / ratio)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .onTapGesture { fullScreen = true }
                    .accessibilityLabel(mine ? "Shared image" : "Photo with suggestions marked")
                    .fullScreenCover(isPresented: $fullScreen) { FullScreenImage(image: image) }
            }
            if !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(mine ? AttributedString(message.text) : highlightSuggestions(message.text, color: .vastuPrimary, size: 12.25))
                    .font(.vt(12.25, .regular)).foregroundColor(mine ? .white : .textPrimary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if message.time > 0 {
                Text(timeLabel(message.time)).font(.vt(10.5, .regular)).foregroundColor(mine ? .white.opacity(0.7) : .textSecondary)
            }
        }
    }

    @ViewBuilder private func background(_ mine: Bool) -> some View {
        if mine {
            BubbleCorners(tl: 21, tr: 21, bl: 21, br: 6)
                .fill(LinearGradient(colors: [.vastuPrimary, Color(hex: 0x4F46E5)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Color(hex: 0xA855F7).opacity(0.2), radius: 8, y: 3)
        } else {
            BubbleCorners(tl: 21, tr: 21, bl: 6, br: 21).fill(Color.white)
                .shadow(color: Color(hex: 0xA855F7).opacity(0.1), radius: 8, y: 3)
        }
    }

    private func timeLabel(_ millis: Int64) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(millis) / 1000))
    }
}

/// A rounded rectangle with its own radius per corner (iOS 16 has no UnevenRoundedRectangle).
private struct BubbleCorners: Shape {
    let tl: CGFloat, tr: CGFloat, bl: CGFloat, br: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - tr, y: r.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        p.addArc(center: CGPoint(x: r.maxX - br, y: r.maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + bl, y: r.maxY - bl), radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        p.addArc(center: CGPoint(x: r.minX + tl, y: r.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

private struct TypingRow: View {
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Circle().fill(Color(hex: 0xC084FC)).frame(width: 6, height: 6)
                Circle().fill(Color(hex: 0xA78BFA)).frame(width: 6, height: 6)
                Circle().fill(Color(hex: 0x6366F1)).frame(width: 6, height: 6)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(BubbleCorners(tl: 21, tr: 21, bl: 6, br: 21).fill(Color.white).shadow(color: Color(hex: 0xA855F7).opacity(0.1), radius: 8, y: 3))
            Text(tr("\(AnanyaAgent.name) is analysing…", "\(AnanyaAgent.nameHi) विश्लेषण कर रही है…")).font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
        }
    }
}

/// The design's "Your Vastu Score" card for a home scan: ring, grade, zone list, Get remedies.
private struct ScoreCard: View {
    let load: () async -> RoomScanHandoff.Scan?
    let onRemedies: () -> Void
    let onOpenReport: () -> Void
    @State private var analysis: RoomAnalysis?

    var body: some View {
        Group {
            if let analysis = analysis { card(analysis) }
        }
        .task { if analysis == nil { analysis = await load()?.analysis } }
    }

    private func card(_ analysis: RoomAnalysis) -> some View {
        let score = min(100, max(0, analysis.score))
        let grade = score >= 85 ? tr("Excellent", "उत्कृष्ट") : score >= 70 ? tr("Good", "अच्छा") : score >= 50 ? tr("Fair", "ठीक") : tr("Needs work", "सुधार ज़रूरी")
        let gradeColor = score >= 70 ? Color(hex: 0x16A34A) : score >= 50 ? Color(hex: 0xCA8A04) : Color(hex: 0xE53E3E)
        let balanced = analysis.findings.filter { $0.severity == .good }.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color(hex: 0xEEEDF4), lineWidth: 7)
                    Circle().trim(from: 0, to: CGFloat(score) / 100).stroke(Color.vastuPrimary, lineWidth: 7).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(score)").font(.vt(21, .bold)).foregroundColor(.textPrimary)
                        Text("/100").font(.vt(9.5, .regular)).foregroundColor(.textHint)
                    }
                }
                .frame(width: 70, height: 70).padding(3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Your Vastu Score", "आपका वास्तु स्कोर")).font(.vt(11, .medium)).foregroundColor(.textSecondary)
                    Text(grade).font(.vt(17, .bold)).foregroundColor(gradeColor)
                    Text(tr("\(balanced) of \(analysis.findings.count) key points balanced", "\(analysis.findings.count) में से \(balanced) मुख्य बिंदु संतुलित"))
                        .font(.vt(11, .regular)).foregroundColor(.textSecondary)
                }
                Spacer(minLength: 0)
            }
            VStack(spacing: 0) {
                ForEach(Array(analysis.findings.prefix(4))) { f in zoneRow(f) }
            }
            HStack(spacing: 8) {
                Button(action: onRemedies) {
                    Text(tr("Get remedies", "उपाय देखें")).font(.vt(12, .semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.vastuPrimary))
                }
                .buttonStyle(.plain)
                Button(action: onOpenReport) {
                    Text(tr("Full report", "पूरी रिपोर्ट")).font(.vt(12, .semibold)).foregroundColor(.vastuPrimary)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF3F0FF)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white).shadow(color: Color(hex: 0x6C5CE7).opacity(0.2), radius: 10, y: 4))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(hex: 0xEFEDF8), lineWidth: 1))
    }

    private func zoneRow(_ f: RoomFinding) -> some View {
        let ok = f.severity == .good
        let c = ok ? Color(hex: 0x16A34A) : Color(hex: 0xE53E3E)
        return VStack(spacing: 0) {
            Rectangle().fill(Color(hex: 0xF3F2F8)).frame(height: 1)
            HStack(spacing: 10) {
                Circle().fill(c).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.objectName.isEmpty ? f.title : f.objectName).font(.vt(12, .semibold)).foregroundColor(.textPrimary).lineLimit(1)
                    if let zone = f.zone { Text(zone.label).font(.vt(10.5, .regular)).foregroundColor(.textHint) }
                }
                Spacer(minLength: 0)
                Text(ok ? tr("Balanced", "संतुलित") : tr("Needs remedy", "उपाय ज़रूरी")).font(.vt(11, .semibold)).foregroundColor(c)
            }
            .padding(.vertical, 9)
        }
    }
}

/// "Sources" under one of her replies: the classical texts she named, then
/// "Show web sources", which searches the web on tap and lists the pages
/// found (tap to open). Indented to line up with her bubble.
private struct SourcesBlock: View {
    let message: AgentChatMessage
    let searching: Bool
    let noneFound: Bool
    let onShowWebLinks: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr("Sources", "स्रोत")).font(.vt(10.5, .bold)).foregroundColor(.vastuPrimary)
            if !message.sources.isEmpty {
                Text(message.sources.joined(separator: " · ")).font(.vt(11.5, .regular)).foregroundColor(Color(hex: 0x4A5568))
            }
            ForEach(Array(message.links.enumerated()), id: \.offset) { i, link in linkRow(i, link) }
            if message.links.isEmpty && !message.question.isEmpty { searchState }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFAF5FF)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xE9D5FF), lineWidth: 1))
        .padding(.leading, 44).padding(.trailing, 24)
        .offset(y: -6)
    }

    private func linkRow(_ i: Int, _ link: WebLink) -> some View {
        Button { if let url = URL(string: link.url) { openURL(url) } } label: {
            HStack(alignment: .top, spacing: 0) {
                Text("\(i + 1). ").font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(link.title).font(.vt(11.5, .medium)).foregroundColor(.vastuPrimary).underline().lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let host = URL(string: link.url)?.host {
                        Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host).font(.vt(10, .regular)).foregroundColor(.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var searchState: some View {
        if searching {
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.6).tint(.vastuPrimary).frame(width: 12, height: 12)
                Text(tr("Searching the web…", "वेब पर खोज रही हूँ…")).font(.vt(11, .regular)).foregroundColor(.textSecondary)
            }
        } else if noneFound {
            Button(action: onShowWebLinks) {
                Text(tr("No web pages found. Tap to try again.", "कोई वेब पेज नहीं मिला। फिर से कोशिश करने के लिए टैप करें।"))
                    .font(.vt(11, .regular)).foregroundColor(.textSecondary)
            }
            .buttonStyle(.plain)
        } else {
            Button(action: onShowWebLinks) {
                Text(tr("Show web sources", "वेब स्रोत देखें")).font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).underline()
                    .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
        }
    }
}

/// The design's 👍 / 👎 / Report row under each of Anayra's answers; once reported, a note and "Ask a verified expert".
private struct AnswerFeedbackRow: View {
    let state: String?
    let onUp: () -> Void
    let onDown: () -> Void
    let onReport: () -> Void
    let onAskExpert: () -> Void

    var body: some View {
        if state == "reported" {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "flag").font(.system(size: 12)).foregroundColor(Color(hex: 0x92400E))
                    Text(tr("Reported · our team will review this answer", "रिपोर्ट किया गया · हमारी टीम इस जवाब की जाँच करेगी"))
                        .font(.vt(12, .semibold)).foregroundColor(Color(hex: 0x92400E))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xFFFBEB)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: 0xFDE68A), lineWidth: 1))
                Button(action: onAskExpert) {
                    Text(tr("Ask a verified expert", "सत्यापित विशेषज्ञ से पूछें") + " →").font(.vt(12, .semibold)).foregroundColor(Color(hex: 0x5B4BD6))
                        .padding(.horizontal, 4).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        } else {
            HStack(spacing: 0) {
                thumb(state == "up" ? "hand.thumbsup.fill" : "hand.thumbsup", tr("Helpful", "मददगार"), on: state == "up",
                      onBg: Color(hex: 0xF3F0FF), onTint: .vastuPrimary, action: onUp)
                thumb(state == "down" ? "hand.thumbsdown.fill" : "hand.thumbsdown", tr("Not helpful", "मददगार नहीं"), on: state == "down",
                      onBg: Color(hex: 0xFEF2F2), onTint: Color(hex: 0xC53030), action: onDown)
                Button(action: onReport) {
                    HStack(spacing: 6) {
                        Image(systemName: "flag").font(.system(size: 13))
                        Text(tr("Report", "रिपोर्ट करें")).font(.vt(12, .semibold))
                    }
                    .foregroundColor(Color(hex: 0x5B6475))
                    .padding(.horizontal, 10).padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func thumb(_ icon: String, _ label: String, on: Bool, onBg: Color, onTint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15)).foregroundColor(on ? onTint : Color(hex: 0x5B6475))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? onBg : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Composer bits

private struct ComposerButton: View {
    let icon: String
    let label: String
    let bg: Color
    let tint: Color
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(tint)
                .frame(width: 39, height: 39)
                .background(RoundedRectangle(cornerRadius: 14).fill(bg))
                .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// The design's red listening strip, shown while a voice note records:
/// live wave bars, the time, discard, and "Tap mic to send".
private struct RecordingBanner: View {
    @ObservedObject var recorder: VoiceRecorder

    var body: some View {
        HStack(spacing: 12) {
            WaveBars(level: recorder.level)
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Recording… ", "रिकॉर्ड हो रहा है… ") + String(format: "%d:%02d", recorder.seconds / 60, recorder.seconds % 60))
                    .font(.vt(11.5, .semibold)).foregroundColor(Color(hex: 0xB91C1C))
                Text(tr("Tap mic to send", "भेजने के लिए माइक दबाएँ")).font(.vt(10.5, .regular)).foregroundColor(Color(hex: 0xEF4444))
            }
            Spacer(minLength: 0)
            Button { recorder.cancel() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundColor(Color(hex: 0xB91C1C))
                    .frame(width: 32, height: 32).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Discard recording", "रिकॉर्डिंग हटाएं"))
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFEF2F2)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xFEE2E2), lineWidth: 1))
        .padding(.horizontal, 17.5).padding(.bottom, 10)
    }
}

/// Red bars that bounce with the mic level while recording.
private struct WaveBars: View {
    let level: CGFloat
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = t.truncatingRemainder(dividingBy: 0.9) / 0.9 * 2 * Double.pi
            let loud = min(1, max(0, level * 4))
            HStack(spacing: 3) {
                ForEach(0..<14, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xEF4444))
                        .frame(width: 3, height: 20 * (0.2 + 0.8 * loud * CGFloat((sin(phase + Double(i) * 0.6) + 1) / 2)))
                }
            }
            .frame(height: 20)
        }
    }
}

/// Shown while Anayra reads a reply aloud, with a Stop button.
private struct SpeakingBanner: View {
    let onStop: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 15)).foregroundColor(.vastuPrimary)
            Text(tr("\(AnanyaAgent.name) is speaking…", "\(AnanyaAgent.name) बोल रही हैं…")).font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary)
            Spacer(minLength: 0)
            Button(action: onStop) {
                Text(tr("Stop", "रोकें")).font(.vt(12, .bold)).foregroundColor(.vastuPrimary)
                    .padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Stop speaking", "बोलना रोकें"))
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFAF5FF)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xE9D5FF), lineWidth: 1))
        .padding(.horizontal, 17.5).padding(.bottom, 10)
    }
}

// MARK: - Sheets

/// "Add photo or video": camera, video, gallery, plus the home scan; the compass note at the bottom.
private struct AttachSheet: View {
    let onDismiss: () -> Void
    let onPhoto: () -> Void
    let onVideo: () -> Void
    let onGallery: () -> Void
    let onScanRoom: () -> Void

    var body: some View {
        DesignSheet(onDismiss: onDismiss, radius: 24, scrim: Color(hex: 0x0F0B2E).opacity(0.45), contentPadding: 20, showHandle: true) {
            HStack {
                Text(tr("Add photo or video", "फ़ोटो या वीडियो जोड़ें")).font(.vt(16, .bold)).foregroundColor(.textPrimary)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundColor(Color(hex: 0x4A5568))
                        .frame(width: 34, height: 34).background(Circle().fill(Color(hex: 0xF1F1F6)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Close", "बंद करें"))
            }
            .padding(.bottom, 12)
            VStack(spacing: 12) {
                option("camera", Color(hex: 0xF3F0FF), .vastuPrimary, tr("Take photo", "फ़ोटो लें"), tr("Open camera and capture a room", "कैमरा खोलें और कमरे की फ़ोटो लें"), onPhoto)
                option("video", Color(hex: 0xFEF2F2), Color(hex: 0xEF4444), tr("Record video", "वीडियो रिकॉर्ड करें"), tr("Walk slowly around the room", "कमरे में धीरे-धीरे घूमें"), onVideo)
                option("photo.on.rectangle", Color(hex: 0xF0FDF4), Color(hex: 0x16A34A), tr("Upload from gallery", "गैलरी से अपलोड"), tr("Choose a photo or video", "फ़ोटो या वीडियो चुनें"), onGallery)
                option("safari", Color(hex: 0xFFFBEB), Color(hex: 0xCA8A04), tr("Scan home", "घर स्कैन करें"), tr("Walk through with a video, then the full report", "वीडियो में घर दिखाएँ, फिर पूरी रिपोर्ट"), onScanRoom)
                HStack(spacing: 8) {
                    Image(systemName: "safari").font(.system(size: 14)).foregroundColor(.vastuPrimary)
                    Text(tr("Direction is detected automatically using your phone’s compass", "आपके फ़ोन के कम्पास से दिशा अपने आप पहचानी जाएगी"))
                        .font(.vt(11, .regular)).foregroundColor(Color(hex: 0x4A5568))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF7F7FB)))
            }
            .padding(.bottom, 8)
        }
    }

    private func option(_ icon: String, _ iconBg: Color, _ tint: Color, _ title: String, _ sub: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18)).foregroundColor(tint)
                    .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 14).fill(iconBg))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.vt(13.5, .semibold)).foregroundColor(.textPrimary)
                    Text(sub).font(.vt(11, .regular)).foregroundColor(.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(.textHint)
            }
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xEFEDF8), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private let reportReasons: [(key: String, label: String, sub: String)] = [
    ("wrong", "Wrong or misleading Vastu advice|गलत या भ्रामक वास्तु सलाह", ""),
    ("harm", "Harmful or unsafe suggestion|हानिकारक या असुरक्षित सुझाव", "e.g. structural changes, health or money claims|जैसे ढाँचे में बदलाव, स्वास्थ्य या पैसे से जुड़े दावे"),
    ("offensive", "Offensive or inappropriate|आपत्तिजनक या अनुचित", ""),
    ("fear", "Fear-based or pressuring|डराने वाला या दबाव डालने वाला", ""),
    ("irrelevant", "Not relevant to my question|मेरे सवाल से संबंधित नहीं", ""),
    ("other", "Something else|कुछ और", "")
]

/// "English|Hindi" in the reply language.
private func bilingual(_ pair: String) -> String {
    guard !pair.isEmpty else { return "" }
    let parts = pair.components(separatedBy: "|")
    return tr(parts[0], parts.count > 1 ? parts[1] : parts[0])
}

/// "What’s wrong with this answer?": a reason (required) and an optional note.
private struct ReportAnswerSheet: View {
    let onDismiss: () -> Void
    let onSubmit: (_ reason: String, _ note: String) -> Void
    @State private var reason: String?
    @State private var note = ""
    @State private var hint = false

    var body: some View {
        DesignSheet(onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("What’s wrong with this answer?", "इस जवाब में क्या गलत है?")).font(.vt(18, .bold)).foregroundColor(.textPrimary)
                Text(tr("Your report goes to the Vastu Talks team and helps make Anayra safer.", "आपकी रिपोर्ट वास्तु टॉक्स टीम को जाएगी और अनायरा को सुरक्षित बनाने में मदद करेगी।"))
                    .font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x5B6475)).lineSpacing(3)
                ForEach(reportReasons, id: \.key) { r in reasonRow(r.key, bilingual(r.label), bilingual(r.sub)) }
                Text(tr("Tell us more (optional)", "और बताएँ (वैकल्पिक)")).font(.vt(12.5, .semibold)).foregroundColor(.textPrimary).padding(.top, 4)
                noteField
                if hint { Text(tr("Choose a reason first", "पहले एक कारण चुनें")).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xDC2626)) }
                Button {
                    if let r = reason { onSubmit(r, note.trimmingCharacters(in: .whitespacesAndNewlines)) } else { hint = true }
                } label: {
                    Text(tr("Submit report", "रिपोर्ट भेजें")).font(.vt(14, .semibold)).foregroundColor(reason != nil ? .white : Color(hex: 0x5B6475))
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14).fill(reason != nil ? Color.vastuPrimary : Color(hex: 0xECECF3)))
                }
                .buttonStyle(.plain)
                Button(action: onDismiss) {
                    Text(tr("Cancel", "रद्द करें")).font(.vt(13, .semibold)).foregroundColor(Color(hex: 0x5B6475))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 16)
        }
    }

    private var noteField: some View {
        ZStack(alignment: .topLeading) {
            if note.isEmpty {
                Text(tr("What should Anayra have said?", "अनायरा को क्या कहना चाहिए था?")).font(.vt(13, .regular)).foregroundColor(Color(hex: 0x94A3B8))
            }
            TextField("", text: $note, axis: .vertical).font(.vt(13, .regular)).foregroundColor(.textPrimary).lineLimit(3...5)
                .onChange(of: note) { if $0.count > 900 { note = String($0.prefix(900)) } }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(minHeight: 84, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFAFAFC)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xCBD5E1), lineWidth: 1))
    }

    private func reasonRow(_ key: String, _ label: String, _ sub: String) -> some View {
        let on = reason == key
        return Button { reason = key; hint = false } label: {
            HStack(spacing: 12) {
                Circle().stroke(on ? Color.vastuPrimary : Color(hex: 0x64748B), lineWidth: 2).frame(width: 20, height: 20)
                    .overlay(Circle().fill(Color.vastuPrimary).frame(width: 10, height: 10).opacity(on ? 1 : 0))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.vt(13.5, .semibold)).foregroundColor(.textPrimary)
                    if !sub.isEmpty { Text(sub).font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475)) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(on ? Color(hex: 0xF7F5FF) : .white))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Color.vastuPrimary : Color(hex: 0xE2E8F0), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}
