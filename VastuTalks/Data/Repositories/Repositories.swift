import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import FirebaseMessaging
import Foundation

/// Firebase needs VastuTalks/GoogleService-Info.plist (see README.md).
/// Without it the app shows a setup screen instead of crashing.
enum FirebaseSetup {
    private(set) static var isConfigured = false

    static func configure() {
        guard !isConfigured, Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
        isConfigured = true
    }
}

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - Auth

extension FirebaseAuth.User {
    /// Accounts made since phone + email verification was added sign up through
    /// a verified number, so they carry the "phone" provider. Those must also
    /// confirm their email before using the app; older accounts are left as they are.
    var needsEmailVerification: Bool {
        !isEmailVerified && providerData.contains { $0.providerID == "phone" }
    }
}

/// Thin wrapper around FirebaseAuth's email/password and phone APIs.
final class AuthRepository {
    var currentUser: FirebaseAuth.User? { Auth.auth().currentUser }

    func signIn(email: String, password: String) async throws -> FirebaseAuth.User {
        do {
            return try await Auth.auth().signIn(withEmail: email.trimmingCharacters(in: .whitespaces), password: password).user
        } catch {
            throw Self.friendly(error)
        }
    }

    func signUp(email: String, password: String, displayName: String) async throws -> FirebaseAuth.User {
        let user: FirebaseAuth.User
        do {
            user = try await Auth.auth().createUser(withEmail: email.trimmingCharacters(in: .whitespaces), password: password).user
        } catch {
            throw Self.friendly(error)
        }
        // Best-effort — the account exists even if setting the name fails.
        let change = user.createProfileChangeRequest()
        change.displayName = displayName.trimmingCharacters(in: .whitespaces)
        try? await change.commitChanges()
        return user
    }

    /// Texts a 6-digit code to `phoneE164` ("+91…"); returns the verification id.
    func sendPhoneCode(_ phoneE164: String) async throws -> String {
        do {
            return try await PhoneAuthProvider.provider().verifyPhoneNumber(phoneE164, uiDelegate: nil)
        } catch {
            throw Self.friendlyPhone(error)
        }
    }

    /// Signs in with a verified phone code. Sign-up starts here: the number is
    /// checked first, then linkEmail adds the email and password to the same
    /// account. With `requireNew`, a number that already belongs to a full
    /// account (one with an email) is turned away instead of signing into it.
    func signInWithPhone(verificationId: String, code: String, requireNew: Bool) async throws -> FirebaseAuth.User {
        let credential = PhoneAuthProvider.provider().credential(withVerificationID: verificationId, verificationCode: code)
        let user: FirebaseAuth.User
        do {
            user = try await Auth.auth().signIn(with: credential).user
        } catch {
            throw Self.friendlyPhone(error)
        }
        // An email but no profile is a sign-up left half-way (email added, never
        // submitted): let them carry on with it.
        if requireNew, !(user.email ?? "").isEmpty, await hasProfile(user.uid) {
            try? Auth.auth().signOut()
            throw AppError("This mobile number is already registered. Sign in instead.")
        }
        return user
    }

    private func hasProfile(_ uid: String) async -> Bool {
        do { return try await Firestore.firestore().collection("users").document(uid).getDocument().exists } catch { return true }
    }

    /// Sign-up's inline email check, on the phone-verified account that's signed
    /// in: adds `email` + `password` to it and emails a verification link. If an
    /// email was added before, a different one gets a link that switches the
    /// account over to it once opened. True if `email` is already verified.
    func startEmailVerification(email: String, password: String, displayName: String) async throws -> Bool {
        guard let user = Auth.auth().currentUser else { throw AppError("Verify your mobile number first.") }
        let wanted = email.trimmingCharacters(in: .whitespaces)
        do {
            if (user.email ?? "").caseInsensitiveCompare(wanted) == .orderedSame {
                try? await user.reload()
                if Auth.auth().currentUser?.isEmailVerified == true { return true }
                try await user.sendEmailVerification()
            } else if (user.email ?? "").isEmpty {
                let linked = try await linkEmail(email: wanted, password: password, displayName: displayName)
                if linked.isEmailVerified { return true }
            } else {
                try await user.sendEmailVerification(beforeUpdatingEmail: wanted)
            }
            return false
        } catch {
            if (error as NSError).code == AuthErrorCode.tooManyRequests.rawValue {
                throw AppError("Too many emails sent. Wait a few minutes and try again.")
            }
            throw Self.friendly(error)
        }
    }

