import Foundation

// Firestore documents are read/written as plain dictionaries with the
// same field names the Android app uses, so both apps share one backend.

enum UserRole: String {
    case normalUser = "NORMAL_USER"
    case vastuExpert = "VASTU_EXPERT"
}

enum CallType: String, Hashable {
    case video = "VIDEO"
    case audio = "AUDIO"
}

enum CallRequestStatus: String {
    case ringing = "RINGING"
    case accepted = "ACCEPTED"
    case declined = "DECLINED"
    case ended = "ENDED"
    case cancelled = "CANCELLED"
}

func millisNow() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

func int64(_ value: Any?) -> Int64 { (value as? NSNumber)?.int64Value ?? 0 }

/// Stored at callRequests/{callId} — this is the whole real-time
/// signaling mechanism. The caller writes one of these; the callee's
/// app has a live Firestore listener watching for new ones addressed
/// to their uid.
struct CallRequest: Equatable {
    var callId = ""
    var channelName = ""
    var callerUid = ""
    var callerName = ""
    var calleeUid = ""
    var calleeName = ""
    var callType = ""
    var status = CallRequestStatus.ringing.rawValue
    var createdAtMillis: Int64 = 0
    /// The caller's Anayra report / home scan, when they chose to share it before the call.
    var sharedReport = ""

    init(callId: String, channelName: String, callerUid: String, callerName: String, calleeUid: String,
         calleeName: String, callType: String, status: String, createdAtMillis: Int64, sharedReport: String = "") {
        self.callId = callId
        self.channelName = channelName
        self.callerUid = callerUid
        self.callerName = callerName
        self.calleeUid = calleeUid
        self.calleeName = calleeName
        self.callType = callType
        self.status = status
        self.createdAtMillis = createdAtMillis
        self.sharedReport = sharedReport
    }

    init(data: [String: Any]) {
        callId = data["callId"] as? String ?? ""
        channelName = data["channelName"] as? String ?? ""
        callerUid = data["callerUid"] as? String ?? ""
        callerName = data["callerName"] as? String ?? ""
        calleeUid = data["calleeUid"] as? String ?? ""
        calleeName = data["calleeName"] as? String ?? ""
        callType = data["callType"] as? String ?? ""
        status = data["status"] as? String ?? CallRequestStatus.ringing.rawValue
        createdAtMillis = int64(data["createdAtMillis"])
        sharedReport = data["sharedReport"] as? String ?? ""
    }

    var dictionary: [String: Any] {
        [
            "callId": callId, "sharedReport": sharedReport, "channelName": channelName,
            "callerUid": callerUid, "callerName": callerName,
            "calleeUid": calleeUid, "calleeName": calleeName,
            "callType": callType, "status": status, "createdAtMillis": createdAtMillis
        ]
    }

    var type: CallType { CallType(rawValue: callType) ?? .audio }
}

/// What the caller ticked "Share my Anayra report" for, picked up when the call request is made.
enum PendingShare {
    static var report = ""
}

/// Expert side: the call they accepted, for the client's shared report and the summary afterwards.
enum ExpertActiveCall {
    static var call: CallRequest?
}

/// The caller's current call request id, so the rating sheet can show the expert's remedies.
enum ActiveCall {
    static var callId = ""
}

/// Stored at users/{uid}.
struct UserProfile: Equatable {
    var uid = ""
    var name = ""
    var email = ""
    var phone = ""
    /// Profile photo as a small base64 JPEG (see ProfilePhotos); blank if none.
    var photo = ""
    var role = UserRole.normalUser.rawValue

    init(data: [String: Any]) {
        uid = data["uid"] as? String ?? ""
        name = data["name"] as? String ?? ""
        email = data["email"] as? String ?? ""
        phone = data["phone"] as? String ?? ""
        photo = data["photo"] as? String ?? ""
        role = data["role"] as? String ?? UserRole.normalUser.rawValue
    }
}

/// What an expert fills in at sign-up, on top of what every user gives.
struct ExpertDetails {
    let specialty: String
    let experienceYears: Int
    let city: String
    let bio: String
    /// Rupees per minute clients pay for a chat / a video call.
    var chatRatePerMin = 0
    var videoRatePerMin = 0
}

