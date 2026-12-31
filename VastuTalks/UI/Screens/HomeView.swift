import FirebaseAuth
import FirebaseFirestore
import SwiftUI
import UserNotifications

@MainActor
final class HomeViewModel: ObservableObject {
    @Published private(set) var role: UserRole? // nil while loading
    @Published private(set) var experts: [ExpertProfile] = []
    @Published private(set) var expertsError: String?
    @Published private(set) var incomingCall: CallRequest?
    /// Expert accounts: their own directory entry (for the online/offline switch).
    @Published private(set) var myExpertProfile: ExpertProfile?
    /// A photo the expert just picked, shown straight away while it saves.
    @Published private(set) var pendingPhoto: UIImage?
    @Published private(set) var photoError: String?
    /// Normal users: every expert's posts, newest first. Experts: their own posts.
    @Published private(set) var posts: [Post] = []
    /// Ticks every 30 s, so "online" (which depends on how long ago an expert's
    /// app checked in) updates even when nothing in Firestore changes.
    @Published private(set) var nowMillis = millisNow()
    @Published private(set) var likedPostIds: Set<String> = []
    /// Unread notifications, for the badge on the bell.
    @Published private(set) var unreadNotifications: Int64 = 0
    /// Unread chat messages across all chats, for the badge on the messages icon.
    @Published private(set) var unreadMessages: Int64 = 0
    /// Expert accounts: their finished calls, newest first (Partner app's Sessions).
    @Published private(set) var callHistory: [CallHistoryEntry] = []

    private let userRepository = UserRepository()
    private let signaling = CallSignalingRepository()
    private let postRepository = PostRepository()
    private var registrations: [ListenerRegistration] = []
    private var loops: [Task<Void, Never>] = []
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        Task {
            let role = (try? await userRepository.currentUserRole()) ?? .normalUser
            self.role = role
            // Everyone gets notifications: experts for calls, likes and comments;
            // users for chat messages and when an expert replies to their comment.
            // Not awaited, so the screen loads while the permission prompt is up.
            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }

            // Both roles can like posts, chat and get notifications.
            add(postRepository.listenMyLikes { [weak self] ids in Task { @MainActor in self?.likedPostIds = ids } })
            let chats = ChatRepository()
            let me = chats.myUid ?? ""
            add(chats.listenMyChats { [weak self] list in
                Task { @MainActor in self?.unreadMessages = list.reduce(0) { $0 + ($1.unread[me] ?? 0) } }
            })
            add(NotificationRepository().listen { [weak self] list in
                Task { @MainActor in self?.unreadNotifications = Int64(list.filter { !$0.read }.count) }
            })