    /// Re-fetches the account; true once the link for `email` has been opened.
    func isEmailVerified(_ email: String) async -> Bool {
        guard let user = Auth.auth().currentUser else { return false }
        try? await user.reload()
        guard let now = Auth.auth().currentUser else { return false }
        return now.isEmailVerified && (now.email ?? "").caseInsensitiveCompare(email.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    /// Sets the sign-in password and name on the account made during sign-up.
    func finishSignUp(password: String, displayName: String) async throws -> FirebaseAuth.User {
        guard let user = Auth.auth().currentUser else { throw AppError("Verify your mobile number first.") }
        do {
            try await user.updatePassword(to: password)
        } catch {
            throw Self.friendly(error)
        }
        let change = user.createProfileChangeRequest()
        change.displayName = displayName.trimmingCharacters(in: .whitespaces)
        try? await change.commitChanges()
        return user
    }

    /// Adds email + password to the phone-verified account that's signed in, then emails a verification link.
    func linkEmail(email: String, password: String, displayName: String) async throws -> FirebaseAuth.User {
        guard let user = Auth.auth().currentUser else { throw AppError("Verify your mobile number first.") }
        let linked: FirebaseAuth.User
        do {
            let credential = EmailAuthProvider.credential(withEmail: email.trimmingCharacters(in: .whitespaces), password: password)
            linked = try await user.link(with: credential).user
        } catch {
            throw Self.friendly(error)
        }
        let change = linked.createProfileChangeRequest()
        change.displayName = displayName.trimmingCharacters(in: .whitespaces)
        try? await change.commitChanges()
        try? await linked.sendEmailVerification()
        return linked
    }

    func resendEmailVerification() async throws {
        guard let user = Auth.auth().currentUser else { throw AppError("Not signed in") }
        do {
            try await user.sendEmailVerification()
        } catch {
            if (error as NSError).code == AuthErrorCode.tooManyRequests.rawValue {
                throw AppError("Too many emails sent. Wait a few minutes and try again.")
            }
            throw Self.friendly(error)
        }
    }

    /// Re-fetches the account from Firebase; true once the email link has been opened.
    func refreshEmailVerified() async -> Bool {
        guard let user = Auth.auth().currentUser else { return false }
        try? await user.reload()
        return Auth.auth().currentUser?.isEmailVerified == true
    }

    private static func friendlyPhone(_ error: Error) -> Error {
        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain, let code = AuthErrorCode.Code(rawValue: nsError.code) else { return error }
        switch code {
        case .invalidVerificationCode, .sessionExpired, .invalidVerificationID: return AppError("That code is incorrect or has expired.")
        case .tooManyRequests, .quotaExceeded: return AppError("Too many attempts. Please try again later.")
        case .invalidPhoneNumber, .missingPhoneNumber: return AppError("Enter a valid 10-digit mobile number.")
        default: return AppError(nsError.localizedDescription)
        }
    }

    /// Emails a password-reset link to `email`.
    func sendPasswordReset(email: String) async throws {
        do {
            try await Auth.auth().sendPasswordReset(withEmail: email.trimmingCharacters(in: .whitespaces))
        } catch {
            throw Self.friendly(error)
        }
    }

    func signOut() {
        try? Auth.auth().signOut()
    }

    /// Turns Firebase's error codes into short, user-facing messages.
    private static func friendly(_ error: Error) -> Error {
        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain, let code = AuthErrorCode.Code(rawValue: nsError.code) else { return error }
        switch code {
        case .userNotFound: return AppError("No account found with that email.")
        case .wrongPassword, .invalidCredential, .invalidEmail: return AppError("Incorrect email or password.")
        case .emailAlreadyInUse: return AppError("An account with that email already exists.")
        case .weakPassword: return AppError("Password is too weak. Use at least 6 characters.")
        default: return AppError(nsError.localizedDescription)
        }
    }
}

// MARK: - Users & experts

final class UserRepository {
    private var db: Firestore { Firestore.firestore() }

    private func myUid() throws -> String {
        guard let uid = Auth.auth().currentUser?.uid else { throw AppError("No signed-in user") }
        return uid
    }

    /// Called right after account creation. Writes users/{uid} (with role,
    /// phone and photo) and, for experts, an experts/{uid} entry with their
    /// public details so they show up in the live directory.
    func createProfileForNewUser(uid: String, name: String, email: String, role: UserRole,
                                 phone: String, photo: String, expert: ExpertDetails?) async throws {
        let profile: [String: Any] = [
            "uid": uid, "name": name, "email": email, "phone": phone, "photo": photo,
            "role": role.rawValue, "createdAtMillis": millisNow(), "fcmToken": NSNull()
        ]
        try await db.collection("users").document(uid).setData(profile)
        if role == .vastuExpert {
            var entry = ExpertProfile(uid: uid, name: name, email: email, photo: photo, details: expert,
                                      isOnline: false, createdAtMillis: millisNow())
            // Hidden from users until the team approves the application (firestore.rules require it).
            entry.pendingReview = true
            try await db.collection("experts").document(uid).setData(entry.dictionary)
        }
    }

    /// Saves this device's push token so calls can ring it.
    func saveFcmToken(_ token: String) async throws {
        try await db.collection("users").document(try myUid()).updateData(["fcmToken": token])
    }

    /// Unlinks this device from the signed-in account before signing out, so
    /// pushes for that account (calls, chats, likes) stop arriving here.
    func clearFcmToken() async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        try? await db.collection("users").document(uid).updateData(["fcmToken": FieldValue.delete()])
    }

    /// Changes the signed-in user's name and phone — on their account,
    /// users/{uid}, and experts/{uid} for experts (so the directory shows it).
    func updateNameAndPhone(name: String, phone: String) async throws {
        guard let user = Auth.auth().currentUser else { throw AppError("No signed-in user") }
        let change = user.createProfileChangeRequest()
        change.displayName = name
        try await change.commitChanges()
        try await db.collection("users").document(user.uid).updateData(["name": name, "phone": phone])
        let expertDoc = db.collection("experts").document(user.uid)
        if try await expertDoc.getDocument().exists { try await expertDoc.updateData(["name": name]) }
    }

    /// The signed-in user's own profile (name, phone, photo…), live.
    func listenMyProfile(_ onChange: @escaping (UserProfile?) -> Void) -> ListenerRegistration? {
        guard let uid = Auth.auth().currentUser?.uid else {
            onChange(nil)
            return nil
        }
        return db.collection("users").document(uid).addSnapshotListener { snapshot, _ in
            onChange(snapshot?.data().map(UserProfile.init(data:)))
        }
    }

    /// Replaces the signed-in user's photo — on users/{uid}, and on
    /// experts/{uid} too for experts, so the directory shows the new one.
    func updatePhoto(_ photo: String) async throws {
        let uid = try myUid()
        try await db.collection("users").document(uid).updateData(["photo": photo])
        let expertDoc = db.collection("experts").document(uid)
        if try await expertDoc.getDocument().exists {
            try await expertDoc.updateData(["photo": photo])
        }
    }

    /// Expert changes what clients pay per minute, from the Partner app's Services & rates.
    func updateExpertRates(chatRatePerMin: Int, videoRatePerMin: Int) async throws {
        try await db.collection("experts").document(try myUid())
            .updateData(["chatRatePerMin": chatRatePerMin, "videoRatePerMin": videoRatePerMin])
    }

    /// The Expert ID the team gave on approval (experts/{uid}.expertId); blank until then.
    func expertId(_ uid: String) async -> String {
        (try? await db.collection("experts").document(uid).getDocument().data()?["expertId"] as? String) ?? ""
    }

    /// Expert edits their city, experience and About from their Home.
    func updateExpertDetails(city: String, experienceYears: Int, bio: String) async throws {
        try await db.collection("experts").document(try myUid())
            .updateData(["city": city, "experienceYears": experienceYears, "bio": bio])
    }

    /// Expert's online/offline switch. The field is "online", which is how
    /// the Android app's Firestore mapper stores ExpertProfile.isOnline.
    /// Expert's usual working hours ("HH:mm", India time), shown to clients as "back 10 AM" while offline.
    func updateAvailability(from: String, to: String) async throws {
        try await db.collection("experts").document(try myUid()).updateData(["availableFrom": from, "availableTo": to])
    }

    func setOnline(_ online: Bool) async throws {
        try await db.collection("experts").document(try myUid()).updateData(["online": online])
    }

    /// The expert's app checking in (see ExpertProfile.lastSeenMillis);
    /// `present` false clears it, e.g. on sign-out, so they show offline
    /// straight away instead of after the timeout.
    func heartbeat(present: Bool = true) async throws {
        try await db.collection("experts").document(try myUid())
            .updateData(["lastSeenMillis": present ? millisNow() : 0])
    }

    /// Marks the signed-in expert as on a call (or free again), so callers see them as busy.
    func setInCall(_ inCall: Bool) async throws {
        try await db.collection("experts").document(try myUid())
            .updateData(["inCall": inCall, "inCallSinceMillis": millisNow()])
    }

    /// `fromServer`: never an old copy kept on the phone (fails without internet).
    func getExpert(_ uid: String, fromServer: Bool = false) async throws -> ExpertProfile? {
        try await db.collection("experts").document(uid).getDocument(source: fromServer ? .server : .default).data().map(ExpertProfile.init(data:))
    }

    /// Live view of one expert (online, busy, consultations). Gives nil if they have no expert entry.
    func listenExpert(_ uid: String, _ onChange: @escaping (ExpertProfile?) -> Void) -> ListenerRegistration {
        db.collection("experts").document(uid).addSnapshotListener { snapshot, _ in
            onChange(snapshot?.data().map(ExpertProfile.init(data:)))
        }
    }

    /// Called (only from the expert's own device) when a call they were on ends.
    func incrementConsultationCount(expertUid: String) async throws {
        try await db.collection("experts").document(expertUid)
            .updateData(["consultationsCompleted": FieldValue.increment(Int64(1))])
    }

    func currentUserRole() async throws -> UserRole {
        guard let uid = Auth.auth().currentUser?.uid else { throw AppError("No signed-in user") }
        let doc = try await db.collection("users").document(uid).getDocument()
        return (doc.data()?["role"] as? String).flatMap(UserRole.init(rawValue:)) ?? .normalUser
    }

    /// Live list of every signed-up expert — shows regardless of online/offline status.
    func listenExperts(_ onChange: @escaping (Result<[ExpertProfile], Error>) -> Void) -> ListenerRegistration {
        db.collection("experts").addSnapshotListener { snapshot, error in
            if let error = error {
                onChange(.failure(error))
            } else {
                // Experts still waiting for approval, or suspended by the team, aren't shown to users.
                onChange(.success(snapshot?.documents.map { ExpertProfile(data: $0.data()) }.filter { !$0.pendingReview && !$0.suspended } ?? []))
            }
        }
    }
}

// MARK: - Call signaling

final class CallSignalingRepository {
    private var collection: CollectionReference { Firestore.firestore().collection("callRequests") }

