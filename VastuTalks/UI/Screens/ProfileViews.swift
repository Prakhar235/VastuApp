import FirebaseAuth
import FirebaseFirestore
import SwiftUI

@MainActor
final class ProfileViewModel: ObservableObject {
    @Published var isLoading = true
    @Published var history: [CallHistoryEntry] = []
    @Published var errorMessage: String?
    /// users/{uid}: phone and photo (name/email come from Firebase Auth).
    @Published private(set) var profile: UserProfile?
    /// A photo just picked, shown while it saves.
    @Published private(set) var pendingPhoto: UIImage?
    /// For the badge on Notifications.
    @Published private(set) var unreadNotifications = 0
    @Published private(set) var savingDetails = false
    /// Chats with experts (newest first), for the History tab.
    @Published private(set) var chats: [Chat] = []

    private var registrations: [ListenerRegistration] = []

    /// The Firebase "credential data" the profile shows — name and email.
    var currentUser: FirebaseAuth.User? { Auth.auth().currentUser }

    func start() {
        loadHistory()
        guard registrations.isEmpty else { return }
        if let r = UserRepository().listenMyProfile({ [weak self] profile in Task { @MainActor in self?.profile = profile } }) {
            registrations.append(r)
        }
        if let r = NotificationRepository().listen({ [weak self] list in
            Task { @MainActor in self?.unreadNotifications = list.filter { !$0.read }.count }
        }) { registrations.append(r) }
        if let r = ChatRepository().listenMyChats({ [weak self] list in Task { @MainActor in self?.chats = list } }) {
            registrations.append(r)
        }
    }

    deinit { registrations.forEach { $0.remove() } }