            if role == .normalUser {
                loops.append(Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 30_000_000_000)
                        self?.nowMillis = millisNow()
                    }
                })
                add(postRepository.listenFeed { [weak self] posts in Task { @MainActor in self?.posts = posts } })
                add(userRepository.listenExperts { [weak self] result in
                    Task { @MainActor in
                        switch result {
                        case .success(let experts):
                            self?.experts = experts
                            self?.expertsError = nil
                        case .failure(let error):
                            self?.expertsError = error.localizedDescription
                        }
                    }
                })
            } else if let myUid = Auth.auth().currentUser?.uid {
                // Check in while the app is running, so users see this expert as online.
                loops.append(Task { [userRepository] in
                    while !Task.isCancelled {
                        try? await userRepository.heartbeat()
                        try? await Task.sleep(nanoseconds: ExpertProfile.heartbeatNanos)
                    }
                })
                add(postRepository.listenByAuthor(myUid) { [weak self] posts in Task { @MainActor in self?.posts = posts } })
                add(userRepository.listenExpert(myUid) { [weak self] me in Task { @MainActor in self?.myExpertProfile = me } })
                add(signaling.listenForIncomingCalls(myUid: myUid) { [weak self] call in
                    Task { @MainActor in self?.incomingCall = call }
                })
            }
        }
    }

    private func add(_ registration: ListenerRegistration?) {
        if let registration = registration { registrations.append(registration) }
    }

    deinit {
        registrations.forEach { $0.remove() }
        loops.forEach { $0.cancel() }
    }

    /// Expert changed their photo on Home: save it to their profile and directory entry.
    func updatePhoto(_ image: UIImage) {
        pendingPhoto = image
        photoError = nil
        Task {
            let encoded = await Task.detached { ProfilePhotos.encode(image) }.value
            do {
                try await userRepository.updatePhoto(encoded)
            } catch {
                photoError = "Couldn't save your photo: \(error.localizedDescription)"
            }
            pendingPhoto = nil
        }
    }

    /// Saves the expert's edited details; gives an error message, or nil on success.
    func updateDetails(city: String, experienceYears: Int, bio: String) async -> String? {
        do {
            try await userRepository.updateExpertDetails(city: city.trimmingCharacters(in: .whitespaces), experienceYears: experienceYears,
                                                         bio: bio.trimmingCharacters(in: .whitespacesAndNewlines))
            return nil
        } catch {
            return "Couldn't save: \(error.localizedDescription)"
        }
    }

    func toggleLike(_ postId: String) {
        let liked = likedPostIds.contains(postId)
        Task { try? await postRepository.setLiked(postId, !liked) }
    }

    func deletePost(_ postId: String) {
        Task { try? await postRepository.delete(postId) }
    }

    func loadCallHistory() {
        Task { if let list = try? await CallHistoryRepository().fetchHistory() { callHistory = list } }
    }

    func setOnline(_ online: Bool) {
        Task { try? await userRepository.setOnline(online) }
    }
}

struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var wallet = Wallet.shared

    private var firstName: String {
        let name = (Auth.auth().currentUser?.displayName ?? "").trimmingCharacters(in: .whitespaces)
        return name.split(separator: " ").first.map(String.init) ?? "there"
    }

    var body: some View {
        if viewModel.role == .vastuExpert, let me = viewModel.myExpertProfile, me.pendingReview {
            // Not approved yet: no Partner app (and hidden from users) until the team reviews them.
            let at = me.createdAtMillis > 0 ? me.createdAtMillis : millisNow()
            ExpertUnderReview(submittedAt: at) { router.signOut() }
                .onAppear { PendingApplication.save(uid: me.uid, atMillis: at, name: me.name) }
        } else if viewModel.role == .vastuExpert {
            // Experts get the Partner app (design: "Expert App").
            ExpertAppView(viewModel: viewModel)
                .ignoresSafeArea(edges: .top)
                .onAppear { viewModel.start() }
                // Approved: this phone no longer has an application waiting.
                .onChange(of: viewModel.myExpertProfile?.uid) { uid in if let uid = uid { PendingApplication.clear(uid: uid) } }
        } else {
            userHome
        }
    }

    private var userHome: some View {
        VStack(spacing: 0) {
            // Top bar: menu (profile), greeting, wallet (or messages for experts) and notifications.
            HStack(spacing: 0) {
                SquareIconButton(icon: "line.3.horizontal", label: "Menu") { router.push(.profile) }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Namaste,").font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
                    Text(firstName).font(.vt(16, .bold)).foregroundColor(.textPrimary).lineLimit(1)
                }
                .padding(.leading, 12)
                Spacer(minLength: 8)
                if viewModel.role == .normalUser {
                    Button { router.push(.profile) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "wallet.pass").font(.system(size: 13))
                            Text(wallet.balanceText).font(.vt(12, .bold))
                        }
                        .foregroundColor(.vastuPrimary)
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(Capsule().fill(Color.white))
                        .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wallet, \(wallet.balanceText)")
                } else {
                    SquareIconButton(icon: "bubble.left.and.bubble.right", label: "Messages") { router.push(.chats) }
                        .overlay(alignment: .topTrailing) {
                            if viewModel.unreadMessages > 0 { CountBadge(count: viewModel.unreadMessages).offset(x: 4, y: -4) }
                        }
                }
                SquareIconButton(icon: "bell", label: "Notifications", badge: viewModel.unreadNotifications > 0) { router.push(.notifications) }
                    .padding(.leading, 8)
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 4)

            switch viewModel.role {
            case .none:
                Spacer()
                ProgressView().tint(.vastuPrimary).scaleEffect(1.3)
                Spacer()
            case .vastuExpert:
                EmptyView()
            case .normalUser:
                NormalUserHome(viewModel: viewModel)
            }
        }
        .background(Color.surfaceLight.ignoresSafeArea())
        .onAppear { viewModel.start() }
    }

    private func badgeButton(_ icon: String, label: String, count: Int64, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(.vastuPrimary)
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if count > 0 { CountBadge(count: count).offset(x: -2, y: 4) }
                }
        }
        .accessibilityLabel(count > 0 ? "\(label), \(count) unread" : label)
    }
}

