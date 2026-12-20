import FirebaseAuth
import FirebaseFirestore
import SwiftUI

/// One expert post: author (tap to open their profile, when onAuthorTap is
/// set), when it was posted, the text and the optional picture, then Like
/// and Comment buttons with their counts. With onDelete (the author's own
/// list), a delete button that asks first. onOpen opens the post with its
/// comments. With showComments, the latest comments are listed under the
/// post (off on the post's own screen, which lists them all).
struct PostCard: View {
    let post: Post
    var liked = false
    var onLike: () -> Void = {}
    var onOpen: (() -> Void)?
    var onAuthorTap: (() -> Void)?
    var onDelete: (() -> Void)?
    var showComments = false
    var following = false
    var onFollow: (() -> Void)?
    /// Report / Block for someone else's post (shown as a "•••" menu).
    var onSafety: ((SafetyRequest) -> Void)?

    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { onAuthorTap?() } label: {
                    HStack(spacing: 10) {
                        ProfileAvatar(photo: post.authorPhoto, name: post.authorName, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(post.authorName).font(.vt(12.5, .semibold)).foregroundColor(.textPrimary).lineLimit(1)
                            Text(timeAgo(post.createdAtMillis)).font(.vt(10.5, .regular)).foregroundColor(.textHint)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(onAuthorTap == nil)
                if onDelete != nil {
                    Button { confirmDelete = true } label: {
                        Image(systemName: "trash").font(.system(size: 15)).foregroundColor(.textSecondary).frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Delete post")
                } else if let onFollow = onFollow {
                    Button(action: onFollow) {
                        Text(following ? "Following" : "Follow").font(.vt(11, .semibold))
                            .foregroundColor(following ? .vastuPrimary : .white)
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(Capsule().fill(following ? Color.white : .vastuPrimary))
                            .overlay(Capsule().stroke(Color.vastuPrimary, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if onDelete == nil, let onSafety = onSafety, post.authorUid != Auth.auth().currentUser?.uid {
                    SafetyMenu(kind: .post, targetUid: post.authorUid, targetName: post.authorName,
                               text: [post.title, post.text].filter { !$0.isEmpty }.joined(separator: "\n\n"),
                               postId: post.id, onRequest: onSafety)
                }
            }

            if !post.title.isEmpty {
                Text(post.title).font(.vt(14, .bold)).foregroundColor(.textPrimary).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { onOpen?() }
            }
            if !post.text.isEmpty {
                Text(post.text).font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x2D3748)).lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { onOpen?() }
            }

            if let image = ProfilePhotos.decode(post.image) {
                Color.clear.frame(height: 150)
                    .overlay(Image(uiImage: image).resizable().scaledToFill())
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .onTapGesture { onOpen?() }
                    .accessibilityLabel("Picture in \(post.authorName)'s post")
            }

            HStack(spacing: 16) {
                action(liked ? "heart.fill" : "heart", "\(post.likeCount)", tint: liked ? Color(hex: 0xE53E3E) : .textSecondary, action: onLike)
                action("bubble.left", "\(post.commentCount)", tint: .textSecondary) { onOpen?() }
                Spacer()
                Image(systemName: "bookmark").font(.system(size: 13)).foregroundColor(.textSecondary).accessibilityLabel("Save")
            }

            if showComments && !post.recentComments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if post.commentCount > post.recentComments.count {
                        Text("View all \(post.commentCount) comments").font(.vt(13)).foregroundColor(.textSecondary)
                    }
                    ForEach(post.recentComments) { comment in
                        commentLine(comment).font(.vt(13, .regular)).lineLimit(3)
                    }
                    Text("Add a comment…").font(.vt(13, .regular)).foregroundColor(.textSecondary).padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { onOpen?() }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.cardBorder, lineWidth: 1))
        .alert("Delete this post?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { onDelete?() }
        } message: {
            Text("It will be removed from every user's feed.")
        }
    }

    private func commentLine(_ comment: CommentPreview) -> Text {
        var line = Text(comment.authorName).bold().foregroundColor(.vastuCharcoal)
        if comment.authorIsExpert {
            line = line + Text(comment.authorName == post.authorName ? " · Author" : " · Expert").font(.vt(11)).foregroundColor(.vastuPrimary)
        }
        line = line + Text("  ")
        if !comment.replyToName.isEmpty { line = line + Text("@\(comment.replyToName) ").foregroundColor(.vastuPrimary) }
        return line + Text(comment.text).foregroundColor(.vastuCharcoal)
    }

    private func action(_ icon: String, _ label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 14))
                Text(label).font(.vt(11.5, .medium))
            }
            .foregroundColor(tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Post detail

/// A post with its comments; anyone can like, comment and reply.
@MainActor
final class PostDetailViewModel: ObservableObject {
    enum State { case loading, gone, loaded(Post) }

    let postId: String
    let myUid = Auth.auth().currentUser?.uid
    @Published private(set) var state = State.loading
    @Published private(set) var comments: [PostComment] = []
    @Published private(set) var liked = false
    @Published var input = ""
    /// The comment being answered, if the user tapped Reply.
    @Published var replyingTo: PostComment?
    @Published private(set) var sending = false
    @Published private(set) var error: String?

    private let posts = PostRepository()
    private var me: UserProfile?
    private var registrations: [ListenerRegistration] = []

    init(postId: String) { self.postId = postId }

    func start() {
        guard registrations.isEmpty else { return }
        registrations.append(posts.listenPost(postId) { [weak self] post in
            Task { @MainActor in self?.state = post.map { .loaded($0) } ?? .gone }
        })
        registrations.append(posts.listenComments(postId) { [weak self] list in
            Task { @MainActor in self?.comments = list }
        })
        if let r = posts.listenMyLikes({ [weak self] ids in
            Task { @MainActor in
                guard let self = self else { return }
                self.liked = ids.contains(self.postId)
            }
        }) { registrations.append(r) }
        if let r = UserRepository().listenMyProfile({ [weak self] profile in
            Task { @MainActor in self?.me = profile }
        }) { registrations.append(r) }
    }

    func stop() {
        registrations.forEach { $0.remove() }
        registrations = []
    }

    /// Top-level comments, each followed by its replies (none from people this user blocked).
    var threads: [PostComment] {
        let safety = SafetyStore.shared
        let comments = comments.filter { !safety.isBlocked($0.authorUid) }
        let replies = Dictionary(grouping: comments.filter { !$0.replyToCommentId.isEmpty }, by: \.replyToCommentId)
        return comments.filter { $0.replyToCommentId.isEmpty }.flatMap { [$0] + (replies[$0.id] ?? []) }
    }

    func toggleLike() {
        let target = !liked
        Task { try? await posts.setLiked(postId, target) }
    }

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        guard let profile = me else {
            error = "Still loading your profile — try again in a moment."
            return
        }
        sending = true
        error = nil
        Task {
            do {
                try await posts.addComment(postId: postId, me: profile, text: text, replyTo: replyingTo)
                input = ""
                replyingTo = nil
            } catch {
                self.error = "Couldn't send: \(error.localizedDescription)"
            }
            sending = false
        }
    }

    func delete(_ comment: PostComment) {
        Task { try? await posts.deleteComment(postId: postId, commentId: comment.id) }
    }
}

struct PostDetailView: View {
    let onBack: () -> Void
    let onAuthorTap: (_ uid: String, _ name: String) -> Void