    /// Saves a new name and phone; returns an error message, or nil when saved.
    func updateDetails(name: String, phone: String) async -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return "Enter your name." }
        savingDetails = true
        defer { savingDetails = false }
        do {
            try await UserRepository().updateNameAndPhone(name: name, phone: phone.trimmingCharacters(in: .whitespaces))
            return nil
        } catch {
            return "Couldn't save: \(error.localizedDescription)"
        }
    }

    func loadHistory() {
        isLoading = true
        errorMessage = nil
        Task {
            do {
                history = try await CallHistoryRepository().fetchHistory()
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    func updatePhoto(_ image: UIImage) {
        pendingPhoto = image
        Task {
            let encoded = await Task.detached { ProfilePhotos.encode(image) }.value
            do {
                try await UserRepository().updatePhoto(encoded)
            } catch {
                errorMessage = "Couldn't save your photo: \(error.localizedDescription)"
            }
            pendingPhoto = nil
        }
    }

    /// Clears the profile photo.
    func removePhoto() {
        Task {
            do { try await UserRepository().updatePhoto("") } catch {
                errorMessage = "Couldn't remove your photo: \(error.localizedDescription)"
            }
        }
    }
}

/// Which bottom sheet is open — the design's profile modals.
private enum ProfileSheet: String, Identifiable {
    case add = "Add Credits", edit = "Edit Profile", settings = "Settings", txn = "Transactions"
    case payment = "Payment Methods", help = "Help & Support", terms = "Terms & Conditions"
    var id: String { rawValue }
}

struct ProfileView: View {
    let onBack: () -> Void
    let onSignOut: () -> Void
    var onOpenNotifications: () -> Void = {}

    @StateObject private var viewModel = ProfileViewModel()
    @ObservedObject private var wallet = Wallet.shared
    @ObservedObject private var billing = AppStoreBilling.shared
    @State private var tab = 0
    @State private var sheet: ProfileSheet?
    @State private var toast: String?
    /// Last thing Anayra said, for the "Anayra AI" history card.
    @State private var agentPreview: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let user = viewModel.currentUser
        let displayName = (viewModel.profile?.name).flatMap { $0.isEmpty ? nil : $0 }
            ?? (user?.displayName).flatMap { $0.isEmpty ? nil : $0 } ?? "Vastu Talks user"
        let email = user?.email ?? "No email on file"

        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundColor(.textPrimary)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Back")
                Text("Profile").font(.vt(16, .bold)).foregroundColor(.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        Button { sheet = .edit } label: {
                            avatar(name: displayName, size: 60)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName).font(.vt(17, .bold)).foregroundColor(.textPrimary).lineLimit(1)
                            Text(email).font(.vt(12, .regular)).foregroundColor(.textSecondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Button { sheet = .edit } label: {
                            Image(systemName: "pencil").font(.system(size: 14)).foregroundColor(.textBody)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Color.white))
                                .overlay(Circle().stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit profile")
                    }

                    // Wallet — the real balance; Add money pays through the App Store.
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Wallet balance").font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
                            Text(wallet.balanceText).font(.vt(24, .bold)).kerning(-0.24).foregroundColor(.textPrimary)
                        }
                        Spacer()
                        Button { sheet = .add } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                                Text("Add money").font(.vt(13, .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 16).frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.vastuPrimary))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.cardBorder, lineWidth: 1))

                    UnderlineTabs(labels: ["Account", "History"], selected: $tab)

                    if tab == 0 { accountTab } else { historyTab }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 28)
            }
        }
        .background(Color.surfaceLight.ignoresSafeArea())
        .onAppear {
            viewModel.start()
            Task {
                agentPreview = await Task.detached {
                    AgentChatStore().load()?.messages.last { $0.sender == .agent && !$0.text.isEmpty }?.text
                }.value
            }
        }
        .overlay { sheetView(name: displayName, email: email) }
        .overlay(alignment: .top) {
            if let toast = toast { DesignToast(text: toast).padding(.top, 14) }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            toast = nil
        }
        .onChange(of: billing.message) { message in
            if let message = message { toast = message; billing.message = nil }
        }
    }

    @ViewBuilder private func avatar(name: String, size: CGFloat) -> some View {
        if let pending = viewModel.pendingPhoto {
            Image(uiImage: pending).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
        } else {
            ProfileAvatar(photo: viewModel.profile?.photo ?? "", name: name, size: size)
        }
    }

    @ViewBuilder private var accountTab: some View {
        MenuSection(title: "Account") {
            MenuRow(icon: "person", label: "Edit Profile") { sheet = .edit }
            MenuRow(icon: "bell", label: "Notifications",
                    badgeCount: viewModel.unreadNotifications > 0 ? viewModel.unreadNotifications : nil, action: onOpenNotifications)
            MenuRow(icon: "gearshape", label: "Settings", last: true) { sheet = .settings }
        }
        MenuSection(title: "Payment & Billing") {
            MenuRow(icon: "creditcard", label: "Payment Methods") { sheet = .payment }
            MenuRow(icon: "clock.arrow.circlepath", label: "Transaction History", last: true) { sheet = .txn }
        }
        MenuSection(title: "Support & Legal") {
            MenuRow(icon: "questionmark.circle", label: "Help & Support") { sheet = .help }
            MenuRow(icon: "shield", label: "Privacy Policy") { openURL(AppLinks.privacyPolicy) }
            MenuRow(icon: "doc.text", label: "Terms & Conditions", last: true) { sheet = .terms }
        }
        Button(action: onSignOut) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 15))
                Text("Log out").font(.vt(13.5, .semibold))
            }
            .foregroundColor(Color(hex: 0xE53E3E))
            .frame(maxWidth: .infinity).frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var historyTab: some View {
        HistoryTitle(icon: "sparkles", title: "\(AnanyaAgent.name) AI")
        if let preview = agentPreview {
            HistoryCard(title: "Chat with \(AnanyaAgent.name)", date: "Saved on this phone", cost: "Free", costColor: .vastuPrimary,
                        preview: preview, footer: "Duration: —") {
                PillAction(label: "Open chat") { AppRouter.shared.push(.agentChat) }
            }
        } else {
            emptyHistory("No chats with \(AnanyaAgent.name) yet.")
        }
        HistoryTitle(icon: "bubble.left", title: "Chat History")
        let me = Auth.auth().currentUser?.uid ?? ""
        if viewModel.chats.isEmpty {
            emptyHistory("No chats yet.")
        } else {
            ForEach(viewModel.chats) { chat in
                let other = chat.otherUid(me: me)
                let name = (chat.names[other] ?? "").isEmpty ? "Chat" : chat.names[other]!
                HistoryCard(title: name, date: relativeTime(chat.lastMessageAtMillis), cost: "Free", costColor: .vastuPrimary,
                            preview: chat.lastMessage, footer: "Last message") {
                    PillAction(label: "Open chat") { AppRouter.shared.push(.conversation(otherUid: other, otherName: name)) }
                }
            }
        }
        let video = viewModel.history.filter { $0.callType == CallType.video.rawValue }
        let audio = viewModel.history.filter { $0.callType != CallType.video.rawValue }
        HistoryTitle(icon: "video", title: "Video Call History")
        if viewModel.isLoading {
            ProgressView().tint(.vastuPrimary).frame(maxWidth: .infinity).padding(.vertical, 24)
        } else if let error = viewModel.errorMessage {
            Text(error).font(.vt(12.5, .regular)).foregroundColor(.danger)
        } else {
            if video.isEmpty { emptyHistory("No video calls yet.") }
            ForEach(video) { CallHistoryCard(entry: $0, color: Color(hex: 0xFF6B6B)) }
            if !audio.isEmpty {
                HistoryTitle(icon: "clock.arrow.circlepath", title: "Audio Call History")
                ForEach(audio) { CallHistoryCard(entry: $0, color: .vastuPrimary) }
            }
        }
    }

    private func emptyHistory(_ text: String) -> some View {
        Text(text).font(.vt(12, .regular)).foregroundColor(.textSecondary).padding(.leading, 2)
    }

    @ViewBuilder private func sheetView(name: String, email: String) -> some View {
        switch sheet {
        case .none: EmptyView()
        case .add: AddMoneySheet(onDismiss: { sheet = nil })
        case .edit:
            EditProfileSheet(name: name, email: email, viewModel: viewModel, onDismiss: { sheet = nil }) { error in
                if error == nil { sheet = nil }
                toast = error ?? "Profile saved"
            }
        case .settings: SettingsSheet(onDismiss: { sheet = nil }, onMessage: { toast = $0 })
        case .txn: TransactionsSheet(onDismiss: { sheet = nil })
        case .some(let open):
            DesignSheet(onDismiss: { sheet = nil }) {
                SheetHeader(title: open.rawValue, gradientTitle: true) { sheet = nil }
                Text(open == .payment ? "Money is added through the App Store. Your Apple ID's payment methods are used."
                     : open == .help ? "Write to us from the Help section of the website, or reply to any receipt email. We usually answer within a day."
                     : "Content for this section will be displayed here.")
                    .font(.vt(14, .regular)).foregroundColor(.textSecondary).padding(.top, 21)
            }
        }
    }
}