// MARK: - Expert dashboard

struct EditExpertDetailsSheet: View {
    let me: ExpertProfile
    let onSave: (_ city: String, _ experienceYears: Int, _ bio: String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var city = ""
    @State private var experience = ""
    @State private var bio = ""
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false

    private var canSave: Bool {
        !city.trimmingCharacters(in: .whitespaces).isEmpty && Int(experience) != nil &&
            !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    label("City")
                    VastuTextField(text: $city, placeholder: "e.g. Mumbai", icon: "mappin.circle.fill", contentType: .addressCity)
                    label("Years of Experience", top: 14)
                    VastuTextField(text: $experience, placeholder: "e.g. 10", icon: "rosette", keyboard: .numberPad)
                        .onChange(of: experience) { experience = String($0.filter(\.isNumber).prefix(2)) }
                    label("About You", top: 14)
                    MultilineField(text: $bio, placeholder: "Your experience, approach and what you help clients with", maxLength: 400)
                    if let error = error {
                        Text(error).font(.vt(12, .medium)).foregroundColor(.danger).padding(.top, 10)
                    }
                }
                .padding(20)
            }
            .navigationTitle("Edit your details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        saving = true
                        error = nil
                        Task {
                            let failure = await onSave(city, Int(experience) ?? 0, bio)
                            saving = false
                            if let failure = failure { error = failure } else { dismiss() }
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            city = me.city
            experience = me.experienceYears > 0 ? "\(me.experienceYears)" : ""
            bio = me.bio
        }
    }

    private func label(_ text: String, top: CGFloat = 0) -> some View {
        Text(text).font(.vt(13)).foregroundColor(.vastuCharcoal).padding(.top, top).padding(.bottom, 6)
    }
}

// MARK: - Normal user

private enum HomeTab: Int { case experts, posts, store }

/// The design's category chips, matched against the expert's specialty.
private struct HomeCategory: Equatable {
    let label: String
    let keywords: [String]
    func matches(_ e: ExpertProfile) -> Bool {
        keywords.isEmpty || keywords.contains { e.specialty.lowercased().contains($0) }
    }
}

private let homeCategories = [
    HomeCategory(label: "All", keywords: []),
    HomeCategory(label: "Home", keywords: ["residential", "home", "interior", "feng"]),
    HomeCategory(label: "Office", keywords: ["commercial", "office", "industrial"]),
    HomeCategory(label: "Astrology", keywords: ["astrology", "spiritual"]),
    HomeCategory(label: "Land", keywords: ["plot", "land", "traditional", "temple"])
]

/// Likes shown beside the rating: "0" until calls are rated, "1.6k" from a thousand up.
func likesLabel(_ likes: Int) -> String {
    likes < 1000 ? "\(likes)" : String(format: "%.1fk", Double(likes) / 1000)
}

