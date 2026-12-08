import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Colours of the scan screens, beyond CallTones.
enum ScanTones {
    static let major = Color(hex: 0xFF8A4C)
    static let minor = Color(hex: 0xF5C451)
    static let good = Color(hex: 0x57C7A0)
    static let goodText = Color(hex: 0x7FE0BC)
    static let track = Color(hex: 0x2E2A42)
    static let body = Color(hex: 0xC9C3DE)
    static let scrim = Color(hex: 0x12101C, alpha: 0.82)
}

extension Severity {
    var color: Color {
        switch self {
        case .major: return ScanTones.major
        case .minor: return ScanTones.minor
        case .good: return ScanTones.good
        }
    }
}

/// The home scan: a video walk-through from the main door (or a video or
/// photo from the gallery), then Anayra's read of it — a score, each thing
/// she found marked on the frame it's in, and for things that should move,
/// where to (see RoomResultView).
///
/// The model can't watch video, so while recording the screen hands in a
/// frame every few seconds (addFrame) along with the compass direction at
/// that moment; those frames are what she reads.
@MainActor
final class RoomScanViewModel: ObservableObject {
    enum Stage { case capture, analyzing, result, map, failed }

    /// Frames sent to the model: enough to cover a home, few enough to stay quick.
    static let maxSent = 10
    /// Frames held while recording before halving them.
    private static let maxHeld = 20

    @Published private(set) var stage = Stage.capture
    @Published private(set) var recording = false
    /// Seconds recorded so far, for the REC timer.
    @Published var recordSeconds = 0
    /// How many times the frames held have been halved; the screen samples half as often after each.
    @Published private(set) var thinnings = 0
    @Published private(set) var analysis: RoomAnalysis?
    /// The finding shown on the map.
    @Published private(set) var mapFinding: RoomFinding?

    private let agent = VastuAgent()
    private var analyzeTask: Task<Void, Never>?
    /// The current analysis is already in the chat.
    private var sentToChat = false
    /// Photos of a saved report being viewed again.
    private var savedWalls: [WallPhoto]?
    /// Frames taken so far while recording.
    private var held: [WallPhoto] = []
    /// The frames sent for analysis, in order; findings refer to them by index.
    @Published private var frames: [WallPhoto] = []

    var walls: [WallPhoto] { savedWalls ?? frames }

    /// Shows a report saved with the chat, as it was.
    func showSaved(_ scan: RoomScanHandoff.Scan) {
        savedWalls = scan.walls
        analysis = scan.analysis
        sentToChat = true
        stage = .result
    }

    func startRecording() {
        held = []
        thinnings = 0
        recordSeconds = 0
        recording = true
    }

    /// One frame from the live camera while recording.
    func addFrame(_ frame: WallPhoto) {
        guard recording else { return }
        held.append(frame)
        if held.count >= Self.maxHeld { // a long walk: keep every other one and sample half as often
            held = held.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
            thinnings += 1
        }
    }

    /// Stops recording and analyses what was recorded.
    func stopRecording() {
        guard recording else { return }
        recording = false
        analyzeFrames(held)
    }

    /// Stops recording without analysing (e.g. closed mid-recording).
    func cancelRecording() {
        recording = false
        held = []
    }

    /// Analyses these frames (from a recording or an uploaded video or photo).
    func analyzeFrames(_ all: [WallPhoto]) {
        guard !all.isEmpty else { return }
        frames = Self.evenly(all, Self.maxSent)
        analyze()
    }

    func analyze() {
        guard !walls.isEmpty else { return }
        stage = .analyzing
        analyzeTask?.cancel()
        let walls = self.walls
        analyzeTask = Task {
            let result = await agent.analyzeRoom(walls)
            guard !Task.isCancelled else { return }
            analysis = result
            sentToChat = false
            // Straight into the chat (and saved there), whether or not they ask about it.
            _ = handOffToChat()
            stage = result != nil ? .result : .failed
        }
    }

    /// Back to the camera, keeping the last frames for "Try again".
    func backToCapture() {
        analyzeTask?.cancel()
        stage = .capture
    }

    func showOnMap(_ finding: RoomFinding) {
        mapFinding = finding
        stage = .map
    }

    func closeMap() { stage = .result }

    /// Starts over with nothing recorded, e.g. after moving things around.
    func rescan() {
        analyzeTask?.cancel()
        cancelRecording()
        frames = []
        savedWalls = nil
        analysis = nil
        mapFinding = nil
        stage = .capture
    }

    /// Where a finished scan goes instead of the chat, e.g. into a call with Anayra.
    var onHandOff: ((RoomScanHandoff.Scan) -> Void)?

    /// Sends the scan to the chat with Anayra (once); false if there's nothing to send.
    func handOffToChat() -> Bool {
        guard let result = analysis else { return false }
        if !sentToChat {
            let scan = RoomScanHandoff.Scan(walls: walls, analysis: result)
            if let onHandOff = onHandOff { onHandOff(scan) } else { RoomScanHandoff.shared.send(scan) }
        }
        sentToChat = true
        return true
    }

