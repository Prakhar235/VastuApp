import AVFoundation
import SwiftUI

/// Ringing screen for a call with the AI agent Ananya. There's no
/// Firestore signaling or Agora token — she's always available, so she
/// "picks up" after a short ring.
struct AgentCallingView: View {
    var isVideo = false
    let onConnected: () -> Void
    let onCancel: () -> Void

    @ObservedObject private var language = AgentLanguagePref.shared
    @State private var pulse = false
    @State private var cancelled = false

    var body: some View {
        ZStack {
            Color.vastuCharcoal.ignoresSafeArea()
            VStack(spacing: 0) {
                Circle()
                    .fill(Color.vastuPrimary.opacity(0.25))
                    .frame(width: 120, height: 120)
                    .overlay(AvatarImage(seed: AnanyaAgent.avatarSeed, placeholder: .vastuPrimary)
                        .frame(width: 96, height: 96).clipShape(Circle()))
                    .scaleEffect(pulse ? 1.15 : 1)
                Spacer().frame(height: 28)
                Text(AnanyaAgent.name).font(.vt(20)).foregroundColor(.white)
                Spacer().frame(height: 6)
                Text(isVideo ? tr("Video calling…", "वीडियो कॉल हो रही है…") : tr("Calling…", "कॉल हो रही है…"))
                    .font(.vt(14)).foregroundColor(.white.opacity(0.7))
                Spacer().frame(height: 6)
                Text(tr("AI Vastu expert", "AI वास्तु विशेषज्ञ")).font(.vt(11)).foregroundColor(.white.opacity(0.4))
                Spacer().frame(height: 64)
                Button {
                    cancelled = true
                    onCancel()
                } label: {
                    Circle().fill(Color.danger).frame(width: 64, height: 64)
                        .overlay(Image(systemName: "phone.down.fill").font(.system(size: 26)).foregroundColor(.white))
                }
                .accessibilityLabel("Cancel")
            }
        }
        .darkScreenStatusBar()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if !cancelled { onConnected() }
            }
        }
    }
}

enum AgentCallPage { case board, chat }

enum AgentCallStatus {
    case joining, listening, hearing, thinking, speaking, muted, noMic, textOnly

    var label: String {
        switch self {
        case .joining: return tr("Joining…", "जुड़ रही हैं…")
        case .listening: return tr("Listening", "सुन रही हैं")
        case .hearing: return tr("Hearing you", "आपको सुन रही हैं")
        case .thinking: return tr("Thinking", "सोच रही हैं")
        case .speaking: return tr("Speaking", "बोल रही हैं")
        case .muted: return tr("You're muted", "आप म्यूट हैं")
        case .noMic: return tr("Mic access needed", "माइक की अनुमति चाहिए")
        case .textOnly: return tr("Chat to talk", "बात करने के लिए लिखें")
        }
    }

    var color: Color {
        switch self {
        case .joining, .muted, .textOnly: return CallTones.textMuted
        case .listening, .hearing: return .onlineGreen
        case .thinking: return .vastuSaffron
        case .speaking: return .vastuPrimary
        case .noMic: return .danger
        }
    }
}

/// Runs the call with Ananya: she greets the caller, then waits as long
/// as it takes for them to speak (CallerListener) and answers out loud
/// (AgentVoice). The caller can also type, or share a photo or video of a
/// room — she answers with her suggestions marked on it. On video, every
/// turn carries what the camera shows (and which way it faces), so she sees
/// what the caller sees. Everything said, every photo and video is saved
/// as the call goes (AgentCallRecorder). The call continues the saved chat
/// with her and saves back into it (AgentChatStore), and a room scan can
/// run right inside the call.
@MainActor
final class AgentCallViewModel: ObservableObject {
    @Published var page = VastuAgent.boardEnabled ? AgentCallPage.board : .chat
    @Published var unread = 0
    @Published private(set) var elapsedSeconds = 0
    @Published var isMuted = false { didSet { updateMic() } }
    @Published var penColor = whiteboardPalette[0]
    @Published var chatInput = ""
    @Published private(set) var messages: [AgentChatMessage] = []
    @Published private(set) var pendingTurns = 0 { didSet { updateMic() } }
    @Published private(set) var isTranscribing = false { didSet { updateMic() } }
    @Published private(set) var hasGreeted = false { didSet { updateMic() } }
    @Published private(set) var hasMicPermission = false { didSet { updateMic() } }
    @Published private(set) var isSpeaking = false { didSet { updateMic() } }
    @Published private(set) var isListening = false
    @Published private(set) var isHearing = false
    @Published var photoToReview: CapturedPhoto? { didSet { updateMic() } }
    @Published var videoToReview: CapturedVideo? { didSet { updateMic() } }
    /// The camera or gallery picker is showing.
    @Published var mediaSource: MediaSource? { didSet { updateMic() } }
    @Published var isAppActive = true { didSet { updateMic() } }
    /// The room scan on screen, if one was started in this call.
    @Published var roomScan: RoomScanViewModel? { didSet { updateMic() } }
    /// The caller's camera is live on screen and goes along with each turn.
    @Published private(set) var isVideo = false
    @Published var toast: String?

