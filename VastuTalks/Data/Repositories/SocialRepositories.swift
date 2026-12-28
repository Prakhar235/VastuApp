import BackgroundTasks
import Combine
import FirebaseAuth
import FirebaseFirestore
import Network
import UIKit
import UserNotifications

// MARK: - Photos

/// Profile photos (and post / chat pictures) are stored as small JPEGs
/// right on the Firestore documents (users/{uid}.photo, experts/{uid}.photo…)
/// instead of in Firebase Storage, which isn't set up for this project —
/// same format as the Android app, so both read each other's pictures.
enum ProfilePhotos {
    private static let size: CGFloat = 384
    private static let postImageSize: CGFloat = 960
    private static let cache = NSCache<NSString, UIImage>()

    /// Cropped square and kept to ~384 px, so each one is roughly 20–40 KB.
    static func encode(_ image: UIImage) -> String {
        let source = image.scaledDown(toMaxSide: 1024) // also bakes in the orientation
        let side = min(source.size.width, source.size.height)
        let target = min(side, size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            let scale = target / side
            let drawSize = CGSize(width: source.size.width * scale, height: source.size.height * scale)
            source.draw(in: CGRect(x: (target - drawSize.width) / 2, y: (target - drawSize.height) / 2,
                                   width: drawSize.width, height: drawSize.height))
        }
        return (square.jpegData(compressionQuality: 0.82) ?? Data()).base64EncodedString()
    }

    /// A post's or chat's picture: kept at its own shape, at most 960 px on the long side, ~60–150 KB.
    static func encodePostImage(_ image: UIImage) -> String {
        (image.scaledDown(toMaxSide: postImageSize).jpegData(compressionQuality: 0.75) ?? Data()).base64EncodedString()
    }

    /// The picture for a stored photo, or nil if there isn't one. Decoded images are cached.
    static func decode(_ photo: String) -> UIImage? {
        guard !photo.isEmpty else { return nil }
        let key = "\(photo.count):\(photo.prefix(64)):\(photo.suffix(64))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let data = Data(base64Encoded: photo, options: .ignoreUnknownCharacters),
              let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

// MARK: - Chats

/// One-to-one chats between users and experts (chats/{id}/messages/{id}).
final class ChatRepository {
    private var chats: CollectionReference { Firestore.firestore().collection("chats") }

    var myUid: String? { Auth.auth().currentUser?.uid }

    /// The one chat between two people: their uids, sorted, joined with "_".
    static func chatId(_ a: String, _ b: String) -> String { [a, b].sorted().joined(separator: "_") }

    /// The chat open on screen right now, so its new messages don't also pop up as notifications.
    static var openChatId: String?

    /// The signed-in user's chats, most recent first, live.
    func listenMyChats(_ onChange: @escaping ([Chat]) -> Void) -> ListenerRegistration? {
        guard let uid = myUid else {
            onChange([])
            return nil
        }
        // Sorted here: array-contains plus orderBy would need a composite index.
        return chats.whereField("participants", arrayContains: uid).addSnapshotListener { snapshot, _ in
            let list = snapshot?.documents.map { Chat(id: $0.documentID, data: $0.data()) } ?? []
            onChange(list.sorted { $0.lastMessageAtMillis > $1.lastMessageAtMillis })
        }
    }

    func listenMessages(chatId: String, limit: Int = 200, _ onChange: @escaping ([ChatMessage]) -> Void) -> ListenerRegistration {
        chats.document(chatId).collection("messages")
            .order(by: "createdAtMillis")
            .limit(toLast: limit)
            // Metadata too, so a waiting message updates once the server has it.
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, _ in
                onChange(snapshot?.documents.map {
                    var message = ChatMessage(data: $0.data())
                    message.pending = $0.metadata.hasPendingWrites
                    return message
                } ?? [])
            }
    }

    /// Sends a message to `otherUid`, creating the chat on the first one.
    /// `me` / `other` are (name, photo) pairs; the other person's photo may
    /// be blank when it isn't known (users' profiles are private).
    ///
    /// Returns the message's id as soon as it's queued on the phone, without
    /// waiting for the server, so it works offline too: Firestore keeps it
    /// (also if the app is closed) and sends it once there's internet.
    /// `onRefused` is called if the server then turns it down.
    func send(otherUid: String, me: (name: String, photo: String), other: (name: String, photo: String),
              text: String, image: UIImage?, onRefused: @escaping (Error) -> Void) async throws -> String {
        guard let uid = myUid else { throw AppError("No signed-in user") }
        let encoded = image.map(ProfilePhotos.encodePostImage) ?? ""
        let chatRef = chats.document(Self.chatId(uid, otherUid))
        let messageRef = chatRef.collection("messages").document()
        let now = millisNow()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var names = [uid: me.name]
        if !other.name.isEmpty { names[otherUid] = other.name }
        var photos = [uid: me.photo]
        if !other.photo.isEmpty { photos[otherUid] = other.photo }

        let batch = Firestore.firestore().batch()
        batch.setData([
            "participants": [uid, otherUid].sorted(),
            "names": names,
            "photos": photos,
            "lastMessage": trimmed.isEmpty ? "📷 Photo" : trimmed,
            "lastSenderUid": uid,
            "lastMessageAtMillis": now
        ], forDocument: chatRef, merge: true)
        batch.setData(ChatMessage(id: messageRef.documentID, senderUid: uid, text: trimmed, image: encoded,
                                  createdAtMillis: now).dictionary, forDocument: messageRef)
        batch.commit { error in if let error = error { onRefused(error) } }
        return messageRef.documentID
    }

    /// Clears the signed-in user's unread count for `chatId` (when they open it).
    func markRead(chatId: String) async {
        guard let uid = myUid else { return }
        try? await chats.document(chatId).updateData(["unread.\(uid)": 0])
    }
}

// MARK: - Working offline

/// Whether the phone has internet, live.
@MainActor
final class Connectivity: ObservableObject {
    static let shared = Connectivity()