    /// `count` items spread evenly over `list`, first and last included.
    private static func evenly<T>(_ list: [T], _ count: Int) -> [T] {
        guard list.count > count else { return list }
        return (0..<count).map { list[$0 * (list.count - 1) / (count - 1)] }
    }
}

/// The home scan: record a walk-through video with the live compass showing
/// which way the camera faces, then see Anayra's read of it and, for
/// anything that should move, where to.
struct RoomScanView: View {
    let onClose: () -> Void
    let onAskAgent: () -> Void
    @ObservedObject var vm: RoomScanViewModel
    @ObservedObject private var language = AgentLanguagePref.shared

    var body: some View {
        ZStack {
            CallTones.ink.ignoresSafeArea()
            switch vm.stage {
            case .capture:
                CaptureStage(vm: vm, onClose: onClose)
            case .analyzing, .failed:
                AnalyzingStage(vm: vm)
            case .result:
                RoomResultView(vm: vm, onBack: onClose, onAskAgent: { if vm.handOffToChat() { onAskAgent() } })
            case .map:
                RoomMapView(vm: vm)
            }
        }
        .darkScreenStatusBar()
    }
}

/// A fresh scan, owning its view model.
struct NewRoomScanView: View {
    let onClose: () -> Void
    let onAskAgent: () -> Void
    @StateObject private var vm = RoomScanViewModel()

    var body: some View {
        RoomScanView(onClose: onClose, onAskAgent: onAskAgent, vm: vm)
    }
}

/// A room report saved with the chat with Ananya, opened again from its
/// message. Same screens as a fresh scan; "Scan again" starts a new one.
struct RoomReportView: View {
    let messageId: Int
    let onClose: () -> Void
    @StateObject private var vm = RoomScanViewModel()
    @State private var loaded = false
    @State private var failed = false

    var body: some View {
        Group {
            if loaded {
                RoomScanView(onClose: onClose, onAskAgent: onClose, vm: vm)
            } else {
                CallTones.ink.ignoresSafeArea()
            }
        }
        .task {
            guard !loaded else { return }
            let id = messageId
            if let scan = await Task.detached(operation: { AgentChatStore().loadReport(messageId: id) }).value {
                vm.showSaved(scan)
                loaded = true
            } else {
                failed = true
            }
        }
        .alert(tr("Couldn't open this report.", "यह रिपोर्ट नहीं खुल सकी।"), isPresented: $failed) {
            Button("OK", action: onClose)
        }
    }
}

// MARK: - Capture

/// A frame is taken from the preview this often while recording (doubling after each thinning).
private let frameEverySeconds = 2.5
/// Recording stops by itself after this long.
private let maxRecordSeconds = 3 * 60
private let frameMaxSide: CGFloat = 1024

/// Full-bleed camera as in the design: the title (or REC timer), a "Facing …"
/// chip, frame corners, the hint and Upload / record / Flip at the bottom.
private struct CaptureStage: View {
    @ObservedObject var vm: RoomScanViewModel
    let onClose: () -> Void