    let board = WhiteboardModel()
    let agent = VastuAgent()
    let viewfinder = ViewfinderModel()
    let heading = CameraHeading()
    private let voice = AgentVoice()
    private let listener = CallerListener()
    private let recorder = AgentCallRecorder()
    private let chatStore = AgentChatStore()
    private var nextMessageId = 0
    /// False until the saved chat is read, so it's never overwritten before then.
    private var chatLoaded = false
    private var savedMarkable: [UIImage] = []
    private var saveChain: Task<Void, Never>?
    private var turnChain: Task<Void, Never>?
    private var micTask: Task<Void, Never>?
    private var micTarget = false
    private var timer: Timer?
    private var started = false
    private var finished = false

    var isAgentTyping: Bool { pendingTurns > 0 }

    var status: AgentCallStatus {
        if isAgentTyping || isTranscribing { return .thinking }
        if isSpeaking { return .speaking }
        if !hasGreeted { return .joining }
        if isHearing { return .hearing }
        if isListening { return .listening }
        if isMuted { return .muted }
        if !hasMicPermission { return .noMic }
        if !agent.isConfigured { return .textOnly }
        return .listening
    }

    func start(withVideo: Bool) {
        guard !started else { return }
        started = true

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)

        voice.onSpeakingChanged = { [weak self] speaking in self?.isSpeaking = speaking }
        listener.onStateChanged = { [weak self] in
            guard let self = self else { return }
            self.isListening = self.listener.isListening
            self.isHearing = self.listener.isHearingSpeech
        }
        listener.onUtterance = { [weak self] wav in self?.heard(wav) }

        session.requestRecordPermission { granted in
            DispatchQueue.main.async { self.hasMicPermission = granted }
        }
        if withVideo { toggleVideo() }

        // The saved chat goes ahead of the call, and gives her its memory.
        turnChain = Task { [weak self] in await self?.loadChat() }