/// The design's two-state dot: green online, grey offline (busy counts as online).
private func directoryDotColor(_ expert: ExpertProfile, now: Int64) -> Color {
    expert.isPresent(at: now) ? .onlineGreen : .textHint
}

private struct NormalUserHome: View {
    @ObservedObject var viewModel: HomeViewModel
    @ObservedObject private var stats = ExpertStats.shared
    @ObservedObject private var following = Following.shared
    @State private var tabIndex = 0
    @State private var category = homeCategories[0]
    @State private var toast: String?
    @ObservedObject private var safety = SafetyStore.shared
    @State private var safetyRequest: SafetyRequest?
    @State private var preSessionFor: ExpertProfile?
    /// The sheet is for a chat rather than a video call.
    @State private var preSessionChat = false

    var body: some View {
        let now = viewModel.nowMillis
        let experts = viewModel.experts.sortedForDirectory(now: now)
        let shown = experts.filter { category.matches($0) }
        // "Top rated & most loved": the six best by rating, then reviews.
        let topRated = Array(experts.sorted {
            let a = ExpertDisplayExtras.forExpert($0.uid), b = ExpertDisplayExtras.forExpert($1.uid)
            return a.rating != b.rating ? a.rating > b.rating : a.reviewCount > b.reviewCount
        }.prefix(6))
        ZStack(alignment: .top) {
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    AnayraCard().padding(.horizontal, 20).padding(.top, 16)
                    TrustBanner().padding(.horizontal, 20).padding(.top, 12)
                    UnderlineTabs(labels: ["Experts", "Posts", "Vastu Store"], selected: $tabIndex)
                        .padding(.horizontal, 20).padding(.top, 18)
                    switch HomeTab(rawValue: tabIndex) ?? .experts {
                    case .experts:
                        if !topRated.isEmpty {
                            HStack {
                                Text("Top rated & most loved").font(.vt(14, .semibold)).foregroundColor(.textPrimary)
                                Spacer()
                                StatusLegend()
                            }
                            .padding(.horizontal, 20).padding(.top, 20)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 18) {
                                    ForEach(topRated) { expert in
                                        TopRatedItem(expert: expert, now: now) {
                                            AppRouter.shared.push(.expertProfile(uid: expert.uid, name: expert.name))
                                        }
                                    }
                                }
                                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 2)
                            }
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(homeCategories, id: \.label) { c in
                                    Button { category = c } label: {
                                        Text(c.label).font(.vt(12, .semibold))
                                            .foregroundColor(c == category ? .white : .textBody)
                                            .padding(.horizontal, 12).frame(height: 30)
                                            .background(Capsule().fill(c == category ? Color.textPrimary : Color(hex: 0xEEEEF4)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 4)
                        }
                        if let error = viewModel.expertsError {
                            Text("Couldn't load experts: \(error)").font(.vt(12.5, .regular)).foregroundColor(.danger).padding(20)
                        } else if shown.isEmpty {
                            Text(experts.isEmpty ? "No experts have joined yet. Check back soon." : "No experts match your search.")
                                .font(.vt(12.5, .regular)).foregroundColor(.textSecondary).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity).padding(.horizontal, 30).padding(.vertical, 30)
                        } else {
                            ForEach(shown) { expert in
                                ExpertRow(expert: expert, now: now,
                                          onCall: { preSessionChat = false; preSessionFor = expert },
                                          onChat: { preSessionChat = true; preSessionFor = expert },
                                          onToast: { toast = $0 })
                            }
                        }
                    case .posts:
                        // Nothing from people this user blocked.
                        let posts = viewModel.posts.filter { !safety.isBlocked($0.authorUid) }
                        if posts.isEmpty {
                            Text("No posts yet. Tips and updates from Vastu experts will show up here.")
                                .font(.vt(12.5, .regular)).foregroundColor(.textSecondary).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity).padding(30)
                        } else {
                            ForEach(posts) { post in
                                PostCard(post: post, liked: viewModel.likedPostIds.contains(post.id),
                                         onLike: { viewModel.toggleLike(post.id) },
                                         onOpen: { AppRouter.shared.push(.postDetail(postId: post.id)) },
                                         onAuthorTap: { AppRouter.shared.push(.expertProfile(uid: post.authorUid, name: post.authorName)) },
                                         following: following.uids.contains(post.authorUid),
                                         onFollow: { following.toggle(post.authorUid) },
                                         onSafety: { safetyRequest = $0 })
                                    .padding(.horizontal, 20).padding(.top, 14)
                            }
                            .safetyDialogs($safetyRequest) { toast = $0 }
                        }
                    case .store:
                        VastuStore(onToast: { toast = $0 })
                    }
                }
                .padding(.bottom, 24)
            }
            if let message = toast {
                DesignToast(text: message).padding(.top, 14).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toast)
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            toast = nil
        }
        .overlay {
            if let expert = preSessionFor {
                PreSessionSheet(
                    expert: expert, now: viewModel.nowMillis, video: !preSessionChat,
                    onDismiss: { preSessionFor = nil },
                    onStart: { share in
                        preSessionFor = nil
                        if preSessionChat {
                            AppRouter.shared.push(.conversation(otherUid: expert.uid, otherName: expert.name))
                        } else {
                            startExpertCall(share: share) {
                                AppRouter.shared.push(.liveCalling(calleeUid: expert.uid, calleeName: expert.name, callType: .video))
                            }
                        }
                    },
                    onSeeOnline: { tabIndex = HomeTab.experts.rawValue },
                    onToast: { toast = $0 }
                )
            }
        }
    }
}