    @Published private(set) var online = true
    /// True once the internet has been gone for a moment, so switching from Wi-Fi to mobile data doesn't count.
    @Published private(set) var offline = false
    /// "You're back online" is showing (BackOnlineNotice).
    @Published private(set) var showBackOnline = false

    private let monitor = NWPathMonitor()
    private var settle: Task<Void, Never>?
    private var cameBack = false
    private var started = false

    /// Called once, from AppDelegate.
    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { path in
            let on = path.status == .satisfied
            Task { @MainActor in Connectivity.shared.update(on) }
        }
        monitor.start(queue: DispatchQueue(label: "connectivity"))
        // Came back while the app was in the background: say so when it's next opened.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in Connectivity.shared.announce() }
        }
    }

    private func update(_ on: Bool) {
        guard on != online else { return }
        online = on
        settle?.cancel()
        if on {
            if offline {
                offline = false
                cameBack = true
                announce()
            }
            OfflineOutbox.shared.flush()
        } else {
            showBackOnline = false
            settle = Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if !Task.isCancelled { offline = true; cameBack = false }
            }
        }
    }

    private func announce() {
        guard cameBack, online, UIApplication.shared.applicationState == .active else { return }
        cameBack = false
        showBackOnline = true
        settle = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { showBackOnline = false }
        }
    }
}

/// Chat messages written while offline. Firestore keeps the messages and
/// sends them whenever the app is running with internet; this remembers
/// which ones are waiting, asks iOS for time in the background to send them,
/// and then tells the user they're back online (inside the app,
/// BackOnlineNotice does that). iOS decides when background time is given,
/// and gives none after the app is swiped away; they then go at the next open.
@MainActor
final class OfflineOutbox {
    static let shared = OfflineOutbox()
    /// Also in Info.plist (BGTaskSchedulerPermittedIdentifiers).
    nonisolated static let taskId = "com.vastucompany.vastutalks.offline-messages"

    private struct Item: Codable, Equatable {
        let uid: String, chatId: String, messageId: String, otherUid: String, otherName: String
    }

    private static let key = "offlineOutbox"
    private var flushing: Task<Void, Never>?
    private var graceTask = UIBackgroundTaskIdentifier.invalid