        // Ananya picks up and greets the caller.
        askAgent { [agent] in
            let turn = await agent.greet()
            await MainActor.run { self.hasGreeted = true }
            return turn
        }

        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in self.elapsedSeconds += 1 }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    /// Out of free minutes and balance: she stops talking and the mic closes.
    func cutOff() {
        voice.stop()
        isMuted = true
    }

    /// Leaving the screen (End call, app closed) saves the last board and closes the transcript.
    func finish() {
        guard started, !finished else { return }
        finished = true
        timer?.invalidate()
        micTask?.cancel()
        listener.stop()
        voice.stop()
        turnChain?.cancel()
        heading.stop()
        if board.hasUnsavedChanges { saveBoard(who: "Board", caption: "Board at end of call") }
        saveToChat()
        recorder.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func toggleMic() {
        if !hasMicPermission {
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async {
                    self.hasMicPermission = granted
                    if !granted { self.toast = tr("Turn on microphone access for Vastu Talks in Settings to talk to \(AnanyaAgent.name).", "\(AnanyaAgent.name) से बात करने के लिए सेटिंग्स में Vastu Talks के लिए माइक चालू करें।") }
                }
            }
        } else {
            isMuted.toggle()
        }
    }

    /// Switches between audio and video, asking for the camera the first time.
    func toggleVideo() {
        if isVideo {
            isVideo = false
            heading.stop()
            return
        }
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                if granted {
                    self.isVideo = true
                    self.heading.start()
                } else {
                    self.toast = tr("Camera permission is needed for video.", "वीडियो के लिए कैमरा की अनुमति चाहिए।")
                }
            }
        }
    }

    func selectPage(_ newPage: AgentCallPage) {
        page = newPage
        if newPage == .chat { unread = 0 }
    }

    // MARK: Conversation

    /// Hands-free conversation: the mic is open whenever it's the caller's
    /// turn, and stays open until they actually say something. Closed while
    /// Ananya thinks or speaks (so she doesn't hear herself) and when muted.
    private var callerTurn: Bool {
        hasGreeted && hasMicPermission && agent.isConfigured && !isMuted && !isSpeaking && !isAgentTyping &&
            !isTranscribing && isAppActive && photoToReview == nil && videoToReview == nil && mediaSource == nil &&
            roomScan == nil && !finished
    }

    private func updateMic() {
        let target = callerTurn
        guard target != micTarget else { return }
        micTarget = target
        micTask?.cancel()
        if target {
            micTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000) // let the speaker's last syllable die away first
                guard let self = self, !Task.isCancelled, self.callerTurn else { return }
                self.listener.start()
            }
        } else {
            listener.stop()
        }
    }

    private func heard(_ wav: Data) {
        micTarget = false // the listener stopped itself after this utterance
        isTranscribing = true
        Task {
            let text = await agent.transcribe(wav)
            isTranscribing = false
            if let text = text { userSaid(text) }
        }
    }

    private func addMessage(_ text: String, sender: ChatSender, image: UIImage? = nil, hasReport: Bool = false) {
        messages.append(AgentChatMessage(id: nextMessageId, text: text, sender: sender, image: image, hasReport: hasReport))
        nextMessageId += 1
        if page != .chat && sender == .agent { unread += 1 }
        // Her replies come once her history has the turn, so save then (the caller's line goes with it).
        if sender == .agent { saveToChat() }
    }

    /// Puts the saved chat ahead of the call and gives her its memory.
    private func loadChat() async {
        let store = chatStore
        if let saved = await Task.detached(operation: { store.load() }).value {
            await agent.restore(historyJson: saved.history, images: saved.markable)
            savedMarkable = saved.markable
            let early = messages // anything typed while it loaded
            messages = saved.messages
            nextMessageId = (saved.messages.map(\.id).max() ?? -1) + 1
            early.forEach { addMessage($0.text, sender: $0.sender, image: $0.image, hasReport: $0.hasReport) }
        }
        chatLoaded = true
    }

    /// Writes the call so far into the saved chat.
    private func saveToChat() {
        guard chatLoaded else { return }
        let snapshot = messages
        let previous = saveChain
        saveChain = Task { [self] in
            await previous?.value
            let images = await agent.markable
            let history = await agent.exportHistory()
            let unchanged = images.count == savedMarkable.count && zip(images, savedMarkable).allSatisfy { $0 === $1 }
            if !unchanged {
                chatStore.saveMarkable(images)
                savedMarkable = images
            }
            chatStore.save(messages: snapshot, history: history, markableCount: images.count, fromCall: true)
        }
    }

    private func postAgentTurn(_ turn: AgentTurn) {
        guard !finished else { return }
        voice.speak(turn.say)
        addMessage(turn.chatText, sender: .agent, image: turn.markedPhoto)
        recorder.logLine(AnanyaAgent.name, turn.chatText)
        if let marked = turn.markedPhoto {
            recorder.savePhoto(marked, caption: "Marked up the photo", who: AnanyaAgent.name)
            page = .chat // her marks are on the photo in the chat
        }
        if let drawing = turn.board {
            board.showAgentDrawing(drawing)
            page = .board // she's explaining on the board — bring it into view
            saveBoard(who: AnanyaAgent.name, caption: "Drew on the board: \(drawing.title.isEmpty ? "sketch" : drawing.title)")
        }
    }

    /// Runs one agent turn at a time, in order.
    private func askAgent(_ request: @escaping () async -> AgentTurn) {
        pendingTurns += 1
        let previous = turnChain
        turnChain = Task { [weak self] in
            await previous?.value
            let turn = await request()
            guard let self = self else { return }
            self.postAgentTurn(turn)
            self.pendingTurns -= 1
        }
    }

    func userSaid(_ text: String) {
        addMessage(text, sender: .user)
        recorder.logLine("You", text)
        if isVideo, let view = viewfinder.snapshot() {
            let facing = heading.degrees.map { PhotoFacing(degrees: $0, source: .compass) }
            askAgent { [agent] in await agent.replyWithView(text, view: view, facing: facing) }
        } else {
            askAgent { [agent] in await agent.reply(text) }
        }
    }

    func sendTyped() {
        let text = chatInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        chatInput = ""
        userSaid(text)
    }

    // MARK: Board

    /// Saves whatever is on the board right now.
    @discardableResult
    private func saveBoard(who: String, caption: String) -> UIImage? {
        guard !board.isEmpty else { return nil }
        let image = board.render()
        recorder.saveDrawing(image, who: who, caption: caption)
        board.markSaved()
        return image
    }

    func sendBoardToAgent() {
        let image = saveBoard(who: "You", caption: "Sent the board to \(AnanyaAgent.name)") ?? board.render()
        addMessage("", sender: .user, image: image.scaledDown(toMaxSide: 360))
        askAgent { [agent] in await agent.reviewSketch(image) }
    }

    func clearBoard() {
        if board.hasUnsavedChanges { saveBoard(who: "You", caption: "Board before clearing") }
        board.clear()
    }

    // MARK: Photos & videos

    var mediaActions: ShareMediaActions {
        ShareMediaActions(
            takePhoto: { [weak self] in self?.openMedia(.camera) },
            pickPhoto: { [weak self] in self?.openMedia(.gallery) },
            recordVideo: { [weak self] in self?.openMedia(.video) },
            scanRoom: { [weak self] in self?.startRoomScan() }
        )
    }

    // MARK: Room scan

    /// The scan needs the camera, so the call's own camera goes off while it's up.
    func startRoomScan() {
        if isVideo { toggleVideo() }
        let scan = RoomScanViewModel()
        scan.onHandOff = { [weak self] in self?.addRoomScan($0) }
        roomScan = scan
    }

    /// Puts a finished room scan into the call's chat and into her memory of it.
    private func addRoomScan(_ scan: RoomScanHandoff.Scan) {
        guard let first = scan.walls.first else { return }
        let previous = turnChain
        turnChain = Task { [weak self] in
            await previous?.value
            guard let self = self, !self.finished else { return }
            await self.agent.attachRoomScan(walls: scan.walls, analysis: scan.analysis)
            self.postMedia(first.image, caption: tr("I scanned my \(scan.analysis.room.lowercased()) with a video",
                                                    "मैंने वीडियो से अपना \(scan.analysis.room) स्कैन किया"))
            let marked = scan.analysis.markedPhoto(walls: scan.walls, photo: scan.analysis.findings.first?.photo ?? 0)
            self.chatStore.saveReport(messageId: self.nextMessageId, walls: scan.walls, analysis: scan.analysis) // opens from the chat later
            self.addMessage(scan.analysis.asText(), sender: .agent, image: marked?.scaledDown(toMaxSide: 1024), hasReport: true)
            self.recorder.logLine(AnanyaAgent.name, scan.analysis.asText())
            if let marked = marked { self.recorder.savePhoto(marked, caption: "Room scan", who: AnanyaAgent.name) }
            self.voice.speak(tr("I've looked at your room. My notes are in the chat — ask me anything about it.",
                                "मैंने आपका कमरा देख लिया। मेरे सुझाव चैट में हैं — इसके बारे में कुछ भी पूछिए।"))
        }
    }

    func openMedia(_ source: MediaSource) {
        MediaPermissions.openCamera(source, open: { self.mediaSource = $0 }, onError: { self.toast = $0 })
    }

    func discardVideo(retake: Bool) {
        if let file = videoToReview?.file { try? FileManager.default.removeItem(at: file) }
        videoToReview = nil
        if retake { openMedia(.video) }
    }

    /// Posts a shared photo or video in the chat as a thumbnail with its caption.
    private func postMedia(_ preview: UIImage, caption: String) {
        addMessage(caption, sender: .user, image: preview.scaledDown(toMaxSide: 480))
        page = .chat // show it with her answer; a drawing would bring the board back
    }

    private var defaultQuestion: String {
        tr("What does Vastu say about this space?", "इस जगह के बारे में वास्तु क्या कहता है?")
    }

    func sendPhoto(question: String, facing: PhotoFacing?) {
        guard let photo = photoToReview else { return }
        photoToReview = nil
        let caption = (question.isEmpty ? defaultQuestion : question) +
            (facing.map { tr(" · camera facing \($0.direction.label)", " · कैमरा \($0.direction.label) की ओर") } ?? "")
        recorder.savePhoto(photo.image, caption: "Shared a photo: \(caption)")
        postMedia(photo.image, caption: caption)
        askAgent { [agent] in await agent.reviewPhoto(photo.image, question: question, facing: facing) }
    }

    func sendVideo(question: String, facing: PhotoFacing?) {
        guard let video = videoToReview else { return }
        videoToReview = nil
        let seconds = max(1, Int(video.durationSeconds))
        let caption = "Video (\(seconds)s): " + (question.isEmpty ? defaultQuestion : question) +
            (facing.map { " · started facing \($0.direction.label)" } ?? "")
        recorder.saveVideo(video.file, caption: "Shared a video: \(caption)")
        postMedia(video.frames[0], caption: caption)
        askAgent { [agent] in
            await agent.reviewVideo(frames: video.frames, durationSeconds: seconds, question: question, facing: facing)
        }
    }
}