    @StateObject private var viewfinder = ViewfinderModel()
    @StateObject private var heading = CameraHeading()
    @State private var hasCamera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var picking = false
    @State private var loadingUpload = false
    @State private var toast: String?
    @State private var recordStarted = Date()
    @State private var lastFrameAt = -Double.infinity
    private let ticker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: 0x2A2547), Color(hex: 0x0B0A14)], center: .center, startRadius: 0, endRadius: 600)
                .ignoresSafeArea()
            if hasCamera {
                CameraViewfinder(model: viewfinder).ignoresSafeArea()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "camera").font(.system(size: 24)).foregroundColor(.white.opacity(0.6))
                    Text(tr("Camera unavailable here. Allow camera access, or upload a video of your home.",
                            "कैमरा उपलब्ध नहीं। कैमरा की अनुमति दें, या अपने घर का वीडियो अपलोड करें।"))
                        .font(.vt(12, .regular)).foregroundColor(.white.opacity(0.6)).multilineTextAlignment(.center).lineSpacing(3)
                    PillButton(label: tr("Allow camera", "कैमरा चालू करें"), action: askCamera).padding(.top, 8)
                }
                .padding(.horizontal, 40)
            }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.55), location: 0), .init(color: .clear, location: 0.22),
                .init(color: .clear, location: 0.62), .init(color: .black.opacity(0.75), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                facingChip.padding(.top, 22)
                ZStack {
                    ScanCorners()
                    if loadingUpload { ProgressView().tint(.white).scaleEffect(1.8) }
                }
                .padding(.horizontal, 36).padding(.vertical, 24)
                .frame(maxHeight: .infinity)
                bottomControls
            }
        }
        .toast($toast)
        .onAppear { heading.start() }
        .onDisappear { heading.stop(); vm.cancelRecording() }
        .onReceive(ticker) { _ in tick() }
        .sheet(isPresented: $picking) {
            ScanUploadPicker { frames in
                picking = false
                loadingUpload = false
                guard let frames = frames else { return }
                if frames.isEmpty {
                    toast = tr("Couldn't open that file — pick another one.", "यह फ़ाइल खुल नहीं पाई — कोई दूसरी चुनें।")
                } else {
                    vm.analyzeFrames(frames)
                }
            } onLoading: {
                loadingUpload = true
            }
            .ignoresSafeArea()
        }
    }

    private var topBar: some View {
        HStack {
            RoundIconButton(icon: "xmark", label: tr("Close", "बंद करें")) {
                vm.cancelRecording()
                onClose()
            }
            Spacer()
            if vm.recording {
                HStack(spacing: 7) {
                    Circle().fill(Color.white).frame(width: 7, height: 7)
                    Text(String(format: "REC %02d:%02d", vm.recordSeconds / 60, vm.recordSeconds % 60))
                        .font(.vt(12, .bold)).foregroundColor(.white)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color(hex: 0xEF4444)))
            } else {
                Text(tr("Scan your home", "अपना घर स्कैन करें")).font(.vt(14, .semibold)).foregroundColor(.white)
            }
            Spacer()
            Color.clear.frame(width: 38, height: 38)
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private var facingChip: some View {
        HStack(spacing: 6) {
            Image(systemName: "safari").font(.system(size: 13)).foregroundColor(.vastuSun)
            Text(facingNow().map { tr("Facing ", "दिशा: ") + CompassDirection.of(degrees: $0.degrees).localName + " · \(Int($0.degrees.rounded()) % 360)°" }
                 ?? tr("No compass — \(AnanyaAgent.name) will judge from the video", "कम्पास नहीं — \(AnanyaAgent.nameHi) वीडियो से अंदाज़ा लगाएँगी"))
                .font(.vt(11, .semibold)).foregroundColor(.white)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.14)))
    }

    private var bottomControls: some View {
        let recording = vm.recording
        return VStack(spacing: 18) {
            Text(recording ? tr("Keep going — walk slowly through every room. Tap stop when done.", "चलते रहें — हर कमरे में धीरे-धीरे घूमें। हो जाने पर रोकें दबाएँ।")
                           : tr("Start at the main door and walk slowly through each room.", "मुख्य दरवाज़े से शुरू करें और हर कमरे में धीरे-धीरे घूमें।"))
                .font(.vt(12.5, .regular)).foregroundColor(.white.opacity(0.85)).multilineTextAlignment(.center).lineSpacing(3)
                .frame(maxWidth: 270)
            HStack {
                SquareButton(label: tr("Upload", "अपलोड"), enabled: !recording && !loadingUpload) { picking = true } content: {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 19)).foregroundColor(.white)
                }
                .accessibilityLabel(tr("Upload a video or photo", "वीडियो या फ़ोटो अपलोड करें"))
                Spacer()
                Button(action: toggleRecording) {
                    ZStack {
                        Circle().stroke(Color.white, lineWidth: 4).frame(width: 78, height: 78)
                        RoundedRectangle(cornerRadius: recording ? 8 : 30).fill(Color(hex: 0xEF4444))
                            .frame(width: recording ? 28 : 60, height: recording ? 28 : 60)
                    }
                    .animation(.easeInOut(duration: 0.2), value: recording)
                }
                .buttonStyle(.plain)
                .disabled(loadingUpload || (hasCamera && !viewfinder.isReady))
                .accessibilityLabel(recording ? tr("Stop and analyse", "रोकें और विश्लेषण करें") : tr("Record", "रिकॉर्ड करें"))
                Spacer()
                SquareButton(label: tr("Flip", "पलटें"), enabled: hasCamera && !recording) { viewfinder.flip() } content: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 19)).foregroundColor(.white)
                }
                .accessibilityLabel(tr("Switch camera", "कैमरा बदलें"))
            }
            Text(recording ? tr("Tap to stop and analyse", "रोककर विश्लेषण के लिए टैप करें")
                           : tr("Record a video or upload one · First 10 min free", "वीडियो रिकॉर्ड या अपलोड करें · पहले 10 मिनट मुफ़्त"))
                .font(.vt(10.5, .regular)).foregroundColor(.white.opacity(0.55))
        }
        .padding(.horizontal, 24).padding(.bottom, 34)
    }

    /// Which way the camera faces now (the front camera looks the opposite way to the phone's back).
    private func facingNow() -> PhotoFacing? {
        guard let degrees = heading.degrees else { return nil }
        return PhotoFacing(degrees: viewfinder.useFrontCamera ? (degrees + 180).truncatingRemainder(dividingBy: 360) : degrees, source: .compass)
    }

    private func askCamera() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                hasCamera = granted
                if !granted { toast = tr("Turn on camera access for Vastu Talks in Settings.", "सेटिंग्स में Vastu Talks के लिए कैमरा चालू करें।") }
            }
        }
    }

    private func toggleRecording() {
        if vm.recording {
            vm.stopRecording()
        } else if !hasCamera {
            askCamera()
        } else if viewfinder.isReady {
            recordStarted = Date()
            lastFrameAt = -Double.infinity
            vm.startRecording()
        }
    }

    /// While recording: tick the timer, and take a frame from the preview every few
    /// seconds (preferring moments the phone is held upright), with its direction.
    private func tick() {
        guard vm.recording else { return }
        let elapsed = Date().timeIntervalSince(recordStarted)
        vm.recordSeconds = Int(elapsed)
        if Int(elapsed) >= maxRecordSeconds {
            vm.stopRecording()
            return
        }
        let every = frameEverySeconds * pow(2, Double(vm.thinnings))
        let due = elapsed - lastFrameAt >= every
        let upright = heading.degrees == nil || heading.isUpright
        if due && (upright || elapsed - lastFrameAt >= every * 2), let shot = viewfinder.snapshot(maxSide: frameMaxSide) {
            vm.addFrame(WallPhoto(image: shot, facing: facingNow()))
            lastFrameAt = elapsed
        }
    }
}