/// Stored at experts/{uid} — created only for accounts that signed up
/// as a Vastu Expert. Powers the live expert directory, so it's readable
/// by every signed-in user (the phone number stays private in users/{uid}).
///
/// Accounts made before sign-up asked for specialty, experience, city,
/// bio and photo have those blank; the UI shows neutral placeholders.
struct ExpertProfile: Identifiable, Equatable {
    var uid = ""
    var name = ""
    var email = ""
    /// Profile photo as a small base64 JPEG (see ProfilePhotos); blank if none.
    var photo = ""
    var specialty = ""
    var experienceYears = 0
    var city = ""
    var bio = ""
    /// The expert's online/offline switch — whether they *want* calls. Being
    /// reachable also needs their app to be running: see isPresent(at:).
    var isOnline = true
    /// Last check-in from the expert's app (every minute while it runs).
    /// Accounts that never checked in have 0, so they show as offline.
    var lastSeenMillis: Int64 = 0
    var createdAtMillis: Int64 = 0
    /// Total calls this expert has completed — bumped when a call they were on ends.
    var consultationsCompleted: Int64 = 0
    /// True while the expert is on a call (set from their device), so others see "busy".
    var inCall = false
    /// When inCall was last set, so a flag left by a crashed app doesn't keep them busy forever.
    var inCallSinceMillis: Int64 = 0
    /// Daily hours they usually take sessions, "HH:mm" (India time), set in the Partner app; blank if not set.
    var availableFrom = ""
    var availableTo = ""
    /// What clients pay this expert per minute, in rupees, set at sign-up and in
    /// the Partner app (0 = not set: the default rate from config/billing). The
    /// server bills calls at videoRatePerMin and chats at chatRatePerMin (billingTick).
    var chatRatePerMin = 0
    var videoRatePerMin = 0
    /// True from sign-up until the team approves the expert in the admin console.
    /// While true they're hidden from users and the Partner app shows "under review".
    /// Experts from before this field have it missing, which reads as approved.
    var pendingReview = false
    /// Set by the team in the admin console: hidden from users while true. Only admins can change it.
    var suspended = false

    var id: String { uid }