    @StateObject private var vm: PostDetailViewModel
    @ObservedObject private var safety = SafetyStore.shared
    @FocusState private var inputFocused: Bool
    @State private var safetyRequest: SafetyRequest?
    @State private var toast: String?

    init(postId: String, onBack: @escaping () -> Void, onAuthorTap: @escaping (String, String) -> Void) {
        _vm = StateObject(wrappedValue: PostDetailViewModel(postId: postId))
        self.onBack = onBack
        self.onAuthorTap = onAuthorTap
    }

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(title: "Post", titleSize: 18, onBack: onBack).padding(.horizontal, 8).padding(.vertical, 8)
            switch vm.state {
            case .loading:
                Spacer()
            case .gone:
                Spacer()
                Text("This post has been deleted.").font(.vt(14, .medium)).foregroundColor(.textSecondary)
                Spacer()
            case .loaded(let post) where safety.isBlocked(post.authorUid):
                Spacer()
                Text("You blocked \(post.authorName), so their posts are hidden.").font(.vt(14, .medium))
                    .foregroundColor(.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 32)
                Spacer()
            case .loaded(let post):
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        PostCard(post: post, liked: vm.liked, onLike: { vm.toggleLike() }, onOpen: { inputFocused = true },
                                 onAuthorTap: { onAuthorTap(post.authorUid, post.authorName) }, showComments: false,
                                 onSafety: { safetyRequest = $0 })
                        let threads = vm.threads
                        Text(threads.isEmpty ? "No comments yet — ask \(post.authorName) a question." : "Comments")
                            .font(threads.isEmpty ? .vt(13, .regular) : .vt(15))
                            .foregroundColor(threads.isEmpty ? .textSecondary : .vastuCharcoal)
                            .padding(.top, 16).padding(.bottom, 8).padding(.leading, 4)
                        ForEach(threads) { comment in
                            CommentRow(
                                comment: comment,
                                isPostAuthor: comment.authorUid == post.authorUid,
                                // Your own comments, and anything on your own post, can be deleted.
                                canDelete: comment.authorUid == vm.myUid || post.authorUid == vm.myUid,
                                onReply: {
                                    vm.replyingTo = comment
                                    inputFocused = true
                                },
                                onDelete: { vm.delete(comment) },
                                onSafety: comment.authorUid == vm.myUid ? nil : { safetyRequest = $0 }
                            )
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                commentInput
            }
        }
        .background(Color.surfaceLight.ignoresSafeArea())
        .safetyDialogs($safetyRequest) { toast = $0 }
        .toast($toast)
        .onAppear { vm.start() }
        .onDisappear { vm.stop() }
    }