func relativeTime(_ millis: Int64) -> String {
    guard millis > 0 else { return "" }
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .full
    return f.localizedString(for: Date(timeIntervalSince1970: TimeInterval(millis) / 1000), relativeTo: Date())
}

private struct MenuSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.vt(11, .semibold)).foregroundColor(.textHint).padding(.leading, 2)
            VStack(spacing: 0, content: content)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cardBorder, lineWidth: 1))
        }
        .padding(.top, 2)
    }
}

private struct MenuRow: View {
    let icon: String
    let label: String
    var badgeCount: Int?
    var last = false
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: icon).font(.system(size: 16)).foregroundColor(.textBody).frame(width: 20)
                    Text(label).font(.vt(13.5, .medium)).foregroundColor(.textPrimary)
                    Spacer()
                    if let badge = badgeCount {
                        Text("\(badge)").font(.vt(10, .bold)).foregroundColor(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Color.vastuPrimary))
                            .padding(.trailing, 6)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: 0xCBD5E0))
                }
                .padding(.horizontal, 16).frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !last { Rectangle().fill(Color(hex: 0xFAF5FF)).frame(height: 1) }
        }
    }
}

private struct HistoryTitle: View {
    let icon: String
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(.vastuPrimary)
            Text(title).font(.vt(13, .semibold)).foregroundColor(.textPrimary)
        }
        .padding(.leading, 2).padding(.top, 2)
    }
}

private struct PillAction: View {
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Text(label).font(.vt(10.5, .bold))
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
            }
            .foregroundColor(.vastuPrimary)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(Capsule().fill(Color(hex: 0xF3F0FF)))
        }
        .buttonStyle(.plain)
    }
}