/// White corner brackets framing the shot.
private struct ScanCorners: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, len: CGFloat = 28
            Path { p in
                p.move(to: CGPoint(x: 0, y: len)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: len, y: 0))
                p.move(to: CGPoint(x: w - len, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: len))
                p.move(to: CGPoint(x: w, y: h - len)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - len, y: h))
                p.move(to: CGPoint(x: len, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - len))
            }
            .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

/// Picks a video (frames pulled from it, directions unknown) or a photo
/// (with its saved compass heading, if any) for the home scan. Gets nil if
/// nothing was picked, an empty list if the file couldn't be read.
private struct ScanUploadPicker: UIViewControllerRepresentable {
    let onPicked: ([WallPhoto]?) -> Void
    let onLoading: () -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .any(of: [.videos, .images])
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked, onLoading: onLoading) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPicked: ([WallPhoto]?) -> Void
        let onLoading: () -> Void
        init(onPicked: @escaping ([WallPhoto]?) -> Void, onLoading: @escaping () -> Void) {
            self.onPicked = onPicked
            self.onLoading = onLoading
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else { return onPicked(nil) }
            onLoading()
            let done: ([WallPhoto]) -> Void = { frames in DispatchQueue.main.async { self.onPicked(frames) } }
            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                    // The file is only ours until this returns: copy it out first.
                    guard let url = url else { return done([]) }
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("scan_\(UUID().uuidString).\(url.pathExtension)")
                    guard (try? FileManager.default.copyItem(at: url, to: copy)) != nil else { return done([]) }
                    let video = MediaLoader.video(copy, maxFrames: RoomScanViewModel.maxSent, frameMaxSide: frameMaxSide)
                    try? FileManager.default.removeItem(at: copy)
                    done(video?.frames.map { WallPhoto(image: $0, facing: nil) } ?? [])
                }
            } else {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let photo = data.flatMap({ MediaLoader.photo(data: $0) }) else { return done([]) }
                    done([WallPhoto(image: photo.image, facing: photo.exifHeading.map { PhotoFacing(degrees: $0, source: .photo) })])
                }
            }
        }
    }
}

private struct AnalyzingStage: View {
    @ObservedObject var vm: RoomScanViewModel

    var body: some View {
        VStack(spacing: 0) {
            if vm.stage == .failed {
                HStack(spacing: 8) {
                    ForEach(Array(vm.walls.prefix(5).enumerated()), id: \.offset) { _, wall in
                        Image(uiImage: wall.image).resizable().scaledToFill()
                            .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                Text(tr("Couldn't analyse the room right now.", "अभी कमरे का विश्लेषण नहीं हो पाया।"))
                    .font(.vt(17, .bold)).foregroundColor(CallTones.textPrimary).multilineTextAlignment(.center).padding(.top, 24)
                Text(tr("Check your internet connection and try again.", "इंटरनेट कनेक्शन देखें और फिर से कोशिश करें।"))
                    .font(.vt(14, .medium)).foregroundColor(CallTones.textMuted).multilineTextAlignment(.center).padding(.top, 6)
                HStack(spacing: 12) {
                    PillButton(label: tr("Record again", "फिर रिकॉर्ड करें"), outlined: true) { vm.backToCapture() }
                    PillButton(label: tr("Try again", "फिर कोशिश करें")) { vm.analyze() }
                }
                .padding(.top, 20)
            } else {
                AiOrb(size: 120, spinSeconds: 2.5, iconSize: 46).padding(.bottom, 28)
                Text(tr("\(AnanyaAgent.name) is analysing your home", "\(AnanyaAgent.nameHi) आपके घर का विश्लेषण कर रही है"))
                    .font(.vt(19, .bold)).foregroundColor(.white).multilineTextAlignment(.center).padding(.top, 24)
                Text(tr("This takes a few seconds", "इसमें कुछ सेकंड लगते हैं"))
                    .font(.vt(12, .regular)).foregroundColor(.white.opacity(0.65)).padding(.top, 6).padding(.bottom, 24)
                AnalysisSteps()
            }
        }
        .padding(.horizontal, 32).padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0x0F0B2E), Color(hex: 0x241A5C), Color(hex: 0x3B1D6E)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }
}

/// The analysis steps, ticked off as time passes (the model doesn't report
/// progress), with a bar that eases towards full but waits for the result.
private struct AnalysisSteps: View {
    @State private var started = Date()

