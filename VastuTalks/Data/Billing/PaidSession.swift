import Combine
import FirebaseFunctions
import Foundation
import SwiftUI

enum PaidKind: String {
    case agent, expert
}

/// Anayra is free: AI chat, the AI call and the room scan cost nothing, with
/// no daily limit. Nothing is charged for them and no billing session is
/// opened, so none of the free-minute, low-balance or Add money UI appears.
///
/// The server refuses to charge agent sessions as well (billingTick in
/// functions/billing.js), so installs older than this build stop being
/// charged too, not just this one.
///
/// Only human experts are billed. The wallet, top-ups and expert earnings
/// are unchanged. Same as Android's AGENT_IS_FREE in PaidSession.kt.
let agentIsFree = true

/// What a paid session (AI chat, AI call, expert call) shows: free time
/// left today, the rate once that's used, what this session has cost, and
/// whether the wallet has run out. Charging itself happens on the server
/// (billingTick), one minute at a time — same as Android's PaidSession.kt.
///
/// Own one with @StateObject, then call `setActive(true)` once the session
/// really starts (e.g. once the expert has joined).
@MainActor
final class PaidSession: ObservableObject {
    let kind: PaidKind
    let targetId: String
    let label: String
    /// Chats pause in the background; calls keep billing.
    let pauseInBackground: Bool
    /// For expert sessions, "chat" or "video": which of the expert's prices applies.
    let mode: String

    @Published private(set) var ratePerMin: Int
    /// Seconds of free time left, counting down live; 0 once charging.
    @Published private(set) var freeLeftSeconds: Int
    /// Rupees charged in this session so far.
    @Published private(set) var sessionCost = 0
    /// No free minutes left and less than a minute's worth in the wallet: stop and offer Add money.
    @Published private(set) var outOfBalance = false
    /// Minutes charged so far plus free ones, for the summary.
    @Published private(set) var minutes = 0
    /// The billing session id, needed to rate the session afterwards.
    let sessionId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

    /// Free with no limit and nothing to count down: Anayra, see `agentIsFree`.
    let unlimitedFree: Bool

    var isFree: Bool { unlimitedFree || freeLeftSeconds > 0 }
    /// Time to warn: as in the design, five minutes' worth or less with an expert
    /// (also when the balance chip turns red); under two minutes' with Anayra.
    var lowBalance: Bool { !unlimitedFree && !isFree && ratePerMin > 0 && Wallet.shared.balance <= ratePerMin * (kind == .expert ? 5 : 2) }

    private var active = false
    private var inForeground = true
    private var loop: Task<Void, Never>?
    private var countdown: Task<Void, Never>?
    private var bag = Set<AnyCancellable>()

    init(kind: PaidKind, targetId: String, label: String, pauseInBackground: Bool = false, mode: String = "video") {
        self.kind = kind
        self.targetId = targetId
        self.label = label
        self.pauseInBackground = pauseInBackground
        self.mode = mode
        unlimitedFree = kind == .agent && agentIsFree
        let wallet = Wallet.shared
        ratePerMin = unlimitedFree ? 0 : (kind == .agent ? wallet.agentRatePerMin : wallet.expertRatePerMin)
        freeLeftSeconds = (kind == .agent && !agentIsFree) ? wallet.freeSecondsLeftToday : 0

        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.setForeground(false) }.store(in: &bag)
        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in self?.setForeground(true) }.store(in: &bag)
        // Money added while stopped: carry on by itself.
        wallet.$balance.sink { [weak self] balance in
            guard let self = self else { return }
            if self.outOfBalance && balance >= self.ratePerMin { self.retry() }
        }.store(in: &bag)
    }

    deinit {
        loop?.cancel()
        countdown?.cancel()
    }

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        restart()
    }

    /// Stops billing for good (session over).
    func stop() {
        active = false
        loop?.cancel()
        countdown?.cancel()
    }

    /// Try again after the user adds money.
    func retry() {
        guard outOfBalance else { return }
        outOfBalance = false
        restart()
    }

    private func setForeground(_ on: Bool) {
        inForeground = on
        if pauseInBackground { restart() }
    }

    /// Anayra costs nothing, so no session is ever opened and billingTick is
    /// never called: there is nothing to charge, count down or run out of.
    private var running: Bool { !unlimitedFree && active && (inForeground || !pauseInBackground) && !outOfBalance }

    private func restart() {
        loop?.cancel()
        loop = nil
        guard running else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { return }
                let wait = await self.tick()
                if wait == nil { return }
                try? await Task.sleep(nanoseconds: UInt64(wait!) * 1_000_000)
            }
        }
    }

    /// One billingTick; returns how long to wait in ms, or nil to stop.
    private func tick() async -> Int? {
        do {
            let result = try await Functions.functions().httpsCallable("billingTick").call([
                "sessionId": sessionId, "kind": kind.rawValue, "targetId": targetId, "label": label, "mode": mode
            ])
            let d = result.data as? [String: Any] ?? [:]
            func num(_ key: String) -> Int { (d[key] as? NSNumber)?.intValue ?? 0 }
            Wallet.shared.updateFromServer(balance: num("balance"))
            ratePerMin = num("ratePerMin")
            sessionCost = num("sessionCost")
            if d["allowed"] as? Bool != true {
                outOfBalance = true
                freeLeftSeconds = 0
                countdown?.cancel()
                return nil
            }
            let paidFor = num("paidForMs")
            if paidFor >= 55_000 { minutes += 1 }
            // Free time = the free minute now running (if it is one) + whole free minutes still unused today.
            let freeAtTick = d["freeMinute"] as? Bool == true ? num("freeSecondsLeft") + paidFor / 1000 : 0
            startCountdown(from: freeAtTick)
            return max(paidFor - 3_000, 5_000)
        } catch {
            // Network hiccup: keep the session going and try again shortly.
            print("billingTick failed: \(error.localizedDescription)")
            return 10_000
        }
    }

    /// Smooth countdown between ticks.
    private func startCountdown(from seconds: Int) {
        countdown?.cancel()
        freeLeftSeconds = seconds
        guard seconds > 0 else { return }
        let start = Date()
        countdown = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self = self else { return }
                self.freeLeftSeconds = max(0, seconds - Int(Date().timeIntervalSince(start)))
                if self.freeLeftSeconds == 0 { return }
            }
        }
    }
}