/// The design's history card: title + date, cost on the right, optional preview, then duration and an action.
private struct HistoryCard<Action: View>: View {
    let title: String
    let date: String
    let cost: String
    let costColor: Color
    var preview: String?
    let footer: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3.5) {
                    Text(title).font(.vt(14, .bold)).foregroundColor(.textPrimary).lineLimit(1)
                    Text(date).font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
                }
                Spacer()
                Text(cost).font(.vt(12.25, .bold)).foregroundColor(costColor)
            }
            if let preview = preview, !preview.isEmpty {
                Text(preview.replacingOccurrences(of: "**", with: "")).font(.vt(11.5, .regular)).foregroundColor(.textBody)
                    .lineLimit(2).lineSpacing(3).padding(.top, 6.5)
            }
            Rectangle().fill(Color(hex: 0xFAF5FF)).frame(height: 1).padding(.top, 10.5)
            HStack {
                Text(footer).font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
                Spacer()
                action()
            }
            .padding(.top, 10.5)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cardBorder, lineWidth: 1))
    }
}

private struct CallHistoryCard: View {
    let entry: CallHistoryEntry
    let color: Color

    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "h:mm a"; return f }()

    var body: some View {
        HistoryCard(title: entry.expertName, date: relativeTime(entry.startTimeMillis),
                    cost: CallPricing.paidCalls ? rupees(entry.cost) : "Free", costColor: color,
                    footer: "Duration: " + (entry.durationSeconds < 60 ? "\(entry.durationSeconds) sec" : "\(entry.durationSeconds / 60) min")) {
            HStack(spacing: 3) {
                Image(systemName: "arrow.down.circle").font(.system(size: 11))
                Text(Self.time.string(from: Date(timeIntervalSince1970: TimeInterval(entry.startTimeMillis) / 1000))).font(.vt(10.5, .semibold))
            }
            .foregroundColor(color)
        }
    }
}

private struct EditProfileSheet: View {
    let name: String
    let email: String
    @ObservedObject var viewModel: ProfileViewModel
    let onDismiss: () -> Void
    let onSaved: (String?) -> Void

    @State private var newName = ""
    @State private var newPhone = ""
    @State private var loaded = false
    @State private var source: MediaSource?
    @State private var error: String?

    var body: some View {
        let canSave = !viewModel.savingDetails && !newName.trimmingCharacters(in: .whitespaces).isEmpty
        let photo = viewModel.profile?.photo ?? ""
        DesignSheet(onDismiss: onDismiss) {
            SheetHeader(title: "Edit profile", onClose: onDismiss).offset(y: -6)
            VStack(spacing: 12) {
                Button { source = .gallery } label: {
                    Group {
                        if let pending = viewModel.pendingPhoto {
                            Image(uiImage: pending).resizable().scaledToFill().frame(width: 92, height: 92).clipShape(Circle())
                        } else {
                            ProfileAvatar(photo: photo, name: name, size: 92)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera").font(.system(size: 11)).foregroundColor(.white)
                            .frame(width: 24, height: 24).background(Circle().fill(Color.vastuPrimary))
                            .padding(3).background(Circle().fill(Color.white)).offset(y: -2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Change photo")
                HStack(spacing: 8) {
                    chip("camera", "Camera") {
                        MediaPermissions.openCamera(.camera, open: { source = $0 }, onError: { error = $0 })
                    }
                    chip("photo", "Gallery") { source = .gallery }
                    if !photo.isEmpty {
                        Button("Remove") { viewModel.removePhoto() }.font(.vt(11.5, .semibold)).foregroundColor(Color(hex: 0xE53E3E))
                            .padding(.horizontal, 12).frame(height: 32)
                    }
                }
                if let error = error { Text(error).font(.vt(11.5, .regular)).foregroundColor(.danger) }
            }
            .frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 20)
            VStack(spacing: 14) {
                field("Full name", $newName, enabled: true, keyboard: .default)
                field("Email", .constant(email), enabled: false, keyboard: .emailAddress)
                field("Phone number", $newPhone, enabled: true, keyboard: .phonePad)
            }
            Button {
                Task { onSaved(await viewModel.updateDetails(name: newName, phone: newPhone)) }
            } label: {
                Text(viewModel.savingDetails ? "Saving…" : "Save changes").font(.vt(14, .semibold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.vastuPrimary.opacity(canSave ? 1 : 0.5)))
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .padding(.top, 20)
        }
        .mediaPicker($source, onPhoto: { viewModel.updatePhoto($0.image) }, onError: { error = $0 })
        .onAppear {
            guard !loaded else { return }
            loaded = true
            newName = name
            newPhone = viewModel.profile?.phone ?? ""
        }
    }

    private func chip(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 12))
                Text(label).font(.vt(11.5, .semibold))
            }
            .foregroundColor(.textPrimary)
            .padding(.horizontal, 12).frame(height: 32)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func field(_ label: String, _ text: Binding<String>, enabled: Bool, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.vt(11.5, .medium)).foregroundColor(.textSecondary).padding(.leading, 2)
            TextField("", text: text)
                .font(.vt(14, .regular)).foregroundColor(enabled ? .textPrimary : .textSecondary).tint(.vastuPrimary)
                .keyboardType(keyboard)
                .disabled(!enabled)
                .padding(.horizontal, 14).frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.inputFill))
        }
    }
}