    var body: some View {
        let steps = [
            tr("Detecting rooms & layout", "कमरे और बनावट पहचाने जा रहे हैं"),
            tr("Mapping directions", "दिशाएँ तय की जा रही हैं"),
            tr("Checking the five elements", "पंच तत्व जाँचे जा रहे हैं"),
            tr("Calculating your Vastu score", "आपका वास्तु स्कोर निकाला जा रहा है")
        ]
        TimelineView(.periodic(from: started, by: 0.5)) { context in
            let elapsed = context.date.timeIntervalSince(started)
            let done = min(Int(elapsed / 4), steps.count - 1)
            let fraction = 1 - exp(-elapsed / 12)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, label in
                    let ticked = i < done
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(ticked ? Color.vastuSun : .clear)
                            Circle().stroke(ticked ? Color.vastuSun : Color.white.opacity(0.4), lineWidth: 1.5)
                            if ticked { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: 0x14103A)) }
                        }
                        .frame(width: 22, height: 22)
                        Text(label).font(.vt(13, .medium)).foregroundColor(.white)
                    }
                    .opacity(i <= done ? 1 : 0.4)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.12))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(LinearGradient(colors: [.vastuLilac, .vastuSun], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * fraction)
                    }
                }
                .frame(height: 6).padding(.top, 16)
                Text(tr("\(Int(fraction * 100))% complete", "\(Int(fraction * 100))% पूरा"))
                    .font(.vt(11, .regular)).foregroundColor(.white.opacity(0.6)).frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Result

/// Ananya's read of the scanned room: the score, each wall's photo with her
/// findings numbered on it, and the list of what to fix, most important
/// first. Tapping a finding spotlights it on its photo.
private struct RoomResultView: View {
    @ObservedObject var vm: RoomScanViewModel
    let onBack: () -> Void
    let onAskAgent: () -> Void

    @State private var shownPhoto = 0
    @State private var selected: Int?
    @State private var didSetInitialPhoto = false

    var body: some View {
        if let analysis = vm.analysis {
            let walls = vm.walls
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            RoundIconButton(icon: "chevron.left", label: tr("Back", "वापस"), action: onBack)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(analysis.room) · \(tr("analysis", "विश्लेषण"))").font(.vt(18)).foregroundColor(CallTones.textPrimary)
                                Text(walls.contains { $0.facing != nil }
                                     ? tr("\(walls.count) frames from your video · directions from the compass", "वीडियो के \(walls.count) फ़्रेम · कम्पास से मापी दिशा")
                                     : tr("\(walls.count) frames from your video", "वीडियो के \(walls.count) फ़्रेम"))
                                    .font(.vt(13, .medium)).foregroundColor(CallTones.textMuted)
                            }
                        }

                        ScoreCard(score: analysis.score, verdict: analysis.verdict, summary: analysis.summary)

                        if walls.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(walls.enumerated()), id: \.offset) { i, wall in
                                        // Frames with findings catch the eye: a dot after the label.
                                        let marked = analysis.findings.contains { $0.photo == i }
                                        ChoiceChip(label: "\(i + 1)" + (wall.facing.map { " · " + $0.direction.short } ?? "") + (marked ? " •" : ""),
                                                   chosen: i == shownPhoto) {
                                            shownPhoto = i
                                            selected = nil
                                        }
                                    }
                                }
                            }
                        }

                        if walls.indices.contains(shownPhoto) {
                            MarkedPhoto(wall: walls[shownPhoto], findings: analysis.findings.filter { $0.photo == shownPhoto },
                                        selected: selected, onSelect: { selected = selected == $0 ? nil : $0 })
                                .id("photo")
                        }

                        if !analysis.findings.isEmpty {
                            HStack(alignment: .lastTextBaseline) {
                                Text(tr("What to fix", "क्या ठीक करें")).font(.vt(17)).foregroundColor(CallTones.textPrimary)
                                Spacer()
                                Text(tr("Most important first", "ज़रूरी पहले")).font(.vt(13, .medium)).foregroundColor(CallTones.textMuted)
                            }
                        }
                        ForEach(analysis.findings) { finding in
                            FindingCard(finding: finding, isSelected: selected == finding.number,
                                        onTap: {
                                            selected = selected == finding.number ? nil : finding.number
                                            shownPhoto = finding.photo
                                            withAnimation { proxy.scrollTo("photo", anchor: .top) }
                                        },
                                        onShowMap: { vm.showOnMap(finding) })
                        }

                        Text(tr("Directions come from the phone's compass (about ±10°). If one looks wrong, scan again holding the phone away from metal and electronics.",
                                "दिशा फ़ोन के कम्पास से ली गई है (सटीकता लगभग ±10°)। गलत लगे तो फ़ोन को धातु और इलेक्ट्रॉनिक्स से दूर रखकर फिर से स्कैन करें।"))
                            .font(.vt(12, .medium)).foregroundColor(Color(hex: 0x8D87A6)).lineSpacing(4)

                        PillButton(label: tr("Ask \(AnanyaAgent.name) about this room", "\(AnanyaAgent.name) से इस कमरे के बारे में पूछें"),
                                   outlined: true, fullWidth: true, action: onAskAgent)
                        PillButton(label: tr("Scan again", "फिर से स्कैन करें"), fullWidth: true) { vm.rescan() }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
            }
            .onAppear {
                guard !didSetInitialPhoto else { return }
                didSetInitialPhoto = true
                shownPhoto = analysis.findings.first?.photo ?? 0
            }
        }
    }
}