/// The design's green promise under Anayra's card.
private struct TrustBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield").font(.system(size: 16)).foregroundColor(Color(hex: 0x15803D))
            VStack(alignment: .leading, spacing: 1) {
                Text("Practical remedies, never fear-based predictions.").font(.vt(12.5, .semibold)).foregroundColor(Color(hex: 0x14532D))
                Text("Every expert is verified: ID, certificates and a test consultation.").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x166534))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xECFDF5)))
    }
}

/// Anayra, the AI Vastu guide: scan the home, or ask her in chat.
private struct AnayraCard: View {
    var body: some View {
        DesignCard(radius: 20) {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    AiOrb(size: 48, iconSize: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(AnanyaAgent.name).font(.vt(15, .bold)).foregroundColor(.textPrimary)
                            Text("AI").font(.vt(9.5, .bold)).kerning(0.4).foregroundColor(.vastuPrimary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.vastuPrimarySoft))
                        }
                        (Text("Your Vastu guide · ").foregroundColor(.textSecondary)
                         + Text("always free").foregroundColor(.success).font(.vt(11.5, .semibold)))
                            .font(.vt(11.5, .regular))
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    PrimaryButton(text: "Scan home", icon: "viewfinder", height: 44, radius: 12, fontSize: 12.5) {
                        AppRouter.shared.push(.roomScan)
                    }
                    OutlineButton(text: "Ask \(AnanyaAgent.name)", icon: "bubble.left", height: 44, radius: 12, fontSize: 12.5) {
                        AppRouter.shared.push(.agentChat)
                    }
                }
            }
        }
    }
}

private struct StatusLegend: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach([("Online", Color.onlineGreen), ("Offline", Color.textHint)], id: \.0) { label, color in
                HStack(spacing: 3) {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Text(label).font(.vt(10.5, .regular)).foregroundColor(.textHint)
                }
            }
        }
    }
}

private struct StatusDot: View {
    let color: Color
    var size: CGFloat = 12

    var body: some View {
        Circle().fill(color).padding(2).background(Circle().fill(Color.surfaceLight)).frame(width: size, height: size)
    }
}

