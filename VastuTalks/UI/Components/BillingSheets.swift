import SwiftUI

/// The design's "Add Credits" sheet, paying through the App Store. Shared
/// by Profile and by chats/calls that run out of balance. `message` is shown
/// above the packs (e.g. "Your free minutes are used up").
struct AddMoneySheet: View {
    let onDismiss: () -> Void
    var message: String?

    @ObservedObject private var wallet = Wallet.shared
    @ObservedObject private var billing = AppStoreBilling.shared
    @State private var amount = 1000
    @State private var opening = false
    @State private var error: String?
    @State private var startBalance: Int?

    var body: some View {
        DesignSheet(onDismiss: onDismiss) {
            SheetHeader(title: "Add Credits", gradientTitle: true, onClose: onDismiss)
            if let message = message {
                Text(message).font(.vt(12.5, .regular)).foregroundColor(.textSecondary).padding(.top, 10)
            }
            VStack(spacing: 10.5) {
                ForEach(Wallet.topUps, id: \.amount) { pack in
                    Button { amount = pack.amount } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3.5) {
                                Text(rupees(pack.amount)).font(.vt(17.5, .bold)).foregroundColor(.textPrimary)
                                if pack.bonus > 0 {
                                    Text("+ \(rupees(pack.bonus)) bonus").font(.vt(10.5, .semibold)).foregroundColor(Color(hex: 0x51CF66))
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundColor(.vastuPrimary)
                        }
                        .padding(.horizontal, 21).padding(.vertical, 17.5)
                        .background(RoundedRectangle(cornerRadius: 14)
                            .fill(LinearGradient(colors: [Color(hex: 0xFAF5FF), Color(hex: 0xEEF2FF)], startPoint: .leading, endPoint: .trailing)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(amount == pack.amount ? Color.vastuPrimary : Color(hex: 0xE9D5FF), lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 21)
            if let error = error {
                Text(error).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xDC2626))
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.bottom, 10)
            }
            let busy = opening || billing.confirming
            Button {
                opening = true
                error = nil
                Task {
                    error = await billing.buy(amount: amount)
                    opening = false
                }
            } label: {
                ZStack {
                    if busy { ProgressView().tint(.white) } else {
                        Text("Proceed to Payment").font(.vt(14, .bold)).foregroundColor(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Gradients.primaryButton))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            Text("Paid securely through the App Store").font(.vt(11, .regular)).foregroundColor(.textSecondary)
                .frame(maxWidth: .infinity).padding(.top, 10)
        }
        .onAppear { if startBalance == nil { startBalance = wallet.balance } }
        // Close once the money lands.
        .onChange(of: wallet.balance) { balance in
            if let start = startBalance, balance > start { onDismiss() }
        }
    }
}

private let refundLine = "Not satisfied with your first paid session? Tell us within 24 hours for a full refund."

/// The design's sheet before a session with an expert. Offline: when they're
/// usually back, Notify me, and See who's online now. Online: rate, free
/// minutes (none — only Anayra has them), balance and how long that lasts,
/// a low-balance warning under 10 minutes, "Share my Anayra report", the
/// refund promise, and Start. `onStart` gets whether to share.
struct PreSessionSheet: View {
    let expert: ExpertProfile
    let now: Int64
    let video: Bool
    let onDismiss: () -> Void
    let onStart: (Bool) -> Void
    let onSeeOnline: () -> Void
    let onToast: (String) -> Void

    @ObservedObject private var wallet = Wallet.shared
    @ObservedObject private var billing = AppStoreBilling.shared
    @ObservedObject private var notify = NotifyWhenOnline.shared
    @State private var share = true
    @State private var buying = false

    private var first: String {
        let name = expert.name.hasPrefix("Dr. ") ? String(expert.name.dropFirst(4)) : expert.name
        return name.split(separator: " ").first.map(String.init) ?? name
    }

    var body: some View {
        let online = expert.isPresent(at: now)
        let perMin = max(video ? expert.callRate : expert.chatRate, 1)
        let mins = wallet.balance / perMin
        let low = mins < 10
        DesignSheet(onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ProfileAvatar(photo: expert.photo, name: expert.name, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(!online ? "\(first) is offline" : (video ? "Start a video call" : "Start a chat"))
                            .font(.vt(17, .bold)).foregroundColor(.textPrimary)
                        HStack(spacing: 3) {
                            Text(expert.name).font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x5B6475))
                            Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundColor(.vastuPrimary)
                            Text("Verified").font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x5B6475))
                        }
                    }
                }
                if !online {
                    let back = expert.backLabel(now: now).map { $0.hasPrefix("back ") ? String($0.dropFirst(5)) : $0 }
                    Text("\(first) is offline right now" + (back != nil && back != "soon" ? " and is usually back by \(back!)" : "")
                         + ". We’ll notify you the moment they’re online. You won’t be charged until a session starts.")
                        .font(.vt(13, .regular)).foregroundColor(Color(hex: 0x334155)).lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7F7FB)))
                    let notified = notify.experts.contains(expert.uid)
                    SheetButton(label: notified ? "You’ll be notified ✓" : "Notify me when online", filled: true) {
                        if !notified { notify.toggle(expert.uid) }
                        onToast("We’ll notify you when \(first) is online")
                        onDismiss()
                    }
                    SheetButton(label: "See who’s online now", filled: false) { onDismiss(); onSeeOnline() }
                } else {
                    let rows: [(String, String)] = [
                        ("Rate", "₹\(perMin)/min (\(rupees(perMin * 60))/hr)"),
                        ("Free minutes", "None (Anayra has \(wallet.freeSecondsPerDay / 60) free)"),
                        ("Wallet balance", rupees(wallet.balance)),
                        ("You can talk for", mins >= 60 ? "about \(mins / 60) hr \(mins % 60) min" : "about \(mins) min")
                    ]
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                            HStack {
                                Text(row.0).font(.vt(13.5, .regular)).foregroundColor(Color(hex: 0x5B6475))
                                Spacer()
                                Text(row.1).font(.vt(13.5, .bold)).foregroundColor(.textPrimary).multilineTextAlignment(.trailing)
                            }
                            .padding(.vertical, 11)
                            if i < rows.count - 1 { Rectangle().fill(Color(hex: 0xF1F1F5)).frame(height: 1) }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cardBorder, lineWidth: 1))
                    if low {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.circle").font(.system(size: 15)).foregroundColor(Color(hex: 0x7F1D1D))
                            Text("Low balance: about \(mins) min at this rate. Add money now so your session doesn’t drop midway.")
                                .font(.vt(13, .medium)).foregroundColor(Color(hex: 0x7F1D1D)).lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFEF2F2)))
                    }
                    Button { share.toggle() } label: {
                        HStack(alignment: .top, spacing: 12) {
                            RoundedRectangle(cornerRadius: 7).fill(share ? Color.vastuPrimary : .white)
                                .frame(width: 22, height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.vastuPrimary, lineWidth: 2))
                                .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(.white).opacity(share ? 1 : 0))
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Share my Anayra report and home scan").font(.vt(13.5, .semibold)).foregroundColor(.textPrimary)
                                Text("So you don’t repeat yourself or pay for set-up time.").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7F7FB)))
                    }
                    .buttonStyle(.plain)
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 13)).foregroundColor(Color(hex: 0x334155))
                        Text(refundLine).font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x334155)).lineSpacing(3)
                    }
                    if low {
                        SheetButton(label: "Add ₹500", filled: true, busy: buying || billing.confirming) {
                            buying = true
                            Task {
                                if let error = await billing.buy(amount: 500) { onToast(error) }
                                buying = false
                            }
                        }
                        SheetButton(label: "Start anyway", filled: false) { onStart(share) }
                    } else {
                        SheetButton(label: (video ? "Start video call" : "Start chat") + " · ₹\(perMin)/min", filled: true) { onStart(share) }
                    }
                }
            }
            .padding(.bottom, 16)
        }
    }
}

struct SheetButton: View {
    let label: String
    let filled: Bool
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if filled {
                    RoundedRectangle(cornerRadius: 14).fill(Color.vastuPrimary)
                } else {
                    RoundedRectangle(cornerRadius: 14).fill(Color.white)
                    RoundedRectangle(cornerRadius: 14).stroke(Color.vastuPrimary, lineWidth: 1.5)
                }
                if busy { ProgressView().tint(filled ? .white : .vastuPrimary) } else {
                    Text(label).font(.vt(14, .semibold)).foregroundColor(filled ? .white : Color(hex: 0x5B4BD6))
                }
            }
            .frame(height: 50)
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

/// Fills in what "Share my Anayra report" sends, then starts the call.
@MainActor
func startExpertCall(share: Bool, start: @escaping () -> Void) {
    guard share else {
        PendingShare.report = ""
        start()
        return
    }
    Task {
        PendingShare.report = await Task.detached { AgentChatStore().sharedSummary() ?? "" }.value
        start()
    }
}