    private var commentInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reply = vm.replyingTo {
                HStack {
                    Text("Replying to \(reply.authorName)").font(.vt(12, .medium)).foregroundColor(.textSecondary)
                    Spacer()
                    Button { vm.replyingTo = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundColor(.textSecondary)
                    }
                    .accessibilityLabel("Cancel reply")
                }
                .padding(.horizontal, 4)
            }
            if let error = vm.error {
                Text(error).font(.vt(12, .medium)).foregroundColor(.danger).padding(.leading, 4)
            }
            HStack(spacing: 8) {
                TextField(vm.replyingTo != nil ? "Write a reply…" : "Ask a question or comment…", text: $vm.input, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.vt(14, .regular))
                    .focused($inputFocused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 22).fill(Color.inputFill))
                    .onChange(of: vm.input) { if $0.count > 1000 { vm.input = String($0.prefix(1000)) } }
                let canSend = !vm.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !vm.sending
                Button { vm.send() } label: {
                    Circle().fill(canSend ? Color.vastuPrimary : Color.vastuPrimary.opacity(0.35)).frame(width: 44, height: 44)
                        .overlay(Image(systemName: "paperplane.fill").font(.system(size: 16)).foregroundColor(.white))
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.white)
    }
}

private struct CommentRow: View {
    let comment: PostComment
    let isPostAuthor: Bool
    let canDelete: Bool
    let onReply: () -> Void
    let onDelete: () -> Void
    /// Report / Block for someone else's comment.
    var onSafety: ((SafetyRequest) -> Void)?