private struct ScoreCard: View {
    let score: Int
    let verdict: String
    let summary: String

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(ScanTones.track, lineWidth: 8)
                Circle().trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(Color.vastuPrimary, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(score)").font(.system(size: 22, weight: .heavy)).foregroundColor(CallTones.textPrimary)
                    Text("/ 100").font(.vt(11, .medium)).foregroundColor(CallTones.textMuted)
                }
            }
            .frame(width: 72, height: 72)
            .padding(2)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Vastu score", "वास्तु स्कोर") + (verdict.isEmpty ? "" : " · \(verdict)"))
                    .font(.vt(16)).foregroundColor(CallTones.textPrimary)
                if !summary.isEmpty {
                    Text(summary).font(.vt(14, .medium)).foregroundColor(ScanTones.body).lineSpacing(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(CallTones.surface))
    }
}

/// The wall photo at its own shape, with each finding outlined in its
/// severity colour and numbered. With a selected finding, the others fade.
private struct MarkedPhoto: View {
    let wall: WallPhoto
    let findings: [RoomFinding]
    let selected: Int?
    let onSelect: (Int) -> Void

    var body: some View {
        let ratio = wall.image.size.width / max(wall.image.size.height, 1)
        ZStack {
            RoundedRectangle(cornerRadius: 20).fill(CallTones.surface)
            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    Image(uiImage: wall.image).resizable().frame(width: size.width, height: size.height)
                    Canvas { ctx, canvasSize in
                        for f in findings {
                            let alpha = selected == nil || selected == f.number ? 1.0 : 0.3
                            let width: CGFloat = selected == f.number ? 4 : 2.5
                            switch f.mark {
                            case let .rect(x, y, w, h, _, _)?:
                                let rect = CGRect(x: x / 100 * canvasSize.width, y: y / 100 * canvasSize.height,
                                                  width: w / 100 * canvasSize.width, height: h / 100 * canvasSize.height)
                                ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(f.severity.color.opacity(alpha)), lineWidth: width)
                            case let .circle(x, y, r, _, _)?:
                                let radius = max(r / 100 * canvasSize.width, 14)
                                let center = CGPoint(x: x / 100 * canvasSize.width, y: y / 100 * canvasSize.height)
                                ctx.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                                           with: .color(f.severity.color.opacity(alpha)), lineWidth: width)
                            default:
                                break
                            }
                        }
                    }
                    ForEach(findings) { f in
                        if let center = badgeCenter(f, ratio: ratio) {
                            let alpha = selected == nil || selected == f.number ? 1.0 : 0.4
                            Button { onSelect(f.number) } label: {
                                Text("\(f.number)").font(.system(size: 15, weight: .heavy)).foregroundColor(Color(hex: 0x1A0E06))
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(f.severity.color.opacity(alpha)))
                                    .overlay(Circle().stroke(Color.white.opacity(alpha), lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(f.title)
                            .position(x: center.x / 100 * size.width, y: center.y / 100 * size.height)
                        }
                    }
                    if let facing = wall.facing {
                        HStack(spacing: 6) {
                            Image(systemName: "safari").font(.system(size: 13)).foregroundColor(.white)
                            Text(tr("Camera facing: ", "कैमरे की दिशा: ") + "\(facing.direction.localName) · \(Int(facing.degrees.rounded()) % 360)°")
                                .font(.vt(13)).foregroundColor(.white)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 14).fill(ScanTones.scrim))
                        .padding(12)
                    }
                }
            }
            .aspectRatio(ratio, contentMode: .fit)
        }
        .frame(maxWidth: .infinity, maxHeight: 460)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    /// Where a finding's number sits, in percent of the photo.
    private func badgeCenter(_ f: RoomFinding, ratio: CGFloat) -> CGPoint? {
        switch f.mark {
        case let .rect(x, y, w, h, _, _)?: return CGPoint(x: x + w / 2, y: y + h / 2)
        case let .circle(x, y, r, _, _)?: return CGPoint(x: x + r * 0.7, y: y + r * 0.7 * Double(ratio))
        default: return nil
        }
    }
}