/// Notification/preference switches (saved on this phone), Anayra's language, and clearing her chat.
private struct SettingsSheet: View {
    let onDismiss: () -> Void
    let onMessage: (String) -> Void

    private static let items = [("push", "Push notifications", "Session reminders and \(AnanyaAgent.name) updates", true),
                                ("email", "Email", "Receipts and weekly Vastu tips", true),
                                ("sms", "SMS alerts", "Important alerts by text", false)]
    @State private var values: [String: Bool] = {
        var v: [String: Bool] = [:]
        for item in items { v[item.0] = UserDefaults.standard.object(forKey: "settings.\(item.0)") as? Bool ?? item.3 }
        v["dark"] = UserDefaults.standard.bool(forKey: "settings.dark")
        return v
    }()
    @State private var confirmClear = false
    @ObservedObject private var safety = SafetyStore.shared
    @Environment(\.openURL) private var openURL

    private func toggle(_ key: String) {
        let v = !(values[key] ?? false)
        values[key] = v
        UserDefaults.standard.set(v, forKey: "settings.\(key)")
    }

    var body: some View {
        DesignSheet(onDismiss: onDismiss) {
            SheetHeader(title: "Settings", onClose: onDismiss).offset(y: -6)
            Text("Notifications").font(.vt(11, .semibold)).foregroundColor(.textHint).padding(.top, 4)
            ForEach(Array(Self.items.enumerated()), id: \.offset) { i, item in
                SettingRow(label: item.1, sub: item.2, topBorder: i > 0) {
                    DesignSwitch(checked: values[item.0] == true, label: item.1) { toggle(item.0) }
                }
            }
            Text("Preferences").font(.vt(11, .semibold)).foregroundColor(.textHint).padding(.top, 16)
            SettingRow(label: "Language", sub: "Used by \(AnanyaAgent.name) and the app", topBorder: false) { DesignLangToggle(height: 26) }
            SettingRow(label: "Dark mode", sub: "Easier on the eyes at night", topBorder: true) {
                DesignSwitch(checked: values["dark"] == true, label: "Dark mode") { toggle("dark") }
            }
            SettingRow(label: "Clear \(AnanyaAgent.name) chat", sub: "Deletes the chat and what she remembers of it", topBorder: true) {
                Button(confirmClear ? "Confirm" : "Clear") {
                    if !confirmClear { confirmClear = true } else {
                        AgentChatStore().clear()
                        confirmClear = false
                        onMessage("Chat cleared")
                    }
                }
                .font(.vt(12, .semibold)).foregroundColor(Color(hex: 0xE53E3E))
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
            privacySection
        }
    }

    /// Blocked people (with Unblock) and Delete account.
    @ViewBuilder private var privacySection: some View {
        Group {
            Text("Privacy & safety").font(.vt(11, .semibold)).foregroundColor(.textHint).padding(.top, 16)
            let blocked = safety.blocked.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }
            if blocked.isEmpty {
                SettingRow(label: "Blocked people", sub: "No one. Block someone from the ••• menu on their post or chat.", topBorder: false) { EmptyView() }
            }
            ForEach(Array(blocked.enumerated()), id: \.element.key) { i, entry in
                SettingRow(label: entry.value.isEmpty ? "VastuTalks user" : entry.value, sub: "Blocked", topBorder: i > 0) {
                    Button("Unblock") {
                        Task { @MainActor in
                            do { try await safety.unblock(entry.key); onMessage("Unblocked") }
                            catch { onMessage("Couldn't unblock: \(error.localizedDescription)") }
                        }
                    }
                    .font(.vt(12, .semibold)).foregroundColor(.vastuPrimary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                }
            }
            SettingRow(label: "Delete account", sub: "Ask us to delete your account and its data", topBorder: true) {
                Button("Delete") { openURL(AppLinks.deleteAccount) }
                    .font(.vt(12, .semibold)).foregroundColor(Color(hex: 0xE53E3E))
                    .padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
    }
}

private struct SettingRow<Trailing: View>: View {
    let label: String
    let sub: String
    let topBorder: Bool
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        VStack(spacing: 0) {
            if topBorder { Rectangle().fill(Color(hex: 0xF1F1F5)).frame(height: 1) }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.vt(13.5, .medium)).foregroundColor(.textPrimary)
                    Text(sub).font(.vt(11.5, .regular)).foregroundColor(.textHint)
                }
                Spacer(minLength: 12)
                trailing()
            }
            .padding(.vertical, 13)
        }
    }
}

