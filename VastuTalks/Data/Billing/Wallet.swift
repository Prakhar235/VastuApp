import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import Foundation
import SwiftUI

/// One line in the wallet history: money added (amount > 0) or spent on a session.
struct WalletTransaction: Identifiable, Equatable {
    let id: String
    let amount: Int
    let title: String
    let method: String
    let timeMillis: Int64
}

/// The signed-in user's wallet, live from Firestore (wallets/{uid}). Only
/// Cloud Functions change it — top-ups in verifyApplePurchase (iPhone) or
/// verifyPlayPurchase (Android), per-minute charges in billingTick — so the
/// app only reads it. The same wallet works on both platforms.
final class Wallet: ObservableObject {
    static let shared = Wallet()

    /// Top-up packs on the Add money sheet: rupees paid to bonus. Each is an
    /// App Store consumable "wallet_<amount>"; credits must match TOP_UPS in functions/billing.js.
    static let topUps: [(amount: Int, bonus: Int)] = [(500, 0), (1000, 100), (2000, 250), (5000, 750)]

    static func productId(for amount: Int) -> String { "wallet_\(amount)" }

    @Published private(set) var balance = 0
    @Published private(set) var transactions: [WalletTransaction] = []

    /// Rates from config/billing, with the same defaults as the server.
    @Published private(set) var agentRatePerMin = 5
    @Published private(set) var expertRatePerMin = 5
    /// The expert's share of each paid minute, in percent.
    @Published private(set) var expertSharePercent = 70
    @Published private(set) var freeSecondsPerDay = 10 * 60

    private var freeDay: String?
    private var freeSecondsUsed = 0
    private var listeners: [ListenerRegistration] = []
    private var authHandle: AuthStateDidChangeListenerHandle?

    /// Free seconds still left today (the server is the one that actually decides).
    var freeSecondsLeftToday: Int {
        max(0, freeSecondsPerDay - (freeDay == Self.indiaDay() ? freeSecondsUsed : 0))
    }

    var balanceText: String { rupees(balance) }

    func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in self?.listen(user?.uid) }
    }

    private func listen(_ uid: String?) {
        listeners.forEach { $0.remove() }
        listeners = []
        balance = 0
        transactions = []
        freeDay = nil
        freeSecondsUsed = 0
        guard let uid = uid else { return }
        let db = Firestore.firestore()
        let wallet = db.collection("wallets").document(uid)
        listeners = [
            wallet.addSnapshotListener { [weak self] snap, _ in
                guard let self = self, let snap = snap else { return }
                let d = snap.data() ?? [:]
                self.balance = Int(int64(d["balance"]))
                self.freeDay = d["freeDay"] as? String
                self.freeSecondsUsed = Int(int64(d["freeSecondsUsed"]))
            },
            wallet.collection("transactions").order(by: "updatedAt", descending: true).limit(to: 100)
                .addSnapshotListener { [weak self] snap, _ in
                    guard let self = self, let snap = snap else { return }
                    self.transactions = snap.documents.map { doc in
                        let d = doc.data()
                        let stamp = (d["createdAt"] as? Timestamp) ?? (d["updatedAt"] as? Timestamp)
                        return WalletTransaction(
                            id: doc.documentID,
                            amount: Int(int64(d["amount"])),
                            title: d["title"] as? String ?? "",
                            method: d["method"] as? String ?? "",
                            timeMillis: stamp.map { Int64($0.dateValue().timeIntervalSince1970 * 1000) } ?? 0
                        )
                    }
                },
            db.collection("config").document("billing").addSnapshotListener { [weak self] snap, _ in
                guard let self = self, let d = snap?.data() else { return }
                if let v = d["agentRatePerMin"] as? NSNumber { self.agentRatePerMin = v.intValue }
                if let v = d["expertRatePerMin"] as? NSNumber { self.expertRatePerMin = v.intValue }
                if let v = d["expertSharePercent"] as? NSNumber { self.expertSharePercent = v.intValue }
                if let v = d["freeSecondsPerDay"] as? NSNumber { self.freeSecondsPerDay = v.intValue }
            }
        ]
    }

    /// Called with the server's figures after a tick, so the UI doesn't wait for the snapshot.
    func updateFromServer(balance newBalance: Int) {
        balance = newBalance
    }

    /// "2026-12-05" in India, matching indiaDay() in functions/billing.js.
    private static func indiaDay() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Kolkata")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

/// "₹1,100" in Indian grouping.
func rupees(_ n: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "en_IN")
    f.maximumFractionDigits = 0
    return "₹" + (f.string(from: NSNumber(value: n)) ?? "\(n)")
}

/// "₹1,234.50" (paise dropped when whole).
func rupees(paise: Int64) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "en_IN")
    f.minimumFractionDigits = paise % 100 == 0 ? 0 : 2
    f.maximumFractionDigits = 2
    return "₹" + (f.string(from: NSNumber(value: Double(paise) / 100)) ?? "\(paise / 100)")
}

/// Followed experts, kept on this phone only (as on Android's SampleShop).
final class Following: ObservableObject {
    static let shared = Following()
    private static let key = "following_experts"
    @Published private(set) var uids: Set<String>

    private init() {
        uids = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    func toggle(_ uid: String) {
        if uids.contains(uid) { uids.remove(uid) } else { uids.insert(uid) }
        UserDefaults.standard.set(Array(uids), forKey: Self.key)
    }
}