    /// The prices an expert can set, rupees per minute (same bounds as functions/billing.js).
    static let minRate = 1
    /// The design: "Set any amount; there is no minimum or maximum." Only a sanity bound (5-digit field).
    static let maxRate = 99_999
    /// How several specialties are stored in the single `specialty` field.
    static func joinSpecialties(_ list: [String]) -> String { list.joined(separator: ", ") }
    /// An expert's own price if set, else the default rate.
    static func effectiveRate(_ own: Int) -> Int {
        own > 0 ? min(max(own, minRate), maxRate) : Wallet.shared.expertRatePerMin
    }
    /// Rupees per minute for a video call with this expert.
    var callRate: Int { Self.effectiveRate(videoRatePerMin) }
    /// Rupees per minute for a chat with this expert.
    var chatRate: Int { Self.effectiveRate(chatRatePerMin) }
    /// "₹30/min", or "₹30–₹40/min" when chat and video are priced differently.
    var rateRangeLabel: String {
        let lo = min(chatRate, callRate), hi = max(chatRate, callRate)
        return lo == hi ? "₹\(lo)/min" : "₹\(lo)–₹\(hi)/min"
    }
    /// Every specialty the expert picked (stored comma-joined in `specialty`).
    var specialties: [String] {
        specialty.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static let maxCallMillis: Int64 = 2 * 60 * 60 * 1000
    /// How often an expert's app checks in.
    static let heartbeatNanos: UInt64 = 60 * 1_000_000_000
    /// Missed about three check-ins → shown as offline.
    static let presenceTimeoutMillis: Int64 = 3 * 60 * 1000

    init(uid: String, name: String, email: String, photo: String = "", details: ExpertDetails? = nil,
         isOnline: Bool = true, createdAtMillis: Int64) {
        self.uid = uid
        self.name = name
        self.email = email
        self.photo = photo
        specialty = details?.specialty ?? ""
        experienceYears = details?.experienceYears ?? 0
        city = details?.city ?? ""
        bio = details?.bio ?? ""
        chatRatePerMin = details?.chatRatePerMin ?? 0
        videoRatePerMin = details?.videoRatePerMin ?? 0
        self.isOnline = isOnline
        self.createdAtMillis = createdAtMillis
    }

    init(data: [String: Any]) {
        uid = data["uid"] as? String ?? ""
        name = data["name"] as? String ?? ""
        email = data["email"] as? String ?? ""
        photo = data["photo"] as? String ?? ""
        specialty = data["specialty"] as? String ?? ""
        experienceYears = Int(int64(data["experienceYears"]))
        city = data["city"] as? String ?? ""
        bio = data["bio"] as? String ?? ""
        // The Android app's Firestore mapper stores Kotlin's `isOnline` as "online".
        isOnline = data["online"] as? Bool ?? data["isOnline"] as? Bool ?? true
        lastSeenMillis = int64(data["lastSeenMillis"])
        createdAtMillis = int64(data["createdAtMillis"])
        consultationsCompleted = int64(data["consultationsCompleted"])
        inCall = data["inCall"] as? Bool ?? false
        inCallSinceMillis = int64(data["inCallSinceMillis"])
        availableFrom = data["availableFrom"] as? String ?? ""
        availableTo = data["availableTo"] as? String ?? ""
        chatRatePerMin = Int(int64(data["chatRatePerMin"]))
        videoRatePerMin = Int(int64(data["videoRatePerMin"]))
        pendingReview = data["pendingReview"] as? Bool ?? false
        suspended = data["suspended"] as? Bool ?? false
    }

    var dictionary: [String: Any] {
        [
            "uid": uid, "name": name, "email": email, "photo": photo,
            "specialty": specialty, "experienceYears": experienceYears, "city": city, "bio": bio,
            "online": isOnline, "lastSeenMillis": lastSeenMillis,
            "createdAtMillis": createdAtMillis, "consultationsCompleted": consultationsCompleted,
            "inCall": inCall, "inCallSinceMillis": inCallSinceMillis,
            "availableFrom": availableFrom, "availableTo": availableTo,
            "chatRatePerMin": chatRatePerMin, "videoRatePerMin": videoRatePerMin,
            // Never "expertId": only the admin console sets that (firestore.rules).
            "pendingReview": pendingReview, "suspended": suspended
        ]
    }

    /// "back 10 AM" / "back tomorrow 10 AM" for an offline expert, from their usual hours; nil when not set.
    func backLabel(now: Int64) -> String? {
        let from = availableFrom.split(separator: ":").compactMap { Int($0) }
        guard from.count == 2 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let date = Date(timeIntervalSince1970: TimeInterval(now) / 1000)
        let nowMinutes = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let to = availableTo.split(separator: ":").compactMap { Int($0) }
        let endMinutes = to.count == 2 ? to[0] * 60 + to[1] : 24 * 60
        let time = Self.hourLabel(from[0], from[1])
        if nowMinutes < from[0] * 60 + from[1] { return "back \(time)" }
        if nowMinutes < endMinutes { return "back soon" }
        return "back tomorrow \(time)"
    }

    /// 10:00 → "10 AM", 18:30 → "6:30 PM".
    static func hourLabel(_ h: Int, _ m: Int) -> String {
        let h12 = h % 12 == 0 ? 12 : h % 12
        return (m == 0 ? "\(h12)" : String(format: "%d:%02d", h12, m)) + (h < 12 ? " AM" : " PM")
    }

    /// Switched on and their app checked in within presenceTimeoutMillis of `now`.
    func isPresent(at now: Int64) -> Bool { isOnline && now - lastSeenMillis < Self.presenceTimeoutMillis }

    /// On a call at `now` (ignoring a stale flag more than maxCallMillis old).
    func isBusy(at now: Int64) -> Bool { inCall && now - inCallSinceMillis < Self.maxCallMillis }

    var displaySpecialty: String { specialties.isEmpty ? "Vastu Expert" : specialties.joined(separator: " · ") }

    var displayBio: String { bio.isEmpty ? "\(name) hasn't added an introduction yet." : bio }

    /// "New" until they've done a consultation; there are no real ratings yet, so none are shown.
    var consultationsLabel: String {
        switch consultationsCompleted {
        case 0: return "New"
        case 1: return "1 consultation"
        default: return "\(consultationsCompleted) consultations"
        }
    }
}

extension Array where Element == ExpertProfile {
    /// Callable experts first, then busy, then offline; alphabetical within each.
    func sortedForDirectory(now: Int64) -> [ExpertProfile] {
        sorted { a, b in
            let ka = (a.isPresent(at: now) ? 0 : 1, a.isBusy(at: now) ? 1 : 0)
            let kb = (b.isPresent(at: now) ? 0 : 1, b.isBusy(at: now) ? 1 : 0)
            if ka != kb { return ka < kb }
            return a.name.lowercased() < b.name.lowercased()
        }
    }
}

/// One completed (or ended) call, logged under users/{uid}/callHistory.
struct CallHistoryEntry: Identifiable {
    var id = ""
    var expertId = ""
    var expertName = ""
    var callType = "" // "AUDIO" or "VIDEO"
    var startTimeMillis: Int64 = 0
    var durationSeconds = 0
    var cost = 0
    var channelName = ""