/// The wallet history from Firestore, grouped like the design ("This month", then "Earlier").
private struct TransactionsSheet: View {
    let onDismiss: () -> Void
    @ObservedObject private var wallet = Wallet.shared
    @State private var filter = "all"

    private static let dateFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "d MMM, h:mm a"; return f }()

    var body: some View {
        let monthStart = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date()))!
        let monthMillis = Int64(monthStart.timeIntervalSince1970 * 1000)
        let all = wallet.transactions
        let list = all.filter { filter == "all" || (filter == "in") == ($0.amount > 0) }
        let month = all.filter { $0.timeMillis >= monthMillis }
        DesignSheet(onDismiss: onDismiss) {
            SheetHeader(title: "Transactions", onClose: onDismiss).offset(y: -6)
            HStack(spacing: 8) {
                sumTile("Added this month", rupees(month.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount }), .success)
                sumTile("Spent this month", rupees(month.filter { $0.amount < 0 }.reduce(0) { $0 - $1.amount }), .textPrimary)
            }
            .padding(.top, 8).padding(.bottom, 14)
            HStack(spacing: 6) {
                ForEach([("all", "All"), ("in", "Added"), ("out", "Spent")], id: \.0) { key, label in
                    let on = filter == key
                    Button { filter = key } label: {
                        Text(label).font(.vt(11.5, .semibold)).foregroundColor(on ? .white : .textBody)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(Capsule().fill(on ? Color.textPrimary : .white))
                            .overlay(Capsule().stroke(on ? Color.textPrimary : Color.cardBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
            if list.isEmpty {
                Text("No transactions yet.").font(.vt(12.5, .regular)).foregroundColor(.textSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
            }
            ForEach(["This month", "Earlier"], id: \.self) { group in
                let txns = list.filter { ($0.timeMillis >= monthMillis || $0.timeMillis == 0) == (group == "This month") }
                if !txns.isEmpty {
                    Text(group).font(.vt(11, .semibold)).foregroundColor(.textHint).padding(.top, 14).padding(.bottom, 2)
                    ForEach(Array(txns.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Rectangle().fill(Color(hex: 0xF1F1F5)).frame(height: 1) }
                        let added = t.amount > 0
                        HStack(spacing: 12) {
                            Image(systemName: added ? "arrow.down" : "arrow.up").font(.system(size: 14, weight: .semibold))
                                .foregroundColor(added ? .success : .textBody)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(added ? Color(hex: 0xECFDF5) : Color(hex: 0xF4F4F8)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.title).font(.vt(13.5, .medium)).foregroundColor(.textPrimary).lineLimit(1)
                                Text("\(t.timeMillis > 0 ? Self.dateFormat.string(from: Date(timeIntervalSince1970: TimeInterval(t.timeMillis) / 1000)) : "Just now") · \(t.method)")
                                    .font(.vt(11.5, .regular)).foregroundColor(.textHint)
                            }
                            Spacer()
                            Text((added ? "+" : "−") + rupees(abs(t.amount))).font(.vt(13.5, .semibold))
                                .foregroundColor(added ? .success : .textPrimary)
                        }
                        .padding(.vertical, 11)
                    }
                }
            }
        }
    }

    private func sumTile(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.vt(11, .regular)).foregroundColor(.textSecondary)
            Text(value).font(.vt(15, .bold)).foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.surfaceLight))
    }
}