/// Round photo with status dot, first name, then ★ rating and ♥ likes.
private struct TopRatedItem: View {
    let expert: ExpertProfile
    let now: Int64
    let onOpen: () -> Void

    var body: some View {
        let extras = ExpertDisplayExtras.forExpert(expert.uid)
        let trimmed = expert.name.hasPrefix("Dr. ") ? String(expert.name.dropFirst(4)) : expert.name
        Button(action: onOpen) {
            VStack(spacing: 0) {
                ProfileAvatar(photo: expert.photo, name: expert.name, size: 60, cornerRadius: 30)
                    .overlay(alignment: .bottomTrailing) { StatusDot(color: directoryDotColor(expert, now: now)).offset(x: -2, y: -2) }
                Text(trimmed.split(separator: " ").first.map(String.init) ?? trimmed)
                    .font(.vt(11.5, .semibold)).foregroundColor(.textPrimary).lineLimit(1).padding(.top, 6)
                HStack(spacing: 2) {
                    Image(systemName: "star.fill").font(.system(size: 8)).foregroundColor(.starGold)
                    Text(extras.ratingLabel).font(.vt(10, .regular)).foregroundColor(.textSecondary)
                    Image(systemName: "heart.fill").font(.system(size: 8)).foregroundColor(Color(hex: 0xF87171)).padding(.leading, 4)
                    Text(likesLabel(extras.likes)).font(.vt(10, .regular)).foregroundColor(.textSecondary)
                }
                .lineLimit(1).fixedSize()
                .padding(.top, 6)
            }
            .frame(width: 64)
        }
        .buttonStyle(.plain)
    }
}

/// One expert in the directory list: photo with status dot, name, specialty,
/// a status pill ("Online" / "Offline · back 10 AM"), ★ rating · rate, then
/// video call and chat — or, while they're offline, "Notify me".
private struct ExpertRow: View {
    let expert: ExpertProfile
    let now: Int64
    let onCall: () -> Void
    let onChat: () -> Void
    let onToast: (String) -> Void
    @ObservedObject private var notify = NotifyWhenOnline.shared
    @ObservedObject private var wallet = Wallet.shared