private struct FindingCard: View {
    let finding: RoomFinding
    let isSelected: Bool
    let onTap: () -> Void
    let onShowMap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                NumberBadge(finding: finding)
                VStack(alignment: .leading, spacing: 2) {
                    Text(finding.title).font(.vt(16)).foregroundColor(CallTones.textPrimary)
                    if finding.severity == .good {
                        Text(tr("Well placed · no change needed", "सही जगह · कोई बदलाव नहीं")).font(.vt(13, .medium)).foregroundColor(CallTones.textMuted)
                    }
                }
                Spacer(minLength: 4)
                if finding.severity == .good {
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundColor(ScanTones.good)
                } else {
                    Text(finding.severity == .major ? tr("Major", "बड़ी") : tr("Minor", "छोटी"))
                        .font(.vt(12)).foregroundColor(finding.severity.color)
                        .padding(.horizontal, 10).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 10).fill(finding.severity.color.opacity(0.16)))
                }
            }
            if !finding.why.isEmpty && (finding.severity != .good || isSelected) {
                Text(finding.why).font(.vt(14, .medium)).foregroundColor(ScanTones.body).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if finding.severity == .major && !finding.remedies.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Fixes without moving it", "बिना शिफ्ट किए उपाय")).font(.vt(13)).foregroundColor(CallTones.textMuted)
                    ForEach(finding.remedies, id: \.self) {
                        Text("• \($0)").font(.vt(14, .medium)).foregroundColor(CallTones.textPrimary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(CallTones.ink))
            }
            if finding.betterZone != nil {
                Button(action: onShowMap) {
                    Text(tr("See the new spot on the map", "नक्शे पर नई जगह देखें")).font(.vt(14)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12).fill(finding.severity == .major ? Color.vastuPrimary : .clear))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.vastuPrimary, lineWidth: finding.severity == .major ? 0 : 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(CallTones.surface))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(
            isSelected ? finding.severity.color : finding.severity == .major ? Color(hex: 0x3A2B24) : .clear,
            lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

private struct NumberBadge: View {
    let finding: RoomFinding
    var size: CGFloat = 28

    var body: some View {
        Text("\(finding.number)").font(.system(size: size / 2, weight: .heavy)).foregroundColor(Color(hex: 0x1A0E06))
            .frame(width: size, height: size)
            .background(Circle().fill(finding.severity.color))
    }
}

// MARK: - Map

/// Top-down map of the room as the nine Vastu zones, North up: every
/// finding in its zone, and for the chosen finding a dashed arrow to the
/// zone it should move to, plus questions to check the move is practical
/// and what to do if it isn't.
private struct RoomMapView: View {
    @ObservedObject var vm: RoomScanViewModel
    @State private var answers: [Int: Bool] = [:]

    var body: some View {
        if let analysis = vm.analysis, let focus = vm.mapFinding, let target = focus.betterZone {
            let cantMove = answers.values.contains(false)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        RoundIconButton(icon: "chevron.left", label: tr("Back", "वापस")) { vm.closeMap() }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("New spot for the \(focus.objectName)", "\(focus.objectName) की नई जगह")).font(.vt(18)).foregroundColor(CallTones.textPrimary)
                            Text(tr("Top-down map of the room", "कमरे का ऊपर से नक्शा")).font(.vt(13, .medium)).foregroundColor(CallTones.textMuted)
                        }
                    }

                    VStack(spacing: 6) {
                        sideLabel("\(CompassDirection.n.localName) ↑")
                        HStack(spacing: 0) {
                            sideLabel(String(CompassDirection.w.localName.prefix(1))).frame(width: 26)
                            ZoneGrid(findings: analysis.findings, focus: focus, target: target)
                            sideLabel(String(CompassDirection.e.localName.prefix(1))).frame(width: 26)
                        }
                        sideLabel(CompassDirection.s.localName)
                    }
                    .padding(.top, 14).padding(.bottom, 18)
                    .background(RoundedRectangle(cornerRadius: 20).fill(CallTones.surface))

                    FlowLayoutLegend(findings: analysis.findings.filter { $0.zone != nil })

                    if !focus.checks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(tr("Is this possible?", "क्या यह संभव है?")).font(.vt(16)).foregroundColor(CallTones.textPrimary)
                            ForEach(Array(focus.checks.enumerated()), id: \.offset) { i, check in
                                HStack(spacing: 8) {
                                    Text(check).font(.vt(14, .medium)).foregroundColor(ScanTones.body).frame(maxWidth: .infinity, alignment: .leading)
                                    ChoiceChip(label: tr("Yes", "हाँ"), chosen: answers[i] == true) { answers[i] = true }
                                    ChoiceChip(label: tr("No", "नहीं"), chosen: answers[i] == false) { answers[i] = false }
                                }
                            }
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18).fill(CallTones.surface))
                    }

                    if !focus.remedies.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("Can't move it?", "शिफ्ट नहीं कर सकते?")).font(.vt(15)).foregroundColor(CallTones.textPrimary)
                            Text(tr("Leave the \(focus.objectName) where it is and:", "\(focus.objectName) जहाँ है वहीं रहने दें और:"))
                                .font(.vt(14, .medium)).foregroundColor(ScanTones.body)
                            ForEach(focus.remedies, id: \.self) {
                                Text("• \($0)").font(.vt(14, .medium)).foregroundColor(CallTones.textPrimary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18).fill(cantMove ? CallTones.surface : CallTones.ink))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(cantMove ? Color.vastuPrimary : ScanTones.track, lineWidth: cantMove ? 2 : 1))
                    }

                    PillButton(label: tr("Scan again after the changes", "बदलाव के बाद फिर से स्कैन करें"), fullWidth: true) { vm.rescan() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
    }

    private func sideLabel(_ text: String) -> some View {
        Text(text).font(.vt(13)).foregroundColor(CallTones.textMuted).multilineTextAlignment(.center)
    }
}