    /// Caller creates this. channelName is fixed per expert (not per
    /// call) so one Agora token can be cached and reused for a day of
    /// calls — see TokenRepository.fetchOrCreateExpertToken.
    func createCallRequest(callerUid: String, callerName: String, calleeUid: String,
                           calleeName: String, callType: CallType, sharedReport: String = "") async throws -> CallRequest {
        let request = CallRequest(
            callId: UUID().uuidString.lowercased(),
            channelName: "expert-\(calleeUid)",
            callerUid: callerUid, callerName: callerName,
            calleeUid: calleeUid, calleeName: calleeName,
            callType: callType.rawValue,
            status: CallRequestStatus.ringing.rawValue,
            createdAtMillis: millisNow(),
            sharedReport: String(sharedReport.prefix(4000))
        )
        try await collection.document(request.callId).setData(request.dictionary)
        return request
    }

    func updateStatus(callId: String, status: CallRequestStatus) async throws {
        try await collection.document(callId).updateData(["status": status.rawValue])
    }

    /// Expert side: who placed the call this expert most recently accepted (the one they're on), or nil.
    func latestAcceptedCallerUid(expertUid: String) async -> String? {
        let snapshot = try? await collection
            .whereField("calleeUid", isEqualTo: expertUid)
            .whereField("status", isEqualTo: CallRequestStatus.accepted.rawValue)
            .getDocuments()
        return snapshot?.documents.map { CallRequest(data: $0.data()) }
            .max { $0.createdAtMillis < $1.createdAtMillis }?
            .callerUid
    }