/// The call with the AI agent Ananya, once she picks up: her status and the
/// call time, the caller's live camera on video, and the conversation (the
/// shared whiteboard comes back as a second page when VastuAgent.boardEnabled).
struct AgentInCallView: View {
    var startWithVideo = false
    let onEndCall: () -> Void

    @StateObject private var vm = AgentCallViewModel()
    // Free minutes first, then the per-minute rate from the wallet (charged on the server).
    @StateObject private var paid = PaidSession(kind: .agent, targetId: "anayra", label: "Call with \(AnanyaAgent.name)")
    @ObservedObject private var language = AgentLanguagePref.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var disconnected = false
    @State private var lowDismissed = false
    @State private var addMoneyOpen = false

    var body: some View {
        ZStack {
            AgentScreenBackground()

            VStack(spacing: 0) {
                AgentHeader(
                    subtitle: "\(vm.status.label) · \(vm.isVideo ? tr("Video", "वीडियो") : tr("Audio", "ऑडियो")) · " +
                        String(format: "%02d:%02d", vm.elapsedSeconds / 60, vm.elapsedSeconds % 60),
                    statusDot: { StatusDot(status: vm.status) },
                    onScanRoom: { vm.startRoomScan() },
                    isSpeaking: vm.isSpeaking
                )

                if vm.isVideo {
                    LiveCameraPanel(viewfinder: vm.viewfinder, heading: vm.heading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }

                if VastuAgent.boardEnabled {
                    PageSwitch(page: vm.page, unread: vm.unread, onSelect: { vm.selectPage($0) })
                        .padding(.top, 4)
                        .padding(.bottom, 12)
                }

                ZStack {
                    if vm.page == .board {
                        BoardPage(vm: vm, board: vm.board)
                            .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity),
                                                    removal: .move(edge: .leading).combined(with: .opacity)))
                    } else {
                        AgentChatPage(messages: vm.messages, isAgentTyping: vm.isAgentTyping,
                                      inputText: $vm.chatInput, onSend: { vm.sendTyped() })
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                    removal: .move(edge: .trailing).combined(with: .opacity)))
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.28), value: vm.page)

                CallControls(vm: vm, onEndCall: onEndCall)
            }

            if let photo = vm.photoToReview {
                CaptureReviewSheet(
                    frames: [photo.image], exifHeading: photo.exifHeading, isVideo: false, agentName: AnanyaAgent.name,
                    onRetake: { vm.photoToReview = nil; vm.openMedia(.camera) }, onDismiss: { vm.photoToReview = nil },
                    onSend: { vm.sendPhoto(question: $0, facing: $1) }
                )
                .transition(.opacity)
            }

            if let video = vm.videoToReview {
                CaptureReviewSheet(
                    frames: video.frames, exifHeading: nil, isVideo: true, agentName: AnanyaAgent.name, // videos carry no compass heading
                    onRetake: { vm.discardVideo(retake: true) }, onDismiss: { vm.discardVideo(retake: false) },
                    onSend: { vm.sendVideo(question: $0, facing: $1) }
                )
                .transition(.opacity)
            }

            if let scan = vm.roomScan {
                RoomScanView(onClose: { vm.roomScan = nil },
                             onAskAgent: { vm.roomScan = nil; vm.selectPage(.chat) },
                             vm: scan)
                    .transition(.opacity)
            }

            if paid.lowBalance && !lowDismissed && !disconnected {
                VStack {
                    LowBalanceBanner(text: tr("Your balance is running low. Add credits to continue this session.",
                                              "आपका बैलेंस कम है। सत्र जारी रखने के लिए क्रेडिट जोड़ें।"),
                                     onAddCredits: { addMoneyOpen = true }, onDismiss: { lowDismissed = true })
                        .padding(.top, 56)
                    Spacer()
                }
            }
            if addMoneyOpen { AddMoneySheet(onDismiss: { addMoneyOpen = false; lowDismissed = true }) }
            if disconnected {
                SessionEndedDialog(call: false, durationSeconds: vm.elapsedSeconds, cost: paid.sessionCost, onBack: onEndCall)
            }
        }
        .toast($vm.toast)
        .mediaPicker($vm.mediaSource, onPhoto: { vm.photoToReview = $0 }, onVideo: { vm.videoToReview = $0 }, onError: { vm.toast = $0 })
        .darkScreenStatusBar()
        .onAppear {
            vm.start(withVideo: startWithVideo)
            paid.setActive(true)
        }
        .onDisappear {
            paid.stop()
            vm.finish()
        }
        .onChange(of: paid.outOfBalance) { out in
            if out { vm.cutOff(); disconnected = true }
        }
        .onChange(of: scenePhase) { vm.isAppActive = $0 == .active }
    }
}