struct RealExpertProfileView: View {
    let expertUid: String
    let expertName: String
    let onBack: () -> Void
    /// Starts a video call.
    let onCall: () -> Void
    let onChat: () -> Void

    // Live, so the buttons and status follow the expert going online/offline or onto a call.
    @State private var expert: ExpertProfile?
    @State private var registration: ListenerRegistration?
    // Re-checked every 30 s: "online" depends on how long ago their app checked in.
    @State private var now = millisNow()
    @State private var showPreSession = false
    /// The sheet is for a chat (Chat Now) rather than a video call.
    @State private var preSessionChat = false
    @State private var toast: String?
    @ObservedObject private var stats = ExpertStats.shared
    @ObservedObject private var wallet = Wallet.shared
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        let extras = ExpertDisplayExtras.forExpert(expertUid)
        // Video Call opens the pre-call sheet (rates, balance, or "offline · notify me"); not while they're on a call.
        let canCall = expert.map { !$0.isBusy(at: now) } ?? false
        let name = expertName.isEmpty ? (expert?.name ?? "") : expertName
        VStack(spacing: 0) {
            Button(action: onBack) {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                    Text("Back").font(.vt(12.5, .medium))
                }
                .foregroundColor(.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Color.white.opacity(0.8))

            ScrollView(showsIndicators: false) {
                VStack(spacing: 17.5) {
                    // Profile card
                    VStack(spacing: 0) {
                        ProfileAvatar(photo: expert?.photo ?? "", name: name, size: 98)
                            .overlay(Circle().stroke(Color.white, lineWidth: 4))
                            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                            .overlay(alignment: .bottomTrailing) {
                                if expert?.isPresent(at: now) == true {
                                    Circle().fill(Color(hex: 0x10B981)).padding(3).background(Circle().fill(Color.white))
                                        .overlay(Circle().stroke(Color(hex: 0x10B981).opacity(0.4), lineWidth: 3))
                                        .frame(width: 24.5, height: 24.5).offset(x: -3.5, y: -3.5)
                                }
                            }
                        Text(name).font(.vt(21, .bold)).foregroundColor(.textPrimary).multilineTextAlignment(.center).padding(.top, 14)
                        Text(expert?.displaySpecialty ?? "").font(.vt(12.25, .medium)).foregroundColor(.vastuPrimary).padding(.top, 3.5)
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill").font(.system(size: 12)).foregroundColor(.vastuSun)
                            Text(extras.ratingLabel).font(.vt(12.25, .bold)).foregroundColor(.textPrimary)
                            Text("• \(extras.reviewCount) reviews").font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(Capsule().fill(Color.vastuSun.opacity(0.12)))
                        .padding(.top, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(21)
                    .modifier(SoftCard(radius: 21))

                    HStack(spacing: 10.5) {
                        StatTile(icon: "rosette", tint: .vastuPrimary, label: "Experience",
                                 value: (expert?.experienceYears ?? 0) > 0 ? "\(expert!.experienceYears) yrs" : "—")
                        StatTile(icon: "mappin.and.ellipse", tint: .vastuCoral, label: "Location",
                                 value: (expert?.city).flatMap { $0.isEmpty ? nil : $0 } ?? "—")
                        StatTile(icon: "sparkles", tint: .vastuSun, label: "Rate", value: expert.map { "₹\($0.callRate)/min" } ?? "—")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles").font(.system(size: 15)).foregroundColor(.vastuSun)
                            Text("About Expert").font(.vt(14, .bold)).foregroundColor(.textPrimary)
                        }
                        Text(expert?.displayBio ?? "").font(.vt(12.25, .regular)).foregroundColor(.textSecondary).lineSpacing(5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(17.5)
                    .modifier(SoftCard(radius: 21))

                    TrustCard(rateLabel: expert?.rateRangeLabel ?? "—")
                }
                .padding(17.5)
            }

            // Chat works while the expert is offline; the call sheet offers "Notify me" then.
            HStack(spacing: 10.5) {
                actionButton(icon: "bubble.left", title: "Chat Now", filled: true, enabled: true) { preSessionChat = true; showPreSession = true }
                actionButton(icon: "video", title: "Video Call", filled: false, enabled: canCall) { preSessionChat = false; showPreSession = true }
            }
            .padding(17.5)
            .background(Color.white.opacity(0.8))
        }
        .background(SoftWashBackground().ignoresSafeArea())
        .overlay(alignment: .top) {
            if let toast = toast { DesignToast(text: toast).padding(.top, 14) }
        }
        .overlay {
            if showPreSession, let ex = expert {
                PreSessionSheet(
                    expert: ex, now: now, video: !preSessionChat,
                    onDismiss: { showPreSession = false },
                    onStart: { share in
                        showPreSession = false
                        if preSessionChat { onChat() } else { startExpertCall(share: share, start: onCall) }
                    },
                    onSeeOnline: onBack,
                    onToast: { toast = $0 }
                )
            }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            toast = nil
        }
        .onReceive(clock) { _ in now = millisNow() }
        .onAppear {
            guard registration == nil else { return }
            registration = UserRepository().listenExpert(expertUid) { expert = $0 }
        }
        .onDisappear {
            registration?.remove()
            registration = nil
        }
    }

    private func actionButton(icon: String, title: String, filled: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        let content: Color = !enabled ? .textSecondary : filled ? .white : .vastuPrimary
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15))
                Text(title).font(.vt(14, .semibold))
            }
            .foregroundColor(content)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                ZStack {
                    if !enabled { RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xE6E4EC)) }
                    else if filled { RoundedRectangle(cornerRadius: 14).fill(Gradients.primaryButton) }
                    else {
                        RoundedRectangle(cornerRadius: 14).fill(Color.white)
                        RoundedRectangle(cornerRadius: 14).stroke(Color.vastuPrimary, lineWidth: 2)
                    }
                }
            )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// White card with the design's soft violet shadow.