/// The 3×3 zone grid with each finding in its zone and the suggested move drawn as a dashed arrow.
private struct ZoneGrid: View {
    let findings: [RoomFinding]
    let focus: RoomFinding
    let target: RoomZone

    var body: some View {
        GeometryReader { geo in
            let cell = geo.size.width / 3
            ZStack(alignment: .topLeading) {
                CallTones.ink
                ForEach(RoomZone.allCases, id: \.self) { zone in
                    ZoneCell(zone: zone, findings: findings.filter { $0.zone == zone }, focus: focus, isTarget: zone == target)
                        .frame(width: cell, height: cell, alignment: .topLeading)
                        .offset(x: cell * CGFloat(zone.col), y: cell * CGFloat(zone.row))
                }
                if let from = focus.zone {
                    MoveArrow(start: center(from, cell), end: center(target, cell))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: 0x8C86A6), lineWidth: 4))
    }

    private func center(_ zone: RoomZone, _ cell: CGFloat) -> CGPoint {
        CGPoint(x: cell * (CGFloat(zone.col) + 0.5), y: cell * (CGFloat(zone.row) + 0.62))
    }
}

/// One zone of the grid: its name and the numbered findings in it.
private struct ZoneCell: View {
    let zone: RoomZone
    let findings: [RoomFinding]
    let focus: RoomFinding
    let isTarget: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(zone.label).font(.vt(10, isTarget ? .bold : .regular))
                .foregroundColor(isTarget ? Color(hex: 0xC9B8FF) : Color(hex: 0x6E6889))
                .lineLimit(2)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 22), spacing: 3)], alignment: .leading, spacing: 3) {
                ForEach(findings) { f in
                    Text("\(f.number)").font(.system(size: 11, weight: .heavy)).foregroundColor(Color(hex: 0x1A0E06))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(f.severity.color.opacity(f == focus ? 1 : 0.55)))
                }
            }
            if isTarget {
                Text(tr("New spot", "नई जगह")).font(.vt(10)).foregroundColor(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.vastuPrimary))
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isTarget ? Color.vastuPrimary.opacity(0.14) : .clear)
        .overlay(Rectangle().stroke(ScanTones.track, lineWidth: 0.5))
    }
}

/// The suggested move: a dashed line from the thing's zone to its new one.
private struct MoveArrow: View {
    let start: CGPoint
    let end: CGPoint

    var body: some View {
        ZStack {
            Path { p in
                p.move(to: start)
                p.addLine(to: end)
            }
            .stroke(Color.vastuPrimary, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
            Circle().fill(Color.vastuPrimary).frame(width: 10, height: 10).position(end)
        }
    }
}

/// "1 TV  2 Bed …" with each finding's severity colour, wrapping onto new lines.
private struct FlowLayoutLegend: View {
    let findings: [RoomFinding]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(findings) { f in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(f.severity.color).frame(width: 12, height: 12)
                    Text("\(f.number) \(f.objectName)").font(.vt(12, .medium)).foregroundColor(ScanTones.body).lineLimit(1)
                }
            }
        }
    }
}

// MARK: - Shared pieces

private struct OverlayPill: View {
    let text: String
    let color: Color
    let showCheck: Bool

    var body: some View {
        HStack(spacing: 6) {
            if showCheck { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundColor(color) }
            Text(text).font(.vt(13)).foregroundColor(color)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 16).fill(ScanTones.scrim))
    }
}

private struct ChoiceChip: View {
    let label: String
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.vt(14, chosen ? .bold : .regular)).foregroundColor(chosen ? .white : ScanTones.body)
                .padding(.horizontal, 14).frame(height: 36)
                .background(Capsule().fill(chosen ? Color.vastuPrimary : .clear))
                .overlay(Capsule().stroke(chosen ? .clear : ScanTones.track, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct RoundIconButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle().fill(CallTones.surface).frame(width: 44, height: 44)
                .overlay(Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundColor(CallTones.textPrimary))
        }
        .accessibilityLabel(label)
    }
}

/// A frosted square button with a small label under it (Upload, Flip).
private struct SquareButton<Content: View>: View {
    let label: String
    var enabled = true
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)).frame(width: 48, height: 48)
                    .overlay(content())
                Text(label).font(.vt(10.5, .medium)).foregroundColor(.white).lineLimit(1)
            }
            .frame(width: 64)
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Filled (or outlined) rounded button with a text label.
struct PillButton: View {
    let label: String
    var outlined = false
    var fullWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.vt(15)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 20)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: 48)
                .background(Capsule().fill(outlined ? .clear : Color.vastuPrimary))
                .overlay(Capsule().stroke(outlined ? Color.vastuPrimary : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