    private var items: [Item] {
        get { UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
    }

    /// Called from AppDelegate; iOS requires the task to be registered before launch finishes.
    func start() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskId, using: .main) { task in
            Task { @MainActor in
                let outbox = OfflineOutbox.shared
                var finished = false
                @MainActor func finish(_ success: Bool) {
                    guard !finished else { return }
                    finished = true
                    if !outbox.items.isEmpty { outbox.schedule() }
                    task.setTaskCompleted(success: success)
                }
                task.expirationHandler = { Task { @MainActor in finish(false) } }
                await outbox.flush()?.value
                finish(outbox.items.isEmpty)
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in OfflineOutbox.shared.enteredBackground() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in OfflineOutbox.shared.flush() }
        }
        flush()
    }

    func add(uid: String, chatId: String, messageId: String, otherUid: String, otherName: String) {
        items.append(Item(uid: uid, chatId: chatId, messageId: messageId, otherUid: otherUid, otherName: otherName))
    }

    /// Waits for the waiting messages to reach the server, then reports on them.
    @discardableResult
    func flush() -> Task<Void, Never>? {
        if let running = flushing { return running }
        // Another account's messages stay in Firestore until it signs in again.
        guard Connectivity.shared.online, let uid = Auth.auth().currentUser?.uid,
              items.contains(where: { $0.uid == uid }) else { return nil }
        let task = Task {
            await deliver(uid: uid)
            flushing = nil
            if items.isEmpty { endGrace() }
        }
        flushing = task
        return task
    }

    private func deliver(uid: String) async {
        let waiting = items.filter { $0.uid == uid }
        let db = Firestore.firestore()
        do {
            try await db.waitForPendingWrites()
            for item in waiting {
                // Finished doesn't mean accepted (they may have blocked the sender), so check it's there.
                let saved = try await db.collection("chats").document(item.chatId)
                    .collection("messages").document(item.messageId).getDocument(source: .server).exists
                items.removeAll { $0 == item }
                if UIApplication.shared.applicationState != .active { notify(item, delivered: saved) }
            }
        } catch {
            print("Offline messages not sent yet: \(error.localizedDescription)")
        }
    }

    private func enteredBackground() {
        guard !items.isEmpty else { return }
        schedule()
        // iOS keeps the app running for a short while (about 30 s): enough if the signal returns quickly.
        endGrace()
        graceTask = UIApplication.shared.beginBackgroundTask(withName: "offline-messages") {
            Task { @MainActor in OfflineOutbox.shared.endGrace() }
        }
        flush()
    }

    private func endGrace() {
        guard graceTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(graceTask)
        graceTask = .invalid
    }

    /// Asks iOS to run the app once there's internet.
    private func schedule() {
        let request = BGProcessingTaskRequest(identifier: Self.taskId)
        request.requiresNetworkConnectivity = true
        do { try BGTaskScheduler.shared.submit(request) } catch { print("Couldn't schedule offline messages: \(error)") }
    }

    private func notify(_ item: Item, delivered: Bool) {
        let name = item.otherName.isEmpty ? "your chat" : item.otherName
        let content = UNMutableNotificationContent()
        content.title = "You're back online"
        content.body = delivered ? "What you wrote to \(name) while offline has been sent."
            : "A message you wrote to \(name) while offline couldn't be delivered."
        content.sound = .default
        // Tapping it opens the chat, like a chat push (AppDelegate).
        content.userInfo = ["type": "chat", "toUid": item.uid, "chatId": item.chatId,
                            "senderUid": item.otherUid, "senderName": item.otherName]
        // One per chat, however many messages were waiting.
        let id = (delivered ? "sent:" : "unsent:") + item.chatId
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

// MARK: - Posts

/// Posts written by Vastu experts (posts/{id}).
final class PostRepository {
    private var db: Firestore { Firestore.firestore() }
    private var posts: CollectionReference { db.collection("posts") }

    /// The newest `limit` posts from all experts, live.
    func listenFeed(limit: Int = 50, _ onChange: @escaping ([Post]) -> Void) -> ListenerRegistration {
        posts.order(by: "createdAtMillis", descending: true).limit(to: limit).addSnapshotListener { snapshot, _ in
            onChange(snapshot?.documents.map { Post(data: $0.data()) } ?? [])
        }
    }

    /// One expert's own posts, newest first. Sorted here rather than with
    /// orderBy, which with the authorUid filter would need a composite index.
    func listenByAuthor(_ uid: String, _ onChange: @escaping ([Post]) -> Void) -> ListenerRegistration {
        posts.whereField("authorUid", isEqualTo: uid).addSnapshotListener { snapshot, _ in
            let list = snapshot?.documents.map { Post(data: $0.data()) } ?? []
            onChange(list.sorted { $0.createdAtMillis > $1.createdAtMillis })
        }
    }

    /// Publishes a post as the signed-in expert (`author` is their directory entry).
    func create(author: ExpertProfile, text: String, image: UIImage?, title: String = "", category: String = "") async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw AppError("No signed-in user") }
        let encoded = image.map(ProfilePhotos.encodePostImage) ?? ""
        let doc = posts.document()
        try await doc.setData([
            "id": doc.documentID,
            "authorUid": uid,
            "authorName": author.name,
            "authorPhoto": author.photo,
            "authorSpecialty": author.displaySpecialty,
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "category": category,
            "text": text.trimmingCharacters(in: .whitespacesAndNewlines),
            "image": encoded,
            "createdAtMillis": millisNow(),
            "likeCount": 0,
            "commentCount": 0,
            "recentComments": [Any]()
        ])
    }

    /// One post, live (its like/comment counts change as people react). Gives nil once it's deleted.
    func listenPost(_ postId: String, _ onChange: @escaping (Post?) -> Void) -> ListenerRegistration {
        posts.document(postId).addSnapshotListener { snapshot, error in
            onChange(error == nil ? snapshot?.data().map(Post.init(data:)) : nil)
        }
    }

    func delete(_ postId: String) async throws {
        try await posts.document(postId).delete()
    }

    // Likes: users/{uid}/likes/{postId}; the post's likeCount is kept by Cloud Functions.

    private func myLikes() -> CollectionReference? {
        Auth.auth().currentUser.map { db.collection("users").document($0.uid).collection("likes") }
    }

    /// Ids of the posts the signed-in user has liked, live.
    func listenMyLikes(_ onChange: @escaping (Set<String>) -> Void) -> ListenerRegistration? {
        guard let likes = myLikes() else {
            onChange([])
            return nil
        }
        return likes.addSnapshotListener { snapshot, _ in
            onChange(Set(snapshot?.documents.map(\.documentID) ?? []))
        }
    }

    func setLiked(_ postId: String, _ liked: Bool) async throws {
        guard let likes = myLikes() else { throw AppError("No signed-in user") }
        let doc = likes.document(postId)
        if liked {
            try await doc.setData(["postId": postId, "createdAtMillis": millisNow()])
        } else {
            try await doc.delete()
        }
    }

    // Comments: posts/{postId}/comments/{id}; commentCount and notifications come from Cloud Functions.

    private func comments(_ postId: String) -> CollectionReference { posts.document(postId).collection("comments") }

    /// A post's comments and replies, oldest first.
    func listenComments(_ postId: String, _ onChange: @escaping ([PostComment]) -> Void) -> ListenerRegistration {
        comments(postId).order(by: "createdAtMillis").addSnapshotListener { snapshot, _ in
            onChange(snapshot?.documents.map { PostComment(data: $0.data()) } ?? [])
        }
    }

    /// Adds a comment as `me`, or a reply when `replyTo` is set.
    func addComment(postId: String, me: UserProfile, text: String, replyTo: PostComment?) async throws {
        let doc = comments(postId).document()
        // Replies stay one level deep: replying to a reply joins its thread.
        let thread = replyTo.map { $0.replyToCommentId.isEmpty ? $0.id : $0.replyToCommentId } ?? ""
        try await doc.setData([
            "id": doc.documentID,
            "postId": postId,
            "authorUid": me.uid,
            "authorName": me.name,
            "authorPhoto": me.photo,
            "authorIsExpert": me.role == UserRole.vastuExpert.rawValue,
            "text": text.trimmingCharacters(in: .whitespacesAndNewlines),
            "replyToCommentId": thread,
            "replyToUid": replyTo?.authorUid ?? "",
            "replyToName": replyTo?.authorName ?? "",
            "createdAtMillis": millisNow()
        ])
    }

    func deleteComment(postId: String, commentId: String) async throws {
        try await comments(postId).document(commentId).delete()
    }
}