    var body: some View {
        let isReply = !comment.replyToCommentId.isEmpty
        HStack(alignment: .top, spacing: 10) {
            ProfileAvatar(photo: comment.authorPhoto, name: comment.authorName, size: isReply ? 28 : 34)
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(comment.authorName).font(.vt(13)).foregroundColor(.vastuCharcoal)
                        if comment.authorIsExpert {
                            Text(isPostAuthor ? "Author" : "Expert").font(.vt(10)).foregroundColor(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.vastuPrimary))
                        }
                    }
                    Text((isReply && !comment.replyToName.isEmpty ? "@\(comment.replyToName) " : "") + comment.text)
                        .font(.vt(14, .regular)).foregroundColor(.vastuCharcoal).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                HStack(spacing: 14) {
                    Text(timeAgo(comment.createdAtMillis)).font(.vt(11, .regular)).foregroundColor(.textSecondary)
                    Button("Reply", action: onReply).font(.vt(12)).foregroundColor(.vastuPrimary)
                    if canDelete {
                        Button("Delete", action: onDelete).font(.vt(12)).foregroundColor(.danger)
                    }
                    if let onSafety = onSafety {
                        SafetyMenu(kind: .comment, targetUid: comment.authorUid, targetName: comment.authorName,
                                   text: comment.text, postId: comment.postId, commentId: comment.id, size: 24, onRequest: onSafety)
                    }
                }
                .padding(.leading, 12)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, isReply ? 44 : 0)
        .padding(.bottom, 12)
    }
}

// MARK: - New post

/// The design's article categories.
let articleCategories = ["Home", "Office", "Kitchen", "Bedroom", "Remedies", "Plot & Land"]

/// One unfinished article, kept on this device (the cover photo isn't kept).
enum ArticleDraft {
    private static let defaults = UserDefaults.standard
    static func load() -> (title: String, body: String, category: String) {
        (defaults.string(forKey: "article_draft.title") ?? "", defaults.string(forKey: "article_draft.body") ?? "",
         defaults.string(forKey: "article_draft.cat") ?? articleCategories[0])
    }
    static func save(title: String, body: String, category: String) {
        defaults.set(title, forKey: "article_draft.title")
        defaults.set(body, forKey: "article_draft.body")
        defaults.set(category, forKey: "article_draft.cat")
    }
    static func clear() {
        ["title", "body", "cat"].forEach { defaults.removeObject(forKey: "article_draft.\($0)") }
    }
    static var exists: Bool { let d = load(); return !d.title.isEmpty || !d.body.isEmpty }
}

/// The design's "New article" screen, where a Vastu expert writes for the
/// Explore feed: cover photo, title, category and text. Closing with
/// anything written keeps it as a draft on this device.
struct CreatePostView: View {
    let onDone: () -> Void

    private static let minTitle = 8
    private static let minWords = 30
    private static let maxBody = 4000
    private static let slate = Color(hex: 0x64748B)
    private static let ink = Color(hex: 0x1A1440)

    private let editingDraft = ArticleDraft.exists
    @State private var title = ArticleDraft.load().title
    @State private var bodyText = ArticleDraft.load().body
    @State private var category = articleCategories.contains(ArticleDraft.load().category) ? ArticleDraft.load().category : articleCategories[0]
    @State private var cover: UIImage?
    @State private var posting = false
    @State private var error: String?
    @State private var source: MediaSource?
    @State private var toast: String?