/// The caller's camera during a video call, with which way it faces.
private struct LiveCameraPanel: View {
    let viewfinder: ViewfinderModel
    @ObservedObject var heading: CameraHeading

    var body: some View {
        CameraViewfinder(model: viewfinder)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(alignment: .topLeading) {
                Text(heading.degrees.map { tr("Camera facing ", "कैमरा की दिशा: ") + CompassDirection.of(degrees: $0).localName }
                     ?? tr("\(AnanyaAgent.name) sees your camera", "\(AnanyaAgent.name) आपका कैमरा देख रही हैं"))
                    .font(.vt(12, .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
                    .padding(10)
            }
    }
}

private struct StatusDot: View {
    let status: AgentCallStatus

    var body: some View {
        let pulses = status == .listening || status == .hearing || status == .thinking
        let period = status == .hearing ? 0.35 : 0.9
        TimelineView(.animation(paused: !pulses)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period * 2) / period
            let wave = t <= 1 ? t : 2 - t
            Circle()
                .fill(status.color)
                .frame(width: 7, height: 7)
                .opacity(pulses ? 0.35 + 0.65 * wave : 1)
        }
    }
}

private struct PageSwitch: View {
    let page: AgentCallPage
    let unread: Int
    let onSelect: (AgentCallPage) -> Void
    private let segment: CGFloat = 104

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(CallTones.surfaceRaised)
                .frame(width: segment, height: 34)
                .offset(x: page == .board ? 0 : segment)
                .animation(.easeInOut(duration: 0.25), value: page)
            HStack(spacing: 0) {
                tab(.board, "Board")
                tab(.chat, "Chat")
            }
        }
        .padding(4)
        .background(Capsule().fill(CallTones.surface))
        .overlay(Capsule().stroke(CallTones.hairline, lineWidth: 1))
    }

    private func tab(_ p: AgentCallPage, _ title: String) -> some View {
        Button { onSelect(p) } label: {
            HStack(spacing: 6) {
                Text(title).font(.vt(13, p == page ? .semibold : .medium))
                    .foregroundColor(p == page ? CallTones.textPrimary : CallTones.textMuted)
                if p == .chat && unread > 0 {
                    Circle().fill(Color.vastuPrimary).frame(width: 18, height: 18)
                        .overlay(Text(unread > 9 ? "9+" : "\(unread)").font(.vt(10)).foregroundColor(.white))
                }
            }
            .frame(width: segment, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct BoardPage: View {
    @ObservedObject var vm: AgentCallViewModel
    @ObservedObject var board: WhiteboardModel

    var body: some View {
        let latest = vm.messages.last { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        VStack(spacing: 0) {
            CallWhiteboard(board: board, penColor: vm.penColor)
                .padding(.horizontal, 16)

            // Live caption: the latest line, so the board page never needs the chat open.
            ZStack {
                if let line = latest {
                    VStack(spacing: 4) {
                        Text(line.sender == .agent ? AnanyaAgent.name.uppercased() : "YOU")
                            .font(.vt(10)).kerning(1.5)
                            .foregroundColor(line.sender == .agent ? .vastuSaffron : CallTones.textMuted)
                        Text(line.text).font(.vt(14)).foregroundColor(CallTones.textPrimary)
                            .lineLimit(3).multilineTextAlignment(.center).lineSpacing(3)
                    }
                    .id(line.id)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
            .animation(.easeOut(duration: 0.3), value: latest?.id)

            BoardToolbar(vm: vm, board: board)
        }
    }
}

private struct BoardToolbar: View {
    @ObservedObject var vm: AgentCallViewModel
    @ObservedObject var board: WhiteboardModel

    var body: some View {
        let canUndo = !board.userStrokes.isEmpty
        let canClear = !board.isEmpty
        let canSend = !board.userStrokes.isEmpty
        HStack(spacing: 0) {
            // Colors take whatever width is left, so the buttons on the right never get squeezed.
            HStack(spacing: 2) {
                ForEach(whiteboardPalette, id: \.self) { color in
                    Button { vm.penColor = color } label: {
                        Circle().fill(color).frame(width: 18, height: 18)
                            .padding(5)
                            .overlay(Circle().stroke(color == vm.penColor ? Color.white : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            toolButton("arrow.uturn.backward", "Undo", enabled: canUndo) { board.undo() }
            toolButton("trash", "Clear board", enabled: canClear) { vm.clearBoard() }
            Button { vm.sendBoardToAgent() } label: {
                Text("Share").font(.vt(13, .semibold))
                    .foregroundColor(canSend ? .white : CallTones.textMuted)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Capsule().fill(canSend ? Color.vastuPrimary : CallTones.surfaceRaised))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .padding(.leading, 4)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Capsule().fill(CallTones.surface))
        .overlay(Capsule().stroke(CallTones.hairline, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private func toolButton(_ icon: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17))
                .foregroundColor(enabled ? CallTones.textPrimary : CallTones.textMuted.opacity(0.5))
                .frame(width: 36, height: 36)
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

private struct CallControls: View {
    @ObservedObject var vm: AgentCallViewModel
    let onEndCall: () -> Void
    @State private var halo = false

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                if vm.isListening && !vm.isMuted {
                    Circle()
                        .fill(Color.onlineGreen.opacity(vm.isHearing ? 0.28 : 0.14))
                        .frame(width: 56, height: 56)
                        .scaleEffect(halo ? (vm.isHearing ? 1.35 : 1.15) : 1)
                        .animation(.easeInOut(duration: vm.isHearing ? 0.42 : 1.2).repeatForever(autoreverses: true), value: halo)
                        .onAppear { halo = true }
                        .onDisappear { halo = false }
                }
                roundButton(vm.isMuted ? "mic.slash.fill" : "mic.fill", active: vm.isMuted) { vm.toggleMic() }
                    .accessibilityLabel(vm.isMuted ? "Unmute" : "Mute")
            }
            .frame(width: 64, height: 64)

            roundButton(vm.isVideo ? "video.fill" : "video.slash.fill", active: vm.isVideo) { vm.toggleVideo() }
                .accessibilityLabel(vm.isVideo ? tr("Switch to audio call", "ऑडियो कॉल पर जाएँ") : tr("Switch to video call", "वीडियो कॉल पर जाएँ"))

            Button(action: onEndCall) {
                Circle().fill(Color.danger).frame(width: 64, height: 64)
                    .overlay(Image(systemName: "phone.down.fill").font(.system(size: 24)).foregroundColor(.white))
            }
            .accessibilityLabel("End call")

            ShareMediaMenu(actions: vm.mediaActions) {
                Circle().fill(CallTones.surfaceRaised).frame(width: 56, height: 56)
                    .overlay(Circle().stroke(CallTones.hairline, lineWidth: 1))
                    .overlay(Image(systemName: "camera").font(.system(size: 21)).foregroundColor(CallTones.textPrimary))
            }
            .accessibilityLabel("Share a photo or video for Vastu advice")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    /// Light when on (muted / camera on), dark otherwise.
    private func roundButton(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle().fill(active ? CallTones.textPrimary : CallTones.surfaceRaised).frame(width: 56, height: 56)
                .overlay(Circle().stroke(CallTones.hairline, lineWidth: 1))
                .overlay(Image(systemName: icon).font(.system(size: 21))
                    .foregroundColor(active ? CallTones.ink : CallTones.textPrimary))
        }
    }
}