    /// Expert side: the call they most recently accepted, for the caller's shared report.
    func latestAcceptedCall(expertUid: String) async -> CallRequest? {
        let snapshot = try? await collection
            .whereField("calleeUid", isEqualTo: expertUid)
            .whereField("status", isEqualTo: CallRequestStatus.accepted.rawValue)
            .getDocuments()
        return snapshot?.documents.map { CallRequest(data: $0.data()) }.max { $0.createdAtMillis < $1.createdAtMillis }
    }

    /// Expert side: live stream of calls ringing for this uid.
    func listenForIncomingCalls(myUid: String, _ onChange: @escaping (CallRequest?) -> Void) -> ListenerRegistration {
        collection
            .whereField("calleeUid", isEqualTo: myUid)
            .whereField("status", isEqualTo: CallRequestStatus.ringing.rawValue)
            .addSnapshotListener { snapshot, _ in
                onChange(snapshot?.documents.first.map { CallRequest(data: $0.data()) })
            }
    }

    /// Caller side: watch one call request for accept/decline.
    func listenForCallStatus(callId: String, _ onChange: @escaping (CallRequest?) -> Void) -> ListenerRegistration {
        collection.document(callId).addSnapshotListener { snapshot, _ in
            onChange(snapshot?.data().map(CallRequest.init(data:)))
        }
    }
}

// MARK: - Call history

/// Stores call history under users/{uid}/callHistory/{autoId}.
final class CallHistoryRepository {
    private func historyCollection() -> CollectionReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().collection("users").document(uid).collection("callHistory")
    }