    private var words: Int { bodyText.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count }
    private var titleOk: Bool { title.trimmingCharacters(in: .whitespaces).count >= Self.minTitle }
    private var ready: Bool { titleOk && words >= Self.minWords }
    private var hasText: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty || !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundColor(Color(hex: 0x334155))
                        .frame(width: 36, height: 36).background(Circle().fill(Color(hex: 0xF1F1F6)))
                }
                .accessibilityLabel("Close")
                Spacer()
                Text(editingDraft ? "Edit draft" : "New article").font(.vt(15, .bold)).foregroundColor(.textPrimary)
                Spacer()
                Color.clear.frame(width: 36, height: 36)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
            Rectangle().fill(Color(hex: 0xF1F0F6)).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    coverPicker
                    VStack(spacing: 0) {
                        ZStack(alignment: .topLeading) {
                            if title.isEmpty { Text("Article title").font(.vt(19, .bold)).foregroundColor(Color(hex: 0xA0AEC0)) }
                            TextField("", text: Binding(get: { title }, set: { title = String($0.replacingOccurrences(of: "\n", with: "").prefix(90)) }))
                                .font(.vt(19, .bold)).foregroundColor(.textPrimary).tint(.vastuPrimary)
                        }
                        .padding(.top, 4).padding(.bottom, 10)
                        Rectangle().fill(Color(hex: 0xECEBF3)).frame(height: 1)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Category").font(.vt(12, .semibold)).foregroundColor(Color(hex: 0x334155))
                        FlowLayout(spacing: 6) {
                            ForEach(articleCategories, id: \.self) { c in
                                let on = c == category
                                Button { category = c } label: {
                                    Text(c).font(.vt(11.5, .semibold)).foregroundColor(on ? .white : Color(hex: 0x334155))
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Capsule().fill(on ? Self.ink : .white))
                                        .overlay(Capsule().stroke(on ? Self.ink : Color(hex: 0xE4E2EE), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    VStack(spacing: 8) {
                        ZStack(alignment: .topLeading) {
                            if bodyText.isEmpty {
                                Text("Share your Vastu insight… Start with the problem, then give 2–3 simple remedies readers can try at home.")
                                    .font(.vt(13.5, .regular)).foregroundColor(Color(hex: 0xA0AEC0)).lineSpacing(5)
                            }
                            TextField("", text: Binding(get: { bodyText }, set: { bodyText = String($0.prefix(Self.maxBody)) }), axis: .vertical)
                                .lineLimit(8...)
                                .font(.vt(13.5, .regular)).foregroundColor(.textPrimary).tint(.vastuPrimary).lineSpacing(5)
                        }
                        .frame(maxWidth: .infinity, minHeight: 162, alignment: .topLeading)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0xF6F6F9)))
                        HStack {
                            Text("\(words) words · \(max(1, Int((Double(words) / 200).rounded()))) min read")
                            Spacer()
                            Text(ready ? "Ready to publish" : !titleOk ? "Add a title" : "Write at least \(Self.minWords) words")
                        }
                        .font(.vt(11, .regular)).foregroundColor(Self.slate)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.shield").font(.system(size: 14)).foregroundColor(Color(hex: 0x16A34A))
                        Text("Your article goes live in the Explore feed as soon as you publish. Please avoid phone numbers and promotional links.")
                            .font(.vt(11.5, .regular)).foregroundColor(Color(hex: 0x14532D)).lineSpacing(3)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF0FDF4)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xDCFCE7), lineWidth: 1))
                    if let error = error { Text(error).font(.vt(12.5, .regular)).foregroundColor(.danger) }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)

            Rectangle().fill(Color(hex: 0xF1F0F6)).frame(height: 1)
            HStack(spacing: 10) {
                Button {
                    if !hasText { toast = "Nothing to save yet" } else {
                        ArticleDraft.save(title: title, body: bodyText, category: category)
                        onDone()
                    }
                } label: {
                    Text("Save draft").font(.vt(13.5, .semibold)).foregroundColor(.textPrimary)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xE4E2EE), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(posting)
                Button(action: publish) {
                    ZStack {
                        if posting { ProgressView().tint(.white) } else {
                            Text("Publish article").font(.vt(13.5, .semibold)).foregroundColor(.white)
                        }
                    }
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.vastuPrimary))
                    .opacity(ready ? 1 : 0.45)
                }
                .buttonStyle(.plain)
                .disabled(posting)
                .layoutPriority(1.5)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Color.white.ignoresSafeArea())
        .toast($toast)
        .mediaPicker($source, onPhoto: { cover = $0.image }, onError: { toast = $0 })
    }

    /// The dashed "Add cover photo" box, or the picked photo with "Change cover".
    private var coverPicker: some View {
        Button { source = .gallery } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0xFAF9FE))
                if let cover = cover {
                    Color.clear.overlay(Image(uiImage: cover).resizable().scaledToFill()).clipShape(RoundedRectangle(cornerRadius: 18))
                    Text("Change cover").font(.vt(11, .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(Color(hex: 0x0F0B2E).opacity(0.75)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(10)
                } else {
                    RoundedRectangle(cornerRadius: 18).strokeBorder(Color(hex: 0xC9C1F2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus").font(.system(size: 22)).foregroundColor(Color(hex: 0x5B4BD6))
                        Text("Add cover photo").font(.vt(13, .semibold)).foregroundColor(Color(hex: 0x5B4BD6))
                        Text("Optional · a wide photo works best").font(.vt(11, .regular)).foregroundColor(Self.slate)
                    }
                }
            }
            .frame(height: 150)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cover == nil ? "Add cover photo" : "Change cover")
    }

    private func close() {
        guard !posting else { return }
        if hasText { ArticleDraft.save(title: title, body: bodyText, category: category) } else { ArticleDraft.clear() }
        onDone()
    }

    private func publish() {
        guard ready else {
            toast = !titleOk ? "Add a title (\(Self.minTitle)+ characters)" : "Write at least \(Self.minWords) words"
            return
        }
        guard let uid = Auth.auth().currentUser?.uid else { return }
        hideKeyboard()
        posting = true
        error = nil
        Task {
            do {
                guard let author = try await UserRepository().getExpert(uid) else { throw AppError("Only Vastu experts can publish articles.") }
                try await PostRepository().create(author: author, text: bodyText, image: cover,
                                                  title: title.trimmingCharacters(in: .whitespaces), category: category)
                ArticleDraft.clear()
                posting = false
                onDone()
            } catch {
                posting = false
                self.error = "Couldn't publish: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Notifications

/// Likes and comments on your posts, and experts' replies to your
/// comments, newest first. Opening the list marks them read; tapping one
/// opens the post.
struct NotificationsView: View {
    let onBack: () -> Void
    let onOpenPost: (String) -> Void
    var onOpenExpert: (String, String) -> Void = { _, _ in }

    @State private var notifications: [AppNotification]?
    /// What was new when the list opened stays highlighted for this visit.
    @State private var newThisVisit: Set<String> = []
    @State private var registration: ListenerRegistration?
    private let repository = NotificationRepository()

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(title: "Notifications", titleSize: 18, onBack: onBack).padding(.horizontal, 8).padding(.vertical, 8)
            if let list = notifications {
                if list.isEmpty {
                    Spacer()
                    Text("Nothing yet. Replies, likes, comments and experts you asked to hear about show up here.")
                        .font(.vt(14, .medium)).foregroundColor(.textSecondary).multilineTextAlignment(.center).padding(32)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(list) { item in
                                Button {
                                    if !item.postId.isEmpty { onOpenPost(item.postId) }
                                    else if !item.expertUid.isEmpty { onOpenExpert(item.expertUid, item.actorName) }
                                } label: { row(item, isNew: newThisVisit.contains(item.id)) }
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
            registration = repository.listen { list in
                notifications = list
                // Everything shown is marked read (which clears the bell's badge).
                let unread = list.filter { !$0.read }.map(\.id)
                newThisVisit.formUnion(unread)
                Task { await repository.markRead(unread) }
            }
        }
        .onDisappear {
            registration?.remove()
            registration = nil
        }
    }

    private func row(_ item: AppNotification, isNew: Bool) -> some View {
        let (icon, tint): (String, Color) = item.type == "like" ? ("heart.fill", .danger)
            : item.type == "expert_online" ? ("video.fill", .onlineGreen)
            : item.type == "reply" ? ("arrowshape.turn.up.left.fill", .vastuPrimary) : ("bubble.left.fill", .vastuPrimary)
        return HStack(spacing: 14) {
            ProfileAvatar(photo: item.actorPhoto, name: item.actorName, size: 44)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(Color.white).frame(width: 20, height: 20)
                        .overlay(Image(systemName: icon).font(.system(size: 10)).foregroundColor(tint))
                        .offset(x: 4, y: 4)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.vt(14)).foregroundColor(.vastuCharcoal)
                if !item.body.isEmpty {
                    Text("“\(item.body)”").font(.vt(13, .regular)).foregroundColor(.textSecondary).lineLimit(2)
                }
                Text(timeAgo(item.createdAtMillis)).font(.vt(11, .regular)).foregroundColor(.textSecondary)
            }
            Spacer(minLength: 0)
            if isNew { Circle().fill(Color.vastuPrimary).frame(width: 9, height: 9) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(isNew ? Color.vastuPrimary.opacity(0.07) : .white))
        .contentShape(Rectangle())
    }
}
