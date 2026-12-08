import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import Foundation

/// Live ratings for every expert (expertStats/), started once at app launch.
final class ExpertStats: ObservableObject {
    static let shared = ExpertStats()
    @Published private(set) var stats: [String: ExpertDisplayExtras] = [:]
    private var registration: ListenerRegistration?
    private var authHandle: AuthStateDidChangeListenerHandle?

    func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard let self = self, user != nil, self.registration == nil else { return }
            self.registration = Firestore.firestore().collection("expertStats").addSnapshotListener { snap, _ in
                guard let snap = snap else { return }
                var next: [String: ExpertDisplayExtras] = [:]
                for doc in snap.documents {
                    let d = doc.data()
                    let count = Int(int64(d["ratingCount"]))
                    let sum = Double(int64(d["ratingSum"]))
                    next[doc.documentID] = ExpertDisplayExtras(
                        rating: count > 0 ? sum / Double(count) : 0,
                        reviewCount: count,
                        likes: Int(int64(d["likes"]))
                    )
                }
                self.stats = next
            }
        }
    }
}

/// "Notify me" on offline experts. The list lives on the user's own profile
/// (users/{uid}.notifyExperts); the onExpertPresence Cloud Function pushes a
/// notification when one of them comes online and takes them off the list.
final class NotifyWhenOnline: ObservableObject {
    static let shared = NotifyWhenOnline()
    @Published private(set) var experts: Set<String> = []
    private var registration: ListenerRegistration?
    private var authHandle: AuthStateDidChangeListenerHandle?

    func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard let self = self else { return }
            self.registration?.remove()
            self.registration = nil
            self.experts = []
            guard let uid = user?.uid else { return }
            self.registration = Firestore.firestore().collection("users").document(uid).addSnapshotListener { snap, _ in
                self.experts = Set(snap?.data()?["notifyExperts"] as? [String] ?? [])
            }
        }
    }

    /// Turns the reminder for `expertUid` on or off; returns whether it's now on.
    @discardableResult
    func toggle(_ expertUid: String) -> Bool {
        guard let uid = Auth.auth().currentUser?.uid else { return false }
        let on = !experts.contains(expertUid)
        if on { experts.insert(expertUid) } else { experts.remove(expertUid) }
        Firestore.firestore().collection("users").document(uid).setData(
            ["notifyExperts": on ? FieldValue.arrayUnion([expertUid]) : FieldValue.arrayRemove([expertUid])],
            merge: true
        )
        return on
    }
}

/// One paid session's share for the expert (expertEarnings/{uid}/entries).
struct EarningEntry: Identifiable, Equatable {
    let id: String
    let paise: Int64
    let minutes: Int64
    let clientName: String
    let atMillis: Int64
}

/// A withdrawal the expert asked for (payoutRequests/), paid by hand by the team.
struct PayoutRequest: Identifiable, Equatable {
    let id: String
    let paise: Int64
    let upiId: String
    let status: String
    let atMillis: Int64
}

/// The signed-in expert's earnings, kept live from Firestore (written only by the server).
final class ExpertEarnings: ObservableObject {
    @Published private(set) var balancePaise: Int64 = 0
    @Published private(set) var upiId = ""
    @Published private(set) var entries: [EarningEntry] = []
    @Published private(set) var payouts: [PayoutRequest] = []
    private var listeners: [ListenerRegistration] = []

    init() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let db = Firestore.firestore()
        let doc = db.collection("expertEarnings").document(uid)
        listeners = [
            doc.addSnapshotListener { [weak self] snap, _ in
                self?.balancePaise = int64(snap?.data()?["balancePaise"])
                self?.upiId = snap?.data()?["upiId"] as? String ?? ""
            },
            doc.collection("entries").order(by: "updatedAt", descending: true).limit(to: 200)
                .addSnapshotListener { [weak self] snap, _ in
                    self?.entries = (snap?.documents ?? []).map { d in
                        let data = d.data()
                        var at = int64(data["createdAtMillis"])
                        if at == 0, let ts = data["updatedAt"] as? Timestamp { at = Int64(ts.dateValue().timeIntervalSince1970 * 1000) }
                        return EarningEntry(id: d.documentID, paise: int64(data["paise"]), minutes: int64(data["minutes"]),
                                            clientName: data["clientName"] as? String ?? "", atMillis: at)
                    }
                },
            db.collection("payoutRequests").whereField("expertUid", isEqualTo: uid)
                .addSnapshotListener { [weak self] snap, _ in
                    self?.payouts = (snap?.documents ?? []).map { d in
                        let data = d.data()
                        return PayoutRequest(id: d.documentID, paise: int64(data["amountPaise"]), upiId: data["upiId"] as? String ?? "",
                                             status: data["status"] as? String ?? "requested", atMillis: int64(data["createdAtMillis"]))
                    }.sorted { $0.atMillis > $1.atMillis }
                }
        ]
    }

    deinit { listeners.forEach { $0.remove() } }

    func earned(from: Int64, to: Int64) -> Int64 {
        entries.filter { $0.atMillis >= from && $0.atMillis < to }.reduce(0) { $0 + $1.paise }
    }
}

enum ExpertPayouts {
    /// Asks for the whole balance to be paid to `upiId`; nil on success, else the reason.
    static func request(upiId: String) async -> String? {
        do {
            _ = try await Functions.functions().httpsCallable("requestPayout")
                .call(["upiId": upiId.trimmingCharacters(in: .whitespaces)])
            return nil
        } catch {
            let message = (error as NSError).localizedDescription
            return message.isEmpty ? "Couldn't send the request. Try again." : message
        }
    }
}

/// Rating a finished session with an expert (rateSession Cloud Function).
enum SessionRatings {
    /// nil on success, else the reason.
    static func rate(sessionId: String, stars: Int, comment: String) async -> String? {
        do {
            _ = try await Functions.functions().httpsCallable("rateSession")
                .call(["sessionId": sessionId, "stars": stars, "comment": comment])
            return nil
        } catch {
            return (error as NSError).localizedDescription
        }
    }
}