    func logCall(_ entry: CallHistoryEntry) async throws {
        guard let collection = historyCollection() else { throw AppError("No signed-in user") }
        _ = try await collection.addDocument(data: entry.dictionary)
    }

    func fetchHistory() async throws -> [CallHistoryEntry] {
        guard let collection = historyCollection() else { throw AppError("No signed-in user") }
        let snapshot = try await collection.order(by: "startTimeMillis", descending: true).getDocuments()
        return snapshot.documents.map { CallHistoryEntry(id: $0.documentID, data: $0.data()) }
    }
}

// MARK: - Agora tokens

/// Calls the "generateAgoraToken" Cloud Function (see /functions) instead
/// of minting tokens on-device — the Agora App Certificate never ships
/// in the app.
final class TokenRepository {
    /// Buffer before the token's real expiry so we never hand out one that's about to die mid-call.
    private let expiryBufferMillis: Int64 = 5 * 60 * 1000

    func fetchToken(channelName: String, uid: Int) async throws -> String {
        do {
            let result = try await Functions.functions().httpsCallable("generateAgoraToken")
                .call(["channelName": channelName, "uid": uid])
            guard let token = (result.data as? [String: Any])?["token"] as? String, !token.isEmpty else {
                throw AppError("Token function returned no token.")
            }
            return token
        } catch let error as NSError where error.domain == FunctionsErrorDomain {
            throw AppError("Token function error (\(error.code)): \(error.localizedDescription)")
        }
    }