// MARK: - Notifications

/// The signed-in user's notifications (users/{uid}/notifications), written by Cloud Functions.
final class NotificationRepository {
    private func collection() -> CollectionReference? {
        Auth.auth().currentUser.map {
            Firestore.firestore().collection("users").document($0.uid).collection("notifications")
        }
    }

    /// Newest first, live.
    func listen(limit: Int = 100, _ onChange: @escaping ([AppNotification]) -> Void) -> ListenerRegistration? {
        guard let notifications = collection() else {
            onChange([])
            return nil
        }
        return notifications.order(by: "createdAtMillis", descending: true).limit(to: limit)
            .addSnapshotListener { snapshot, _ in
                onChange(snapshot?.documents.map { AppNotification(id: $0.documentID, data: $0.data()) } ?? [])
            }
    }

    /// Marks `ids` as read (when the list is opened).
    func markRead(_ ids: [String]) async {
        guard let notifications = collection(), !ids.isEmpty else { return }
        let batch = Firestore.firestore().batch()
        ids.forEach { batch.updateData(["read": true], forDocument: notifications.document($0)) }
        try? await batch.commit()
    }
}

// MARK: - Report and block

/// "Report" and "Block" on posts, comments and chats (App Store guideline 1.2).
/// Reports go to contentReports (the onContentReported function emails the
/// team); blocks are kept at users/{me}/blocked/{uid}. A blocked person's
/// posts, comments and chats are hidden here, and the Firestore rules stop
/// them messaging or calling this user.
final class SafetyStore: ObservableObject {
    static let shared = SafetyStore()