private struct SoftCard: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: radius).fill(Color.white)
            .shadow(color: Color(hex: 0xA855F7).opacity(0.16), radius: 12, y: 6))
    }
}

private struct StatTile: View {
    let icon: String
    let tint: Color
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon).font(.system(size: 20)).foregroundColor(tint)
            Text(label).font(.vt(10.5, .regular)).foregroundColor(.textSecondary).lineLimit(1).padding(.top, 7)
            Text(value).font(.vt(12.5, .bold)).foregroundColor(.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .modifier(SoftCard(radius: 14))
    }
}

let refundPromise = "Not satisfied with your first paid session? Tell us within 24 hours for a full refund."
let vastuDisclaimer = "Vastu guidance is traditional and spiritual. It isn’t a substitute for legal, medical, financial or structural advice."

/// The design's card under About: verified badge, rate, refund promise and disclaimer.
private struct TrustCard: View {
    /// "₹30/min", or "₹30–₹40/min" when chat and video are priced differently.
    let rateLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.shield").font(.system(size: 16)).foregroundColor(Color(hex: 0x0F3F82))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Verified by Vastu Talks").font(.vt(13, .semibold))
                    Text("ID and certificates checked, plus a supervised test consultation. Ratings come only from paid sessions.")
                        .font(.vt(12, .regular)).lineSpacing(3)
                }
                .foregroundColor(Color(hex: 0x0F3F82))
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xEAF2FD)))
            HStack {
                Text("Chat or video call").font(.vt(13.5, .regular)).foregroundColor(.textPrimary)
                Spacer()
                Text(rateLabel).font(.vt(13.5, .bold)).foregroundColor(.textPrimary)
            }
            .padding(.horizontal, 2)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 13)).foregroundColor(Color(hex: 0x334155))
                Text(refundPromise).font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x334155)).lineSpacing(3)
            }
            Text(vastuDisclaimer).font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475)).lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF7F7FB)))
        }
        .padding(16)
        .modifier(SoftCard(radius: 21))
    }
}