    /// Reuses a cached token for this expert's fixed channel if it's
    /// still valid for 5+ minutes; otherwise mints a fresh one (~23h)
    /// and caches it in expertTokens/{expertUid}. Uses uid 0 (Agora's
    /// wildcard), so one token works for both the caller and the callee.
    func fetchOrCreateExpertToken(expertUid: String, channelName: String) async throws -> String {
        if let hardcoded = AgoraConfig.hardcodedExpertTokens[expertUid] { return hardcoded }

        let docRef = Firestore.firestore().collection("expertTokens").document(expertUid)
        do {
            let existing = try await docRef.getDocument().data() ?? [:]
            let cachedToken = existing["token"] as? String
            let cachedChannel = existing["channelName"] as? String
            let expiresAt = (existing["expiresAtMillis"] as? NSNumber)?.int64Value ?? 0
            if let cachedToken = cachedToken, cachedChannel == channelName, expiresAt - millisNow() > expiryBufferMillis {
                return cachedToken
            }

            let fresh: String
            do {
                fresh = try await fetchToken(channelName: channelName, uid: 0)
            } catch {
                throw AppError(
                    "No valid token found for this expert. Add one manually at expertTokens/\(expertUid) " +
                    "in Firebase Console (see README), or deploy the generateAgoraToken Cloud Function."
                )
            }
            // Matches TOKEN_EXPIRATION_SECONDS in functions/index.js (~23h).
            try await docRef.setData([
                "token": fresh, "channelName": channelName,
                "expiresAtMillis": millisNow() + 23 * 60 * 60 * 1000
            ])
            return fresh
        } catch let error as AppError {
            throw error
        } catch {
            // Cache read/write failed — mint a token directly rather than failing the call.
            return try await fetchToken(channelName: channelName, uid: 0)
        }
    }
}

// MARK: - Push token

/// Keeps this phone's push token tied to whoever is signed in now. Another
/// account used here before may still hold the token in its users/{uid}
/// doc (we can't edit someone else's), so its calls and messages would keep
/// arriving here. When the signed-in account isn't the one the token was
/// last given to, the token is replaced: the old one stops working for
/// everyone, and only the new account gets the new one.
enum PushTokens {
    private static let ownerKey = "push_token_owner_uid"
    private static var authHandle: AuthStateDidChangeListenerHandle?
    /// One claim at a time, in order.
    private static var chain: Task<Void, Never>?

    /// Watches sign-ins for the life of the app.
    static func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { _, user in
            guard let uid = user?.uid else { return }
            let previous = chain
            chain = Task {
                await previous?.value
                await claim(for: uid)
            }
        }
    }

    private static func claim(for uid: String) async {
        guard UserDefaults.standard.string(forKey: ownerKey) != uid else { return }
        try? await Messaging.messaging().deleteToken()
        // The APNs token may not be in yet, and right after sign-up the users/{uid}
        // doc may not be written yet: give both a moment.
        for attempt in 0..<6 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            guard Auth.auth().currentUser?.uid == uid else { return } // signed out or switched meanwhile
            do {
                let token = try await Messaging.messaging().token()
                try await UserRepository().saveFcmToken(token)
                UserDefaults.standard.set(uid, forKey: ownerKey)
                return
            } catch {
                continue
            }
        }
        print("PushTokens: couldn't replace the push token")
    }

    /// After signing out: the next account to sign in gets a fresh token.
    static func forget() {
        UserDefaults.standard.removeObject(forKey: ownerKey)
    }
}
