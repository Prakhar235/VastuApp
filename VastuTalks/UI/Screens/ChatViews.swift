import FirebaseFirestore
import SwiftUI

/// All of the signed-in user's chats, most recent first, with unread counts.
struct ChatsListView: View {
    let onBack: () -> Void
    let onOpenChat: (_ otherUid: String, _ otherName: String) -> Void

    @State private var chats: [Chat]?
    @State private var registration: ListenerRegistration?
    /// Chats saved without the other person's name: looked up in the expert directory.
    @State private var lookedUpNames: [String: String] = [:]
    @ObservedObject private var safety = SafetyStore.shared
    private let repository = ChatRepository()

    var body: some View {
        let myUid = repository.myUid ?? ""
        VStack(spacing: 0) {
            BackHeader(title: "Messages", titleSize: 18, onBack: onBack)
                .padding(.horizontal, 8).padding(.vertical, 8)
            // Chats with people this user blocked are hidden (unblock in Settings).
            if let list = chats.map({ $0.filter { !safety.isBlocked($0.otherUid(me: myUid)) } }) {
                if list.isEmpty {
                    Spacer()
                    Text("No messages yet. Open an expert's profile and tap Chat to start a conversation.")
                        .font(.vt(14, .medium)).foregroundColor(.textSecondary).multilineTextAlignment(.center).padding(32)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(list) { chat in
                                let other = chat.otherUid(me: myUid)
                                let name = chat.names[other].flatMap { $0.isEmpty ? nil : $0 } ?? lookedUpNames[other] ?? "…"
                                Button { onOpenChat(other, name == "…" ? "" : name) } label: {
                                    ChatRow(chat: chat, myUid: myUid, otherUid: other, name: name)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
            } else {
                Spacer()
            }
        }
        .background(Color.surfaceLight.ignoresSafeArea())
        .onAppear {
            guard registration == nil else { return }
            registration = repository.listenMyChats { chats = $0 }
            if registration == nil { chats = [] }
        }
        .onChange(of: chats) { list in
            let missing = Set((list ?? []).map { $0.otherUid(me: myUid) }.filter { uid in
                lookedUpNames[uid] == nil &&
                    (list ?? []).contains { $0.otherUid(me: myUid) == uid && ($0.names[uid] ?? "").isEmpty }
            })
            for uid in missing {
                lookedUpNames[uid] = "…" // once per person
                Task {
                    let name = (try? await UserRepository().getExpert(uid))??.name ?? ""
                    lookedUpNames[uid] = name.isEmpty ? "VastuTalks user" : name
                }
            }
        }
        .onDisappear {
            registration?.remove()
            registration = nil
        }
    }
}

private struct ChatRow: View {
    let chat: Chat
    let myUid: String
    let otherUid: String
    let name: String

    var body: some View {
        let unread = chat.unread[myUid] ?? 0
        HStack(spacing: 12) {
            ProfileAvatar(photo: chat.photos[otherUid] ?? "", name: name, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.vt(15)).foregroundColor(.vastuCharcoal).lineLimit(1)
                Text((chat.lastSenderUid == myUid ? "You: " : "") + chat.lastMessage)
                    .font(.vt(13, unread > 0 ? .bold : .regular))
                    .foregroundColor(unread > 0 ? .vastuCharcoal : .textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(timeAgo(chat.lastMessageAtMillis)).font(.vt(11, .regular)).foregroundColor(.textSecondary)
                if unread > 0 {
                    Text(unread > 9 ? "9+" : "\(unread)").font(.vt(10)).foregroundColor(.white)
                        .frame(width: 20, height: 20).background(Circle().fill(Color.vastuPrimary))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .contentShape(Rectangle())
    }
}

/// One chat between the signed-in user and `otherUid` (a user or an expert).
@MainActor
final class ConversationViewModel: ObservableObject {
    let otherUid: String
    /// As passed in; filled from their expert entry or the chat when that was blank.
    @Published private(set) var otherName: String
    let myUid: String
    let chatId: String

    @Published private(set) var messages: [ChatMessage] = []
    /// The other person's photo as saved in the chat (users' profiles are private).
    @Published private(set) var chatPhoto = ""
    /// Set if the other person is an expert (then calls are offered too).
    @Published private(set) var otherExpert: ExpertProfile?
    /// The expert's details came from the server, not an old copy kept on the phone:
    /// only then is it known whether they're there, and so whether the chat is paid.
    @Published private(set) var expertConfirmed = false
    @Published var input = ""
    @Published var image: UIImage?
    @Published private(set) var sending = false
    @Published private(set) var error: String?

    private let chats = ChatRepository()
    private let users = UserRepository()
    @Published private(set) var me: UserProfile?
    private var registrations: [ListenerRegistration] = []
    private var started = false

    init(otherUid: String, otherName: String) {
        self.otherUid = otherUid
        self.otherName = otherName
        myUid = chats.myUid ?? ""
        chatId = ChatRepository.chatId(myUid, otherUid)
    }

    var otherPhoto: String {
        if let photo = otherExpert?.photo, !photo.isEmpty { return photo }
        return chatPhoto
    }

    /// A client chatting with an expert pays the expert's chat fee; experts never pay.
    var billable: Bool { otherExpert != nil && me.map { $0.role != UserRole.vastuExpert.rawValue } == true }

    func start() {
        guard !started else { return }
        started = true
        registrations.append(chats.listenMessages(chatId: chatId) { [weak self] list in
            Task { @MainActor in self?.messages = list }
        })
        if let r = chats.listenMyChats({ [weak self] list in
            Task { @MainActor in
                guard let self = self else { return }
                let chat = list.first { $0.id == self.chatId }
                self.chatPhoto = chat?.photos[self.otherUid] ?? ""
                if self.otherName.isEmpty || self.otherName == "VastuTalks user",
                   let saved = chat?.names[self.otherUid], !saved.isEmpty {
                    self.otherName = saved
                }
            }
        }) { registrations.append(r) }
        if let r = users.listenMyProfile({ [weak self] profile in
            Task { @MainActor in self?.me = profile }
        }) { registrations.append(r) }
        let openedOffline = !Connectivity.shared.online
        Task { [weak self, users, otherUid] in
            let expert = try? await users.getExpert(otherUid)
            self?.loaded(expert, confirmed: !openedOffline)
            guard openedOffline else { return }
            // Opened offline: look again once there's internet (a few tries, as it takes a moment to settle).
            var tries = 0
            while tries < 10, self?.started == true {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard Connectivity.shared.online else { continue }
                tries += 1
                if let fresh = try? await users.getExpert(otherUid, fromServer: true) {
                    self?.loaded(fresh, confirmed: true)
                    return
                }
            }
        }
    }

    private func loaded(_ expert: ExpertProfile?, confirmed: Bool) {
        if let expert = expert {
            otherExpert = expert
            if confirmed { expertConfirmed = true }
        }
        if otherName.isEmpty || otherName == "VastuTalks user" {
            if let name = otherExpert?.name, !name.isEmpty { otherName = name }
            if otherName.isEmpty { otherName = "VastuTalks user" }
        }
    }

    func stop() {
        registrations.forEach { $0.remove() }
        registrations = []
        started = false
    }

    func markRead() {
        // Not while offline: it would be queued, and later clear the count of messages not seen yet.
        guard Connectivity.shared.online else { return }
        Task { await chats.markRead(chatId: chatId) }
    }

    var canSend: Bool { (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil) && !sending }

    func send() {
        guard canSend else { return }
        guard let profile = me else {
            error = "Still loading your profile — try again in a moment."
            return
        }
        sending = true
        error = nil
        let text = input
        let picture = image
        Task {
            do {
                let id = try await chats.send(otherUid: otherUid, me: (profile.name, profile.photo),
                                     other: (otherName == "VastuTalks user" ? "" : otherName, otherExpert?.photo ?? ""), text: text, image: picture) { [weak self] refusal in
                    Task { @MainActor in self?.refused(refusal, text: text, picture: picture) }
                }
                // It's in the chat now (marked as waiting until the server has it).
                if input == text { input = "" }
                if image === picture { image = nil }
                if !Connectivity.shared.online {
                    OfflineOutbox.shared.add(uid: myUid, chatId: chatId, messageId: id, otherUid: otherUid,
                                             otherName: otherName == "VastuTalks user" ? "" : otherName)
                }
            } catch {
                self.error = "Couldn't send: \(error.localizedDescription)"
            }
            sending = false
        }
    }

    /// Refused by the server, so it's gone from the chat: give the text back.
    private func refused(_ refusal: Error, text: String, picture: UIImage?) {
        error = "Couldn't send: \(refusal.localizedDescription)"
        if input.isEmpty { input = text }
        if image == nil { image = picture }
    }
}

struct ConversationView: View {
    let onBack: () -> Void
    /// Starts as audio; either side can turn the camera on during the call.
    let onCall: (_ expertUid: String, _ expertName: String) -> Void
    /// False when the chat is opened from inside a call (no call button then).
    var showCallButton = true

    @StateObject private var vm: ConversationViewModel
    @State private var source: MediaSource?
    @State private var toast: String?
    @ObservedObject private var safety = SafetyStore.shared
    @ObservedObject private var net = Connectivity.shared
    @State private var safetyRequest: SafetyRequest?

    // --- Paying for the chat ---
    // As in the design, a chat with an expert is a session: the expert's chat fee
    // is charged per minute from the moment it opens until the client leaves
    // (paused while the app is in the background). An expert who was offline when
    // it opened (a chat reopened from Messages) isn't there to answer, so that
    // visit isn't charged.
    @StateObject private var paid: PaidSession
    /// Whether the expert was online when the chat opened; nil until they've loaded.
    @State private var expertThere: Bool?
    @State private var left = false
    /// Seconds the conversation has been live (billed, so not while offline), for the timer and the summary.
    @State private var liveSeconds = 0
    @State private var addMoneyOpen = false
    @State private var lowDismissed = false
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Opened from inside a call (no call button): the call is already being billed.
    private var live: Bool { vm.billable && showCallButton && expertThere == true && !left }

    init(otherUid: String, otherName: String, onBack: @escaping () -> Void,
         onCall: @escaping (String, String) -> Void, showCallButton: Bool = true) {
        _vm = StateObject(wrappedValue: ConversationViewModel(otherUid: otherUid, otherName: otherName))
        _paid = StateObject(wrappedValue: PaidSession(kind: .expert, targetId: otherUid, label: "Chat with \(otherName)",
                                                      pauseInBackground: true, mode: "chat"))
        self.onBack = onBack
        self.onCall = onCall
        self.showCallButton = showCallButton
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    /// Leaving ends the session; with paid time in it, the client is asked to rate it (the design's finishSession).
    private func finish() {
        if !left {
            if live && paid.minutes >= 1 {
                SessionSheets.shared.rating = RatingRequest(sessionId: paid.sessionId, expertName: vm.otherName, video: false,
                                                            durationSeconds: liveSeconds, cost: paid.sessionCost, callId: "")
            }
            left = true
            paid.stop()
        }
        onBack()
    }

    var body: some View {
        ZStack(alignment: .top) {
            chat
            if live && paid.lowBalance && !lowDismissed && !paid.outOfBalance {
                LowBalanceBanner(text: "Your balance is running low. Add credits to continue this session.",
                                 onAddCredits: { addMoneyOpen = true }, onDismiss: { lowDismissed = true })
                    .padding(.top, 118)
            }
            if addMoneyOpen { AddMoneySheet(onDismiss: { addMoneyOpen = false; lowDismissed = true }) }
            // Out of money: the design's "Session Disconnected" card, then back after 3 s.
            if live && paid.outOfBalance {
                SessionEndedDialog(call: false, durationSeconds: liveSeconds, cost: paid.sessionCost) { finish() }
                    .task { try? await Task.sleep(nanoseconds: 3_000_000_000); finish() }
            }
        }
        .onChange(of: vm.expertConfirmed) { confirmed in
            if confirmed, expertThere == nil, let expert = vm.otherExpert { expertThere = expert.isPresent(at: millisNow()) }
        }
        .onChange(of: net.offline) { offline in if !offline { vm.markRead() } }
        .onChange(of: live) { paid.setActive($0) }
        .onReceive(ticker) { _ in if live && !paid.outOfBalance && !net.offline { liveSeconds += 1 } }
        .onDisappear { paid.stop() }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            header
            // Session bar for a chat with an expert: time in this chat, what it has cost and the wallet balance.
            if vm.otherExpert != nil {
                SessionBar(elapsed: liveSeconds, cost: live ? paid.sessionCost : 0,
                           low: live && (paid.lowBalance || paid.outOfBalance))
            }

            OfflineStrip(text: "You're offline. Messages will be sent when you're back online.")

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if vm.messages.isEmpty {
                            Text("Say hello to \(vm.otherName.split(separator: " ").first.map(String.init) ?? vm.otherName) — you can also send photos of your space.")
                                .font(.vt(13, .medium)).foregroundColor(.textSecondary).multilineTextAlignment(.center)
                                .padding(.top, 40).padding(.horizontal, 24)
                        }
                        ForEach(vm.messages) { message in
                            MessageBubble(message: message, mine: message.senderUid == vm.myUid,
                                          time: Self.timeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.createdAtMillis) / 1000)))
                                .id(message.id)
                        }
                    }
                    .padding(17.5)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.messages.count) { _ in
                    vm.markRead()
                    if let last = vm.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }

            if safety.isBlocked(vm.otherUid) {
                blockedBar
            } else if !(live && paid.outOfBalance) {
                composer
            }
        }
        .background(SoftWashBackground().ignoresSafeArea())
        .safetyDialogs($safetyRequest) { toast = $0 }
        .toast($toast)
        .mediaPicker($source, onPhoto: { vm.image = $0.image }, onError: { toast = $0 })
        // While this chat is open its messages are read, and don't also pop up as notifications.
        .onAppear {
            ChatRepository.openChatId = vm.chatId
            vm.start()
            vm.markRead()
        }
        .onDisappear {
            if ChatRepository.openChatId == vm.chatId { ChatRepository.openChatId = nil }
            vm.stop()
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: finish) {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.textPrimary).frame(width: 40, height: 40)
            }
            .accessibilityLabel("Back")
            ProfileAvatar(photo: vm.otherPhoto, name: vm.otherName, size: 38.5, cornerRadius: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(vm.otherName).font(.vt(13, .bold)).foregroundColor(.textPrimary).lineLimit(1)
                if let expert = vm.otherExpert {
                    let now = millisNow()
                    let present = expert.isPresent(at: now)
                    HStack(spacing: 0) {
                        Circle().fill(present ? Color(hex: 0x51CF66) : expertStatusColor(expert, now: now)).frame(width: 5.25, height: 5.25)
                        Text(" " + (present ? "Online" : expertStatusLabel(expert, now: now)))
                            .font(.vt(10.5, .medium)).foregroundColor(.textSecondary).lineLimit(1)
                    }
                }
            }
            .padding(.leading, 10.5)
            Spacer(minLength: 8)
            // Chatting with an expert: the other way to reach them.
            if showCallButton, let expert = vm.otherExpert {
                Button { onCall(expert.uid, expert.name) } label: {
                    Image(systemName: "video").font(.system(size: 16)).foregroundColor(.vastuPrimary)
                        .frame(width: 35.5, height: 35.5)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Color.vastuPrimary.opacity(0.1)))
                }
                .padding(.trailing, 8)
                .accessibilityLabel("Video call")
            }
            SafetyMenu(kind: .chat, targetUid: vm.otherUid, targetName: vm.otherName,
                       text: vm.messages.filter { $0.senderUid == vm.otherUid }.suffix(10).map(\.text).joined(separator: "\n"),
                       chatId: vm.chatId, size: 36) { safetyRequest = $0 }
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .background(Color.white.opacity(0.92).shadow(color: .black.opacity(0.08), radius: 8, y: 2).ignoresSafeArea(edges: .top))
    }

    /// In place of the composer while the other person is blocked.
    private var blockedBar: some View {
        VStack(spacing: 8) {
            Text("You blocked \(vm.otherName). They can't message or call you.")
                .font(.vt(12.5, .medium)).foregroundColor(.textSecondary).multilineTextAlignment(.center)
            Button("Unblock") {
                safetyRequest = SafetyRequest(action: .unblock, kind: .chat, targetUid: vm.otherUid, targetName: vm.otherName)
            }
            .font(.vt(13, .semibold)).foregroundColor(.vastuPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(17.5)
        .background(Color.white.opacity(0.92).ignoresSafeArea(edges: .bottom))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                composerIcon("photo", "Choose a photo") { source = .gallery }
                composerIcon("paperclip", "Take a photo") {
                    MediaPermissions.openCamera(.camera, open: { source = $0 }, onError: { toast = $0 })
                }
                composerIcon("face.smiling", "Emoji") { vm.input += "🙏" }
            }
            .padding(.bottom, 10.5)
            if let picked = vm.image {
                Image(uiImage: picked).resizable().scaledToFill()
                    .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        Button { vm.image = nil } label: {
                            Circle().fill(Color.black.opacity(0.55)).frame(width: 22, height: 22)
                                .overlay(Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(.white))
                        }
                        .padding(4)
                        .accessibilityLabel("Remove photo")
                    }
                    .padding(.bottom, 8)
            }
            if let error = vm.error {
                Text(error).font(.vt(12, .medium)).foregroundColor(.danger).padding(.bottom, 6)
            }
            HStack(spacing: 7) {
                TextField("Type your message...", text: $vm.input, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.vt(13, .regular))
                    .foregroundColor(.textPrimary)
                    .tint(.vastuPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7FAFC)))
                    .onChange(of: vm.input) { if $0.count > 2000 { vm.input = String($0.prefix(2000)) } }
                Button { vm.send() } label: {
                    Image(systemName: "paperplane.fill").font(.system(size: 16)).foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(RoundedRectangle(cornerRadius: 14).fill(vm.canSend ? AnyShapeStyle(Gradients.primaryButton) : AnyShapeStyle(Color.vastuPrimary.opacity(0.35))))
                }
                .disabled(!vm.canSend)
                .accessibilityLabel("Send")
            }
        }
        .padding(17.5)
        .background(Color.white.opacity(0.92).shadow(color: .black.opacity(0.05), radius: 10, y: -2).ignoresSafeArea(edges: .bottom))
    }

    private func composerIcon(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(.vastuPrimary)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The design's chat strip under the header when talking to an expert:
/// time in this chat, what it costs (expert chats are free for now) and the wallet.
private struct SessionBar: View {
    let elapsed: Int
    let cost: Int
    /// Red balance chip when it's running low, as in the design.
    let low: Bool
    @ObservedObject private var wallet = Wallet.shared

    var body: some View {
        HStack(spacing: 10.5) {
            chip {
                Image(systemName: "clock").font(.system(size: 13)).foregroundColor(.white)
                Text(String(format: " %02d:%02d", elapsed / 60, elapsed % 60)).font(.vt(12.25, .bold)).foregroundColor(.white)
            }
            chip {
                Text("Cost: ").font(.vt(10.5, .regular)).foregroundColor(.white.opacity(0.8))
                Text("₹\(cost)").font(.vt(12.25, .bold)).foregroundColor(.white)
            }
            Spacer(minLength: 0)
            chip(low ? Color(hex: 0xEF4444).opacity(0.8) : Color.white.opacity(0.2)) {
                Image(systemName: "wallet.pass").font(.system(size: 13)).foregroundColor(.white)
                Text(" " + wallet.balanceText).font(.vt(12.25, .bold)).foregroundColor(.white)
            }
        }
        .padding(.horizontal, 17.5).padding(.vertical, 10.5)
        .background(LinearGradient(colors: [Color(hex: 0x6C5CE7), Color(hex: 0x9333EA), Color(hex: 0x4F46E5)], startPoint: .leading, endPoint: .trailing))
    }

    private func chip<C: View>(_ background: Color = Color.white.opacity(0.2), @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 0, content: content)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 18).fill(background))
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let mine: Bool
    let time: String

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 0) {
                if let image = ProfilePhotos.decode(message.image) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: 240, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .padding(.bottom, message.text.isEmpty ? 0 : 6)
                        .accessibilityLabel("Photo")
                }
                if !message.text.isEmpty {
                    Text(message.text).font(.vt(12.25, mine ? .medium : .regular)).foregroundColor(mine ? .white : .textPrimary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 4) {
                    Text(time).font(.vt(10.5, .regular))
                    if mine && message.pending {
                        Image(systemName: "clock").font(.system(size: 9.5)).accessibilityLabel("Waiting to send")
                    }
                }
                .foregroundColor(mine ? .white.opacity(0.7) : .textSecondary).padding(.top, 5)
            }
            .padding(.horizontal, 14).padding(.vertical, 10.5)
            .background(
                Group {
                    if mine {
                        CornerBubble(tl: 21, tr: 21, bl: 21, br: 6).fill(Gradients.primaryButton)
                    } else {
                        CornerBubble(tl: 21, tr: 21, bl: 6, br: 21).fill(Color.white)
                    }
                }
                .shadow(color: Color(hex: 0xA855F7).opacity(mine ? 0.2 : 0.1), radius: 8, y: 3)
            )
            if !mine { Spacer(minLength: 60) }
        }
    }
}

/// A rounded rectangle with its own radius per corner.
private struct CornerBubble: Shape {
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