    var body: some View {
        let router = AppRouter.shared
        let extras = ExpertDisplayExtras.forExpert(expert.uid)
        let online = expert.isPresent(at: now)
        let busy = online && expert.isBusy(at: now)
        let notified = notify.experts.contains(expert.uid)
        let pill: (String, Color, Color) = busy ? ("Busy · back soon", Color(hex: 0xFEF3C7), Color(hex: 0xB45309))
            : online ? ("Online", Color(hex: 0xECFDF5), Color(hex: 0x15803D))
            : ("Offline" + (expert.backLabel(now: now).map { " · \($0)" } ?? ""), Color(hex: 0xF1F1F5), Color(hex: 0x4B5563))
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { router.push(.expertProfile(uid: expert.uid, name: expert.name)) } label: {
                    HStack(spacing: 12) {
                        ProfileAvatar(photo: expert.photo, name: expert.name, size: 52, cornerRadius: 14)
                            .overlay(alignment: .bottomTrailing) { StatusDot(color: directoryDotColor(expert, now: now)).offset(x: 2, y: 2) }
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 4) {
                                Text(expert.name).font(.vt(13.5, .semibold)).foregroundColor(.textPrimary).lineLimit(1)
                                Image(systemName: "checkmark.seal.fill").font(.system(size: 12)).foregroundColor(.vastuPrimary)
                                    .accessibilityLabel("Verified")
                            }
                            Text(expert.displaySpecialty).font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475)).lineLimit(1).padding(.top, 2)
                            HStack(spacing: 4) {
                                Circle().fill(directoryDotColor(expert, now: now)).frame(width: 6, height: 6)
                                Text(pill.0).font(.vt(12, .semibold)).foregroundColor(pill.2).lineLimit(1)
                            }
                            .padding(.horizontal, 7).padding(.vertical, 1)
                            .background(Capsule().fill(pill.1))
                            .padding(.top, 4)
                            HStack(spacing: 0) {
                                Image(systemName: "star.fill").font(.system(size: 10)).foregroundColor(.starGold)
                                Text(" \(extras.ratingLabel)").font(.vt(12, .semibold)).foregroundColor(.textPrimary)
                                Text("  ·  ").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
                                Text("₹\(expert.callRate)/min").font(.vt(12, .semibold)).foregroundColor(.textPrimary)
                            }
                            .padding(.top, 4)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if online {
                    HStack(spacing: 6) {
                        Button(action: onCall) {
                            Image(systemName: "video").font(.system(size: 15)).foregroundColor(busy ? .textHint : Color(hex: 0x4A5568))
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Color.white))
                                .overlay(Circle().stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        .accessibilityLabel("Video call \(expert.name)")
                        Button(action: onChat) {
                            Image(systemName: "bubble.left").font(.system(size: 15)).foregroundColor(.white)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Color.vastuPrimary))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Chat with \(expert.name)")
                    }
                } else {
                    Button {
                        let on = notify.toggle(expert.uid)
                        let parts = expert.name.split(separator: " ").map(String.init)
                        let short = parts.count >= 2 ? parts[parts.count - 2] : (parts.first ?? expert.name)
                        onToast(on ? "We’ll notify you when \(short) is online" : "Notification off")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bell").font(.system(size: 13))
                            Text(notified ? "Notifying" : "Notify me").font(.vt(12, .semibold)).lineLimit(1)
                        }
                        .foregroundColor(.textPrimary)
                        .padding(.horizontal, 12).frame(height: 42)
                        .background(Capsule().fill(notified ? Color(hex: 0xF3F0FF) : .white))
                        .overlay(Capsule().stroke(Color(hex: 0xDCDCE6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 14)
            Rectangle().fill(Color(hex: 0xF0F0F5)).frame(height: 1)
        }
        .padding(.horizontal, 20)
    }
}

private struct StoreProduct {
    let name: String
    let tag: String
    let price: String
    let img: String
}

/// The design's catalogue. Ordering isn't open yet, so prices are shown but nothing can be bought.
private let storeProducts = [
    StoreProduct(name: "Brass Vastu Pyramid", tag: "Energy balance", price: "₹899", img: "pyramid"),
    StoreProduct(name: "Vastu Compass", tag: "Direction finder", price: "₹1,299", img: "compass"),
    StoreProduct(name: "Crystal Tortoise", tag: "Prosperity", price: "₹649", img: "tortoise"),
    StoreProduct(name: "Copper Sun Wall Decor", tag: "East wall", price: "₹1,799", img: "sun decor"),
    StoreProduct(name: "Rock Salt Lamp", tag: "Purifies aura", price: "₹999", img: "salt lamp"),
    StoreProduct(name: "Seven Horses Frame", tag: "Success", price: "₹1,499", img: "frame")
]

/// "Vastu Store" tab on Home: search, then the product grid, with ordering marked "Coming soon".
private struct VastuStore: View {
    let onToast: (String) -> Void
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let shown = storeProducts.filter { q.isEmpty || ($0.name + " " + $0.tag).localizedCaseInsensitiveContains(q) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundColor(Color(hex: 0x64748B))
                ZStack(alignment: .leading) {
                    if query.isEmpty { Text("Search Vastu products").font(.vt(13, .regular)).foregroundColor(Color(hex: 0x64748B)) }
                    TextField("", text: $query).font(.vt(13, .regular)).foregroundColor(.textPrimary).tint(.vastuPrimary)
                        .autocorrectionDisabled().submitLabel(.search)
                }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: 0x64748B))
                    }
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.cardBorder, lineWidth: 1))
            .padding(.horizontal, 20).padding(.top, 14)
            HStack(spacing: 4) {
                Text("Vastu essentials").font(.vt(14, .semibold)).foregroundColor(.textPrimary)
                Spacer()
                Image(systemName: "cart").font(.system(size: 13)).foregroundColor(.vastuPrimary)
                Text("Coming soon").font(.vt(12, .semibold)).foregroundColor(.vastuPrimary)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(shown, id: \.name) { p in
                    ProductCard(product: p) { onToast("Ordering opens soon — \(p.name) will be available then") }
                }
            }
            .padding(.horizontal, 20)
            if shown.isEmpty {
                Text("No products match “\(q)”").font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x5B6475))
                    .frame(maxWidth: .infinity).padding(.top, 24)
            }
        }
    }
}