    enum Kind: String { case post, comment, chat, user }

    static let reasons = ["Spam or scam", "Abusive or harassing", "Hate speech", "Sexual or inappropriate",
                          "False or misleading", "Something else"]

    /// Blocked uid -> the name they had when blocked.
    @Published private(set) var blocked: [String: String] = [:]

    private let db = Firestore.firestore()
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var registration: ListenerRegistration?

    func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in self?.listen(user?.uid) }
    }

    private func listen(_ uid: String?) {
        registration?.remove()
        registration = nil
        DispatchQueue.main.async { self.blocked = [:] }
        guard let uid = uid else { return }
        registration = db.collection("users").document(uid).collection("blocked").addSnapshotListener { [weak self] snap, _ in
            let list = Dictionary((snap?.documents ?? []).map { ($0.documentID, $0.data()["name"] as? String ?? "") },
                                  uniquingKeysWith: { a, _ in a })
            DispatchQueue.main.async { self?.blocked = list }
        }
    }

    func isBlocked(_ uid: String) -> Bool { blocked[uid] != nil }

    private func blockedRef(_ other: String) throws -> DocumentReference {
        guard let me = Auth.auth().currentUser?.uid else { throw AppError("Sign in first.") }
        return db.collection("users").document(me).collection("blocked").document(other)
    }

    func block(_ uid: String, name: String) async throws {
        guard !uid.isEmpty, uid != Auth.auth().currentUser?.uid else { return }
        try await blockedRef(uid).setData(["name": name, "createdAtMillis": millisNow()])
    }

    func unblock(_ uid: String) async throws {
        try await blockedRef(uid).delete()
    }

    func report(_ kind: Kind, reason: String, targetUid: String, targetName: String, text: String = "",
                postId: String = "", commentId: String = "", chatId: String = "") async throws {
        guard let me = Auth.auth().currentUser?.uid else { throw AppError("Sign in first.") }
        try await db.collection("contentReports").addDocument(data: [
            "uid": me, "kind": kind.rawValue, "reason": reason, "note": "",
            "targetUid": targetUid, "targetName": targetName, "text": String(text.prefix(5000)),
            "postId": postId, "commentId": commentId, "chatId": chatId,
            "createdAtMillis": millisNow(),
        ])
    }
}