    init(expertId: String, expertName: String, callType: String, startTimeMillis: Int64,
         durationSeconds: Int, cost: Int, channelName: String) {
        self.expertId = expertId
        self.expertName = expertName
        self.callType = callType
        self.startTimeMillis = startTimeMillis
        self.durationSeconds = durationSeconds
        self.cost = cost
        self.channelName = channelName
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        expertId = data["expertId"] as? String ?? ""
        expertName = data["expertName"] as? String ?? ""
        callType = data["callType"] as? String ?? ""
        startTimeMillis = int64(data["startTimeMillis"])
        durationSeconds = Int(int64(data["durationSeconds"]))
        cost = Int(int64(data["cost"]))
        channelName = data["channelName"] as? String ?? ""
    }

    var dictionary: [String: Any] {
        [
            "id": "", "expertId": expertId, "expertName": expertName, "callType": callType,
            "startTimeMillis": startTimeMillis, "durationSeconds": durationSeconds,
            "cost": cost, "channelName": channelName
        ]
    }
}

/// Calls and chats with experts are paid from the wallet at the expert's own fees.
enum CallPricing {
    static let paidCalls = true
}

/// Rating and reviews shown for an expert, from expertStats/{uid}, which only
/// the rateSession Cloud Function writes (ratings come only from paid
/// sessions). 0 until someone has rated them.
struct ExpertDisplayExtras: Equatable {
    var rating = 0.0
    var reviewCount = 0
    var likes = 0
    var pricePerSession = 0

    /// "New" with no ratings, otherwise one decimal ("4.8").
    var ratingLabel: String { rating <= 0 ? "New" : String(format: "%.1f", rating) }

    static func forExpert(_ uid: String) -> ExpertDisplayExtras { ExpertStats.shared.stats[uid] ?? ExpertDisplayExtras() }
}

/// Profile of Anayra, VastuTalks' always-available AI Vastu agent
/// (VastuAgent gives her a mind, AgentVoice her voice). No second
/// account, Firestore signaling or Agora token is needed to call her;
/// she picks up after a short ring.
enum AnanyaAgent {
    static let id = "ai-agent-ananya"
    static let name = "Anayra"
    /// Her name in Devanagari, for Hindi strings.
    static let nameHi = "अनायरा"
    static let specialty = "Residential Vastu"
    /// Seeds her pravatar.cc picture; changing it changes her face.
    static let avatarSeed = "demo-expert-ananya"
    static let rating = 4.9
    static let pricePerSession = 1200
    /// Shows the call button for her on Home and in the chat. Turn off to offer only the chat.
    static let callEnabled = false
}