private struct ProductCard: View {
    let product: StoreProduct
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HatchedPlaceholder(label: product.img).frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name).font(.vt(12, .semibold)).foregroundColor(.textPrimary).lineLimit(1)
                Text(product.tag).font(.vt(12, .regular)).foregroundColor(Color(hex: 0x64748B))
            }
            HStack {
                Text(product.price).font(.vt(13, .bold)).foregroundColor(.textPrimary)
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(width: 30, height: 30).background(Circle().fill(Color(hex: 0x1A202C)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add to cart")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cardBorder, lineWidth: 1))
    }
}

func expertStatusLabel(_ expert: ExpertProfile, now: Int64) -> String {
    if !expert.isPresent(at: now) { return "Offline" }
    if expert.isBusy(at: now) { return "On another call" }
    return "Online now"
}

func expertStatusColor(_ expert: ExpertProfile, now: Int64) -> Color {
    if !expert.isPresent(at: now) { return .textSecondary }
    if expert.isBusy(at: now) { return .walletGold }
    return .onlineGreen
}

/// "Chat" / "Call" button on an expert card; greyed out when they can't be reached that way.
struct CallChip: View {
    let icon: String
    let label: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 13))
                Text(label).font(.vt(13))
            }
            .foregroundColor(enabled ? .white : .textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(enabled ? Color.vastuPrimary : Color.surfaceLight))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct InfoPill: View {
    let icon: String
    let text: String
    var tint: Color = .vastuPrimary

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 10)).foregroundColor(tint)
            Text(text).font(.vt(11)).foregroundColor(.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.surfaceLight))
    }
}

/// A taller text box for longer writing (an expert's About), in the app's field style.
struct MultilineField: View {
    @Binding var text: String
    let placeholder: String
    var maxLength = 400

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder).font(.vt(15, .regular)).foregroundColor(.textHint).padding(.horizontal, 16).padding(.vertical, 14)
            }
            TextField("", text: $text, axis: .vertical)
                .lineLimit(3...)
                .font(.vt(15, .regular)).foregroundColor(.vastuCharcoal)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .onChange(of: text) { if $0.count > maxLength { text = String($0.prefix(maxLength)) } }
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.inputFill))
    }
}

/// Shown to an expert who signed in before their application was approved.
private struct ExpertUnderReview: View {
    let submittedAt: Int64
    let onSignOut: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Application under review").font(.vt(19, .bold)).foregroundColor(.textPrimary)
            Text("Thanks for applying. Our team is reviewing your expert profile and will get back to you within 24 working hours. Clients will see your profile once it's approved.")
                .font(.vt(13, .regular)).foregroundColor(Color(hex: 0x5B6475)).multilineTextAlignment(.center).lineSpacing(5)
                .padding(.top, 10)
            ApplicationUnderReviewCard(submittedAt: submittedAt).padding(.top, 20)
            Button("Sign out", action: onSignOut).font(.vt(13, .semibold)).foregroundColor(.vastuPrimary)
                .padding(.horizontal, 16).padding(.vertical, 10).padding(.top, 12)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.ignoresSafeArea())
    }
}
