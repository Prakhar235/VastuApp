import FirebaseAuth
import SwiftUI

// The Partner app's palette (design: "Expert App").
private let pageBg = Color(hex: 0xF6F5FB)
private let slate = Color(hex: 0x64748B)
private let body4A = Color(hex: 0x4A5568)
private let hairline = Color(hex: 0xF1F0F6)
private let cardShadow = Color(hex: 0x1E1650).opacity(0.12)

/// How long a caller's phone keeps ringing before it gives up (see LiveCallingView).
private let ringSeconds = 45

private enum ExpertTab: Int, CaseIterable {
    case home, sessions, earnings, profile
    var label: String { ["Home", "Sessions", "Earnings", "Profile"][rawValue] }
    var icon: String { ["house", "list.bullet.rectangle", "wallet.pass", "person"][rawValue] }
}

/// The design's Partner app for a signed-in Vastu expert: Home (online
/// switch, today's numbers, articles), Sessions (consultation history),
/// Earnings and Profile, with a sheet for a client's incoming call.
///
/// Everything shown is real: earnings are the expert's share of paid
/// minutes (server-credited, expertEarnings/), ratings come from rated
/// sessions (expertStats/).
struct ExpertAppView: View {
    @ObservedObject var viewModel: HomeViewModel
    @StateObject private var earnings = ExpertEarnings()
    @State private var tab = ExpertTab.home
    @State private var sessionsTab = 0
    @State private var editing = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                switch tab {
                case .home:
                    ExpertHomeTab(viewModel: viewModel, earnings: earnings) { sessionsTab = 1; tab = .sessions }
                case .sessions:
                    SessionsTab(history: viewModel.callHistory, selected: $sessionsTab)
                case .earnings:
                    EarningsTab(earnings: earnings)
                case .profile:
                    ExpertProfileTab(viewModel: viewModel) { editing = true }
                }
            }
            .background(pageBg.ignoresSafeArea())
            BottomNav(selected: $tab)
        }
        .overlay {
            if let call = viewModel.incomingCall {
                RequestSheet(call: call, ratePerMin: viewModel.myExpertProfile?.callRate ?? Wallet.shared.expertRatePerMin).id(call.callId)
            }
        }
        .sheet(isPresented: $editing) {
            if let me = viewModel.myExpertProfile {
                EditExpertDetailsSheet(me: me) { await viewModel.updateDetails(city: $0, experienceYears: $1, bio: $2) }
            }
        }
        .onAppear { viewModel.loadCallHistory() }
        .onChange(of: viewModel.incomingCall?.callId) { _ in viewModel.loadCallHistory() }
    }
}

// MARK: - Home

private struct ExpertHomeTab: View {
    @ObservedObject var viewModel: HomeViewModel
    @ObservedObject var earnings: ExpertEarnings
    @ObservedObject private var stats = ExpertStats.shared
    let onSeeAll: () -> Void

    var body: some View {
        let me = viewModel.myExpertProfile
        let online = me?.isOnline ?? true
        let history = viewModel.callHistory
        let today = history.filter { isToday($0.startTimeMillis) }
        let router = AppRouter.shared
        VStack(spacing: 0) {
            // Dark hero with greeting, bell and the online switch.
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ExpertBadgeAvatar(me: me, size: 46, radius: 15, fontSize: 15)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(greeting()).font(.vt(11.5, .regular)).foregroundColor(.white.opacity(0.75))
                        HStack(spacing: 5) {
                            Text(me?.name ?? "").font(.vt(16, .bold)).foregroundColor(.white).lineLimit(1)
                            Image(systemName: "checkmark.seal.fill").font(.system(size: 13)).foregroundColor(.partnerGold)
                                .accessibilityLabel("Verified")
                        }
                    }
                    .padding(.leading, 12)
                    Spacer(minLength: 8)
                    HeroIconButton(icon: "bubble.left", label: "Messages", badge: viewModel.unreadMessages > 0) { router.push(.chats) }
                    HeroIconButton(icon: "bell", label: "Notifications", badge: viewModel.unreadNotifications > 0) { router.push(.notifications) }
                        .padding(.leading, 8)
                }
                OnlineSwitchCard(online: online) { viewModel.setOnline(!online) }
            }
            .padding(.horizontal, 20).padding(.top, safeTop + 10).padding(.bottom, 70)
            .background(
                ZStack {
                    PartnerStyle.hero
                    Circle().fill(Color(hex: 0xF59E0B).opacity(0.28)).frame(width: 200, height: 200).blur(radius: 70)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).offset(x: 50, y: -70)
                }
                .clipped()
            )

            // 2×2 numbers, overlapping the hero.
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    let dayStart = startOfDay(millisNow())
                    StatCard(icon: "wallet.pass", label: "Earned today", value: rupees(paise: earnings.earned(from: dayStart, to: .max)),
                             bg: Color(hex: 0xFEF3C7), fg: Color(hex: 0xB45309))
                    StatCard(icon: "bubble.left", label: "Sessions today", value: "\(today.count)", bg: Color(hex: 0xEEEAFE), fg: Color(hex: 0x5B4BD6))
                }
                HStack(spacing: 10) {
                    StatCard(icon: "star", label: "Rating", value: me.map { ExpertDisplayExtras.forExpert($0.uid).ratingLabel } ?? "New",
                             bg: Color(hex: 0xFFF7ED), fg: Color(hex: 0xEA580C))
                    StatCard(icon: "clock", label: "Consultations", value: "\(me?.consultationsCompleted ?? 0)",
                             bg: Color(hex: 0xECFDF5), fg: Color(hex: 0x15803D))
                }
            }
            .padding(.horizontal, 16)
            .offset(y: -48)
            .padding(.bottom, -48)

            VStack(alignment: .leading, spacing: 14) {
                WriteArticleCard(likes: viewModel.posts.reduce(0) { $0 + $1.likeCount }) { router.push(.createPost) }

                SectionHeader(title: "Recent consultations", action: history.isEmpty ? nil : "See all", onAction: onSeeAll)
                WhiteCard(horizontal: 16, vertical: 4) {
                    if history.isEmpty {
                        EmptyLine("No consultations yet. Stay online — clients can call you any time.")
                    } else {
                        ForEach(Array(history.prefix(3).enumerated()), id: \.offset) { i, h in HistoryRow(entry: h, divider: i > 0) }
                    }
                }

                let draftTitle: String? = ArticleDraft.exists ? (ArticleDraft.load().title.isEmpty ? "Untitled draft" : ArticleDraft.load().title) : nil
                let count = viewModel.posts.count + (draftTitle != nil ? 1 : 0)
                SectionHeader(title: "Your articles", trailing: count == 1 ? "1 article" : "\(count) articles")
                WhiteCard(horizontal: 14, vertical: 4) {
                    if let draft = draftTitle {
                        ArticleRow(title: draft, image: nil, status: "Draft", statusBg: Color(hex: 0xF1F5F9), statusFg: Color(hex: 0x475569),
                                   meta: "Tap to continue", divider: false) { router.push(.createPost) }
                    }
                    ForEach(Array(viewModel.posts.enumerated()), id: \.element.id) { i, p in
                        ArticleRow(title: p.title.isEmpty ? String(p.text.split(separator: "\n").first ?? "") : p.title,
                                   image: p.image, status: "Published", statusBg: Color(hex: 0xECFDF5), statusFg: Color(hex: 0x15803D),
                                   meta: [p.category, "♥ \(p.likeCount)", "\(p.commentCount) comments"].filter { !$0.isEmpty }.joined(separator: " · "),
                                   divider: i > 0 || draftTitle != nil) { router.push(.postDetail(postId: p.id)) }
                    }
                    if count == 0 { EmptyLine("Nothing published yet. Your articles appear on your profile and in the Explore feed.") }
                }
            }
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 24)
        }
    }
}

private struct OnlineSwitchCard: View {
    let online: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Circle().fill(online ? Color(hex: 0x4ADE80) : Color(hex: 0x94A3B8)).frame(width: 12, height: 12)
                    .padding(4).background(Circle().fill(online ? Color(hex: 0x4ADE80).opacity(0.25) : Color(hex: 0x94A3B8).opacity(0.2)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(online ? "You’re online" : "You’re offline").font(.vt(14, .semibold)).foregroundColor(.white)
                    Text(online ? "Clients can send you chat & video requests" : "Clients can still call you — your phone will ring")
                        .font(.vt(11, .regular)).foregroundColor(.white.opacity(0.75))
                }
                Spacer(minLength: 0)
                ZStack(alignment: online ? .trailing : .leading) {
                    Capsule().fill(online ? Color(hex: 0x22C55E) : Color.white.opacity(0.25))
                    Circle().fill(Color.white).frame(width: 20, height: 20).padding(3)
                }
                .frame(width: 46, height: 26)
                .animation(.easeInOut(duration: 0.2), value: online)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(online ? "Go offline" : "Go online")
        .padding(.top, 18)
    }
}

private struct StatCard: View {
    let icon: String
    let label: String
    let value: String
    let bg: Color
    let fg: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 14)).foregroundColor(fg)
                .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 10).fill(bg))
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.vt(18, .bold)).foregroundColor(.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.vt(11, .regular)).foregroundColor(slate)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white).shadow(color: cardShadow, radius: 10, y: 4))
    }
}

private struct WriteArticleCard: View {
    let likes: Int64
    let onWrite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "pencil").font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(LinearGradient(colors: [Color(hex: 0x6C5CE7), Color(hex: 0xA855F7)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Share your Vastu knowledge").font(.vt(14, .bold)).foregroundColor(.textPrimary)
                    Text("Articles appear on your profile and in the Explore feed.").font(.vt(11.5, .regular)).foregroundColor(body4A)
                }
            }
            HStack(spacing: 14) {
                Button(action: onWrite) {
                    HStack(spacing: 7) {
                        Image(systemName: "pencil").font(.system(size: 14))
                        Text("Write article").font(.vt(13, .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color.vastuPrimary))
                }
                .buttonStyle(.plain)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(likes)").font(.vt(13, .bold)).foregroundColor(.textPrimary)
                    Text("likes on your articles").font(.vt(11, .regular)).foregroundColor(body4A)
                }
                .padding(.trailing, 4)
            }
        }
        .padding(16)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(LinearGradient(colors: [Color(hex: 0xF3F0FF), Color(hex: 0xFDF4FF)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().fill(Color(hex: 0xC4B5FD).opacity(0.45)).frame(width: 120, height: 120).blur(radius: 30)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).offset(x: 30, y: -30)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
        )
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(hex: 0xE9E3FF), lineWidth: 1))
    }
}

private struct ArticleRow: View {
    let title: String
    let image: String?
    let status: String
    let statusBg: Color
    let statusFg: Color
    let meta: String
    let divider: Bool
    let onClick: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if divider { Rectangle().fill(hairline).frame(height: 1) }
            Button(action: onClick) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xEEEAFE))
                        if let cover = image.flatMap({ ProfilePhotos.decode($0) }) {
                            Color.clear.overlay(Image(uiImage: cover).resizable().scaledToFill()).clipShape(RoundedRectangle(cornerRadius: 14))
                        } else {
                            Image(systemName: "doc.text").font(.system(size: 19)).foregroundColor(Color(hex: 0x5B4BD6))
                        }
                    }
                    .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.vt(13, .semibold)).foregroundColor(.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text(status).font(.vt(10.5, .bold)).foregroundColor(statusFg)
                                .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(statusBg))
                            Text(meta).font(.vt(10.5, .regular)).foregroundColor(slate).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Sessions

private struct SessionsTab: View {
    let history: [CallHistoryEntry]
    @Binding var selected: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Consultations").font(.vt(22, .bold)).foregroundColor(.textPrimary)
            Segmented(labels: ["Upcoming · 0", "Completed"], selected: $selected)
            if selected == 0 {
                WhiteCard(horizontal: 16, vertical: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "calendar").font(.system(size: 18)).foregroundColor(Color(hex: 0x5B4BD6))
                            .frame(width: 42, height: 42).background(RoundedRectangle(cornerRadius: 13).fill(Color(hex: 0xEEEAFE)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("No scheduled consultations").font(.vt(13.5, .semibold)).foregroundColor(.textPrimary)
                            Text("Clients reach you instantly by call or chat while you’re online.").font(.vt(11.5, .regular)).foregroundColor(slate)
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                WhiteCard(horizontal: 16, vertical: 4) {
                    if history.isEmpty { EmptyLine("Your finished calls will show here.") }
                    ForEach(Array(history.enumerated()), id: \.offset) { i, h in HistoryRow(entry: h, divider: i > 0) }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, safeTop + 16).padding(.bottom, 24)
    }
}

private struct HistoryRow: View {
    let entry: CallHistoryEntry
    let divider: Bool

    var body: some View {
        let tint = tintFor(entry.expertName)
        let video = entry.callType == CallType.video.rawValue
        VStack(spacing: 0) {
            if divider { Rectangle().fill(hairline).frame(height: 1) }
            HStack(spacing: 12) {
                Text(initials(entry.expertName)).font(.vt(12.5, .bold)).foregroundColor(tint.1)
                    .frame(width: 38, height: 38).background(RoundedRectangle(cornerRadius: 12).fill(tint.0))
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.expertName.isEmpty ? "Client" : entry.expertName).font(.vt(13, .semibold)).foregroundColor(.textPrimary).lineLimit(1)
                    Text("\(video ? "Video call" : "Audio call") · \(durationLabel(entry.durationSeconds)) · \(dateLabel(entry.startTimeMillis))")
                        .font(.vt(11, .regular)).foregroundColor(slate).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(entry.cost > 0 ? rupees(entry.cost) : "Free").font(.vt(13, .bold)).foregroundColor(Color(hex: 0x16A34A))
            }
            .padding(.vertical, 13)
        }
    }
}

// MARK: - Earnings

private struct EarningsTab: View {
    @ObservedObject var earnings: ExpertEarnings
    @ObservedObject private var wallet = Wallet.shared
    @State private var withdrawOpen = false
    @State private var toast: String?

    var body: some View {
        let weekStart = startOfWeek()
        let week = (0..<7).map { d -> Int in
            let from = weekStart + Int64(d) * dayMillis
            return Int(earnings.earned(from: from, to: from + dayMillis) / 100)
        }
        let weekPaise = earnings.earned(from: weekStart, to: .max)
        let lastWeekPaise = earnings.earned(from: weekStart - 7 * dayMillis, to: weekStart)
        let balance = earnings.balancePaise
        VStack(alignment: .leading, spacing: 14) {
            Text("Earnings").font(.vt(22, .bold)).foregroundColor(.textPrimary)
            VStack(alignment: .leading, spacing: 0) {
                Text("Available to withdraw").font(.vt(11.5, .regular)).foregroundColor(.white.opacity(0.75))
                Text(rupees(paise: balance)).font(.vt(30, .bold)).foregroundColor(.white).padding(.top, 4)
                Text("Your \(wallet.expertSharePercent)% share of every paid minute. Withdrawals reach your UPI within 2 working days (minimum ₹100).")
                    .font(.vt(11, .regular)).foregroundColor(.white.opacity(0.75)).lineSpacing(2)
                    .padding(.top, 4).padding(.bottom, 16)
                Button {
                    if balance >= 10_000 { withdrawOpen = true } else { toast = "You can withdraw once you’ve earned ₹100" }
                } label: {
                    Text(earnings.upiId.isEmpty ? "Withdraw" : "Withdraw to \(earnings.upiId)").font(.vt(13.5, .bold)).foregroundColor(.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 13).fill(PartnerStyle.gold))
                        .opacity(balance >= 10_000 ? 1 : 0.5)
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .background(
                ZStack {
                    PartnerStyle.hero
                    Circle().fill(Color(hex: 0xF59E0B).opacity(0.35)).frame(width: 170, height: 170).blur(radius: 60)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).offset(x: 40, y: -60)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22))
            )

            WhiteCard(horizontal: 16, vertical: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("This week").font(.vt(11.5, .regular)).foregroundColor(slate)
                        Text(rupees(paise: weekPaise)).font(.vt(20, .bold)).foregroundColor(.textPrimary)
                    }
                    Spacer()
                    if lastWeekPaise > 0 {
                        let change = Int((weekPaise - lastWeekPaise) * 100 / lastWeekPaise)
                        Pill(text: (change >= 0 ? "▲ " : "▼ ") + "\(abs(change))% vs last week",
                             bg: change >= 0 ? Color(hex: 0xECFDF5) : Color(hex: 0xFEF2F2),
                             fg: change >= 0 ? Color(hex: 0x15803D) : Color(hex: 0xB91C1C))
                    }
                }
                WeekBars(values: week, todayIndex: min(6, max(0, Int((millisNow() - weekStart) / dayMillis))))
            }

            HStack(spacing: 10) {
                SmallFigure(label: "Paid sessions", value: "\(earnings.entries.count)")
                SmallFigure(label: "Total earned", value: rupees(paise: earnings.entries.reduce(0) { $0 + $1.paise }))
            }

            if !earnings.entries.isEmpty {
                Text("Recent sessions").font(.vt(15, .bold)).foregroundColor(.textPrimary).padding(.top, 4)
                WhiteCard(horizontal: 16, vertical: 4) {
                    ForEach(Array(earnings.entries.prefix(10).enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Rectangle().fill(Color(hex: 0xF1F1F5)).frame(height: 1) }
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.clientName.isEmpty ? "Client" : e.clientName).font(.vt(13, .semibold)).foregroundColor(.textPrimary)
                                Text("\(dateLabel(e.atMillis)) · \(e.minutes) min").font(.vt(11, .regular)).foregroundColor(slate)
                            }
                            Spacer()
                            Text("+" + rupees(paise: e.paise)).font(.vt(13, .bold)).foregroundColor(Color(hex: 0x15803D))
                        }
                        .padding(.vertical, 12)
                    }
                }
            }

            Text("Payouts").font(.vt(15, .bold)).foregroundColor(.textPrimary).padding(.top, 4)
            WhiteCard(horizontal: 16, vertical: 4) {
                if earnings.payouts.isEmpty {
                    HStack(spacing: 12) {
                        bankIcon
                        Text("No payouts yet").font(.vt(12.5, .semibold)).foregroundColor(.textPrimary)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                }
                ForEach(Array(earnings.payouts.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(Color(hex: 0xF1F1F5)).frame(height: 1) }
                    HStack(spacing: 12) {
                        bankIcon
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rupees(paise: p.paise)).font(.vt(13, .bold)).foregroundColor(.textPrimary)
                            Text("\(dateLabel(p.atMillis)) · \(p.upiId)").font(.vt(11, .regular)).foregroundColor(slate).lineLimit(1)
                        }
                        Spacer()
                        if p.status == "paid" { Pill(text: "Paid", bg: Color(hex: 0xECFDF5), fg: Color(hex: 0x15803D)) }
                        else { Pill(text: "Processing", bg: Color(hex: 0xFFF7ED), fg: Color(hex: 0xB45309)) }
                    }
                    .padding(.vertical, 12)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, safeTop + 16).padding(.bottom, 24)
        .toast($toast)
        .sheet(isPresented: $withdrawOpen) {
            WithdrawSheet(balance: balance, upiId: earnings.upiId) { toast = "Withdrawal requested" }
        }
    }

    private var bankIcon: some View {
        Image(systemName: "building.columns").font(.system(size: 16)).foregroundColor(Color(hex: 0x475569))
            .frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0xF1F5F9)))
    }
}

private struct WithdrawSheet: View {
    let balance: Int64
    let upiId: String
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var upi = ""
    @State private var sending = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("name@okbank", text: $upi)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: upi) { upi = $0.trimmingCharacters(in: .whitespaces); error = nil }
                } header: {
                    Text("UPI ID")
                } footer: {
                    Text("We’ll send it to this UPI ID within 2 working days.")
                }
                if let error = error { Text(error).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xDC2626)) }
            }
            .navigationTitle("Withdraw \(rupees(paise: balance))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(sending) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sending ? "Sending…" : "Withdraw") {
                        sending = true
                        Task {
                            let failure = await ExpertPayouts.request(upiId: upi)
                            sending = false
                            if let failure = failure { error = failure } else { onDone(); dismiss() }
                        }
                    }
                    .disabled(sending || !upi.contains("@"))
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { if !loaded { loaded = true; upi = upiId } }
    }
}

private struct WeekBars: View {
    let values: [Int]
    let todayIndex: Int

    var body: some View {
        let maxValue = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { i, d in
                let today = i == todayIndex
                VStack(spacing: 6) {
                    Spacer(minLength: 0)
                    UnevenBar()
                        .fill(today ? AnyShapeStyle(PartnerStyle.gold) : AnyShapeStyle(values[i] > 0 ? Color(hex: 0xC7BFF5) : Color(hex: 0xEEEDF4)))
                        .frame(height: max(4, 96 * CGFloat(values[i]) / CGFloat(maxValue)))
                    Text(d).font(.vt(10.5, today ? .bold : .medium)).foregroundColor(today ? .textPrimary : slate)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 120)
        .padding(.top, 16)
    }

    /// Rounder at the top (8) than the bottom (4).
    private struct UnevenBar: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            let t: CGFloat = min(8, rect.height / 2), b: CGFloat = min(4, rect.height / 2)
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + t))
            p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + t), control: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - b))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - b, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + b, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - b), control: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
            return p
        }
    }
}

private struct SmallFigure: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.vt(11, .regular)).foregroundColor(slate)
            Text(value).font(.vt(16, .bold)).foregroundColor(.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white).shadow(color: cardShadow, radius: 8, y: 4))
    }
}

// MARK: - Profile

private struct ExpertProfileTab: View {
    @ObservedObject var viewModel: HomeViewModel
    @ObservedObject private var stats = ExpertStats.shared
    let onEdit: () -> Void
    @State private var hoursOpen = false
    @State private var ratesOpen = false
    /// The Expert ID the team gave on approval (admin console → experts/{uid}.expertId).
    @State private var expertId = ""

    var body: some View {
        let me = viewModel.myExpertProfile
        let router = AppRouter.shared
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ProfilePhotoEditor(photo: me?.photo ?? "", name: me?.name ?? "", size: 62, picked: viewModel.pendingPhoto,
                                   cornerRadius: 20) { viewModel.updatePhoto($0) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(me?.name ?? "").font(.vt(16, .bold)).foregroundColor(.textPrimary).lineLimit(1)
                    Text([me?.displaySpecialty, (me?.experienceYears ?? 0) > 0 ? "\(me!.experienceYears) yrs" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.vt(11.5, .regular)).foregroundColor(slate)
                    HStack(spacing: 8) {
                        Pill(text: "★ \(me?.consultationsLabel ?? "New")", bg: Color(hex: 0xFEF3C7), fg: Color(hex: 0x92400E))
                        Pill(text: "Verified", bg: Color(hex: 0xECFDF5), fg: Color(hex: 0x15803D))
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color.white).shadow(color: cardShadow, radius: 10, y: 4))
            Text(viewModel.pendingPhoto != nil ? "Saving your photo…" : viewModel.photoError ?? (expertId.isEmpty ? "Expert ID not assigned yet" : "Expert ID \(expertId)"))
                .font(.vt(11.5, .regular)).foregroundColor(viewModel.photoError != nil ? .danger : slate)
                .task(id: me?.uid) { if let uid = me?.uid { expertId = await UserRepository().expertId(uid) } }

            SectionHeader(title: "Services & rates").padding(.top, 6)
            WhiteCard(horizontal: 16, vertical: 4) {
                ServiceRow(icon: "bubble.left", label: "Chat consultations", rate: me.map { "₹\($0.chatRate)/min" } ?? "—", divider: false) { ratesOpen = true }
                ServiceRow(icon: "video", label: "Video consultations", rate: me.map { "₹\($0.callRate)/min" } ?? "—", divider: true) { ratesOpen = true }
            }

            SectionHeader(title: "About you", action: "Edit", onAction: onEdit).padding(.top, 6)
            WhiteCard(horizontal: 16, vertical: 16) {
                Text((me?.city ?? "").isEmpty ? "City not set" : me!.city).font(.vt(12, .semibold)).foregroundColor(.textPrimary)
                Text((me?.bio ?? "").isEmpty ? "Add a short introduction so clients know how you can help." : me!.bio)
                    .font(.vt(12.5, .regular)).foregroundColor(body4A).lineSpacing(3).padding(.top, 4)
            }

            WhiteCard(horizontal: 16, vertical: 4) {
                MenuRow(label: "Edit profile details", divider: false, action: onEdit)
                MenuRow(label: "Working hours · " + (hoursLabel(me) ?? "not set"), divider: true) { hoursOpen = true }
                MenuRow(label: "Messages", divider: true) { router.push(.chats) }
                MenuRow(label: "Notifications", divider: true) { router.push(.notifications) }
            }

            Button { router.signOut() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 14))
                    Text("Log out").font(.vt(13, .semibold))
                }
                .foregroundColor(Color(hex: 0xDC2626))
                .frame(maxWidth: .infinity).frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xFECACA), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.top, safeTop + 16).padding(.bottom, 24)
        .sheet(isPresented: $hoursOpen) {
            if let me = me { WorkingHoursSheet(me: me) }
        }
        .sheet(isPresented: $ratesOpen) {
            if let me = me { RatesSheet(me: me) }
        }
    }

    private func hoursLabel(_ me: ExpertProfile?) -> String? {
        guard let me = me else { return nil }
        func label(_ v: String) -> String? {
            let parts = v.split(separator: ":")
            guard parts.count == 2 else { return nil }
            return ExpertProfile.hourLabel(Int(parts[0]) ?? 0, Int(parts[1]) ?? 0)
        }
        guard let from = label(me.availableFrom), let to = label(me.availableTo) else { return nil }
        return "\(from) – \(to)"
    }
}

private struct ServiceRow: View {
    let icon: String
    let label: String
    let rate: String
    let divider: Bool
    let action: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            if divider { Rectangle().fill(hairline).frame(height: 1) }
            Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16)).foregroundColor(.vastuPrimary)
                    .frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0xEEEAFE)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.vt(13, .semibold)).foregroundColor(.textPrimary)
                    Text(rate).font(.vt(11, .regular)).foregroundColor(slate)
                }
                Spacer(minLength: 0)
                Pill(text: "Active", bg: Color(hex: 0xECFDF5), fg: Color(hex: 0x15803D))
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Change your price")
        }
    }
}

/// The expert's prices per minute for chats and video calls (Services & rates).
private struct RatesSheet: View {
    let me: ExpertProfile
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var wallet = Wallet.shared
    @State private var chat = ""
    @State private var video = ""
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false

    private func valid(_ v: String) -> Bool { (ExpertProfile.minRate...ExpertProfile.maxRate).contains(Int(v) ?? 0) }

    var body: some View {
        let share = min(max(wallet.expertSharePercent, 0), 100)
        NavigationStack {
            Form {
                Section {
                    field("Chat", $chat, share: share)
                    field("Video call", $video, share: share)
                } footer: {
                    Text("What clients pay per minute. A \(100 - share)% platform fee is deducted from your earnings.")
                }
                if let error = error { Text(error).foregroundColor(.danger) }
            }
            .navigationTitle("Services & rates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        saving = true
                        Task {
                            do {
                                try await UserRepository().updateExpertRates(chatRatePerMin: Int(chat) ?? 0, videoRatePerMin: Int(video) ?? 0)
                                dismiss()
                            } catch {
                                self.error = "Couldn’t save. Try again."
                            }
                            saving = false
                        }
                    }
                    .disabled(saving || !valid(chat) || !valid(video))
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            chat = String(me.chatRate)
            video = String(me.callRate)
        }
    }

    private func field(_ label: String, _ value: Binding<String>, share: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                Spacer()
                Text("₹")
                TextField("0", text: Binding(get: { value.wrappedValue }, set: { v in
                    value.wrappedValue = String(v.filter(\.isNumber).drop(while: { $0 == "0" }).prefix(5))
                }))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                .accessibilityLabel("\(label) price in rupees per minute")
                Text("/min").foregroundColor(.secondary)
            }
            Text(valid(value.wrappedValue) ? "You earn \(rupees(paise: Int64((Int(value.wrappedValue) ?? 0) * share)))/min" : "Enter your price per minute")
                .font(.footnote).foregroundColor(valid(value.wrappedValue) ? Color(hex: 0x15803D) : .danger)
        }
    }
}

private struct MenuRow: View {
    let label: String
    let divider: Bool
    let action: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            if divider { Rectangle().fill(hairline).frame(height: 1) }
            Button(action: action) {
                HStack {
                    Text(label).font(.vt(13, .medium)).foregroundColor(.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundColor(Color(hex: 0x94A3B8))
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Usual working hours, so clients see "Offline · back 10 AM" instead of just "Offline".
private struct WorkingHoursSheet: View {
    let me: ExpertProfile
    @Environment(\.dismiss) private var dismiss
    @State private var from = 10
    @State private var to = 19
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    stepper("From", $from)
                    stepper("To", $to)
                } footer: {
                    Text("Clients see when you’re usually back while you’re offline (India time).")
                }
                if let error = error { Text(error).foregroundColor(.danger) }
            }
            .navigationTitle("Working hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        saving = true
                        Task {
                            do {
                                try await UserRepository().updateAvailability(from: String(format: "%02d:00", from), to: String(format: "%02d:00", to))
                                dismiss()
                            } catch {
                                self.error = "Couldn’t save. Try again."
                            }
                            saving = false
                        }
                    }
                    .disabled(saving)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            from = Int(me.availableFrom.split(separator: ":").first ?? "") ?? 10
            to = Int(me.availableTo.split(separator: ":").first ?? "") ?? 19
        }
    }

    private func stepper(_ label: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(label).foregroundColor(slate)
            Spacer()
            Button { value.wrappedValue = (value.wrappedValue + 23) % 24 } label: { Image(systemName: "minus") }.buttonStyle(.borderless)
            Text(ExpertProfile.hourLabel(value.wrappedValue, 0)).font(.vt(15, .bold)).frame(width: 72)
            Button { value.wrappedValue = (value.wrappedValue + 1) % 24 } label: { Image(systemName: "plus") }.buttonStyle(.borderless)
        }
    }
}

// MARK: - Incoming request

/// The design's "New consultation request" sheet for a client's call: a
/// countdown until the caller's phone stops ringing, Decline and Accept.
/// Accepting joins the Agora channel and opens the call once connected.
private struct RequestSheet: View {
    let call: CallRequest
    /// What this expert charges per minute for the call.
    let ratePerMin: Int

    @ObservedObject private var agora = AgoraCallManager.shared
    @ObservedObject private var wallet = Wallet.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var accepting = false
    @State private var error: String?
    @State private var accepted: CallRequest?
    @State private var now = millisNow()
    @State private var pulse = false
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let isVideo = call.type == .video
        let started = call.createdAtMillis > 0 ? call.createdAtMillis : now
        let left = min(ringSeconds, max(0, ringSeconds - Int((now - started) / 1000)))
        ZStack(alignment: .bottom) {
            Color(hex: 0x0B0920).opacity(0.6).ignoresSafeArea().onTapGesture {}
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: 0x22C55E)).frame(width: 7, height: 7).opacity(pulse ? 1 : 0.35).pulsing($pulse, duration: 0.6)
                        Text(isVideo ? "New video call request" : "New audio call request").font(.vt(11, .bold)).foregroundColor(Color(hex: 0x15803D))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color(hex: 0xECFDF5)))
                    Spacer()
                    CountdownRing(left: left)
                    Text("Auto-declines").font(.vt(11.5, .regular)).foregroundColor(slate)
                }
                HStack(spacing: 14) {
                    let tint = tintFor(call.callerName)
                    Text(initials(call.callerName)).font(.vt(18, .bold)).foregroundColor(tint.1)
                        .frame(width: 56, height: 56).background(RoundedRectangle(cornerRadius: 18).fill(tint.0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(call.callerName.isEmpty ? "A client" : call.callerName).font(.vt(17, .bold)).foregroundColor(.textPrimary)
                        Text(isVideo ? "Wants a video consultation" : "Wants an audio consultation").font(.vt(12, .regular)).foregroundColor(slate)
                    }
                }
                HStack(spacing: 6) {
                    chip(isVideo ? "Video call" : "Audio call", dark: false)
                    chip("You earn " + rupees(paise: Int64(ratePerMin * wallet.expertSharePercent)) + "/min", dark: true)
                    if !call.sharedReport.isEmpty { chip("Anayra report shared", dark: false) }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0xF7F6FC)))
                if let error = error { Text(error).font(.vt(12, .regular)).foregroundColor(.danger) }
                HStack(spacing: 10) {
                    Button(action: decline) {
                        Text("Decline").font(.vt(14, .semibold)).foregroundColor(.textPrimary)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xE4E2EE), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(accepting)
                    Button(action: accept) {
                        ZStack {
                            if accepting { ProgressView().tint(.white) } else {
                                Text("Accept").font(.vt(14, .bold)).foregroundColor(.white)
                            }
                        }
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 16)
                            .fill(LinearGradient(colors: [Color(hex: 0x22C55E), Color(hex: 0x16A34A)], startPoint: .leading, endPoint: .trailing))
                            .shadow(color: Color(hex: 0x16A34A).opacity(0.5), radius: 10, y: 4))
                    }
                    .buttonStyle(.plain)
                    .disabled(accepting)
                    .layoutPriority(1)
                }
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 24)
            .background(RoundedCornerShape(radius: 28, corners: [.topLeft, .topRight]).fill(Color.white).ignoresSafeArea(edges: .bottom))
        }
        .onReceive(ticker) { _ in now = millisNow() }
        // While this sheet is up it rings itself, so the push banner doesn't ring as well.
        .onAppear { IncomingCallAlerts.inAppRingerVisible = true; updateRinging() }
        .onDisappear {
            IncomingCallAlerts.inAppRingerVisible = false
            IncomingCallAlerts.stopRinging()
        }
        .onChange(of: scenePhase) { phase in
            IncomingCallAlerts.inAppRingerVisible = phase == .active
            updateRinging()
        }
        .onChange(of: accepting) { _ in updateRinging() }
        .onChange(of: agora.connectionState) { state in
            guard state == .joined, let c = accepted else { return }
            accepted = nil
            AppRouter.shared.push(.liveInCall(channelName: c.channelName, peerName: c.callerName, callType: c.type))
        }
    }

    private func updateRinging() {
        if !accepting && scenePhase == .active {
            IncomingCallAlerts.clearNotification(callId: call.callId)
            IncomingCallAlerts.startRinging()
        } else {
            IncomingCallAlerts.stopRinging()
        }
    }

    private func decline() {
        Task { try? await CallSignalingRepository().updateStatus(callId: call.callId, status: .declined) }
    }

    private func accept() {
        accepting = true
        error = nil
        Task {
            do {
                try await CallSignalingRepository().updateStatus(callId: call.callId, status: .accepted)
            } catch {
                self.error = error.localizedDescription
                accepting = false
                return
            }
            await CallPermissions.request(video: call.type == .video)
            do {
                let token = try await TokenRepository().fetchOrCreateExpertToken(expertUid: call.calleeUid, channelName: call.channelName)
                accepted = call
                ExpertActiveCall.call = call
                AgoraCallManager.shared.joinChannel(channelName: call.channelName, token: token, isVideoCall: call.type == .video)
            } catch {
                self.error = error.localizedDescription.isEmpty ? "Couldn't fetch a call token. Is the Cloud Function deployed?" : error.localizedDescription
                accepting = false
            }
        }
    }

    private func chip(_ text: String, dark: Bool) -> some View {
        Text(text).font(.vt(11, dark ? .semibold : .medium)).foregroundColor(dark ? .partnerGold : Color(hex: 0x334155))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(dark ? Color(hex: 0x14103A) : .white))
            .overlay(Capsule().stroke(dark ? Color.clear : Color(hex: 0xE7E5F0), lineWidth: 1))
    }
}

private struct CountdownRing: View {
    let left: Int
    var body: some View {
        ZStack {
            Circle().stroke(Color(hex: 0xE2E8F0), lineWidth: 3)
            Circle().trim(from: 0, to: CGFloat(left) / CGFloat(ringSeconds))
                .stroke(left <= 10 ? Color(hex: 0xEF4444) : Color(hex: 0x22C55E), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(left)").font(.vt(9.5, .bold)).foregroundColor(.textPrimary)
        }
        .frame(width: 26, height: 26)
    }
}

// MARK: - Shared bits

private struct BottomNav: View {
    @Binding var selected: ExpertTab
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(hex: 0xEEEDF4)).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(ExpertTab.allCases, id: \.self) { t in
                    let on = t == selected
                    Button { selected = t } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.icon).font(.system(size: 19))
                            Text(t.label).font(.vt(10.5, on ? .bold : .medium))
                        }
                        .foregroundColor(on ? .vastuPrimary : slate)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.label)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
        .background(Color.white.ignoresSafeArea(edges: .bottom))
    }
}

private struct ExpertBadgeAvatar: View {
    let me: ExpertProfile?
    let size: CGFloat
    let radius: CGFloat
    let fontSize: CGFloat
    var body: some View {
        if let photo = me?.photo, !photo.isEmpty {
            ProfileAvatar(photo: photo, name: me?.name ?? "", size: size, cornerRadius: radius)
        } else {
            Text(initials(me?.name ?? "")).font(.vt(fontSize, .bold)).foregroundColor(.textPrimary)
                .frame(width: size, height: size).background(RoundedRectangle(cornerRadius: radius).fill(PartnerStyle.gold))
        }
    }
}

private struct HeroIconButton: View {
    let icon: String
    let label: String
    let badge: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 13).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.16), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if badge {
                        Circle().fill(Color(hex: 0xF87171)).frame(width: 5, height: 5).padding(1.5)
                            .background(Circle().fill(Color(hex: 0x1E1650))).padding(.top, 9).padding(.trailing, 10)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct WhiteCard<Content: View>: View {
    let horizontal: CGFloat
    let vertical: CGFloat
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, horizontal).padding(.vertical, vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.white).shadow(color: cardShadow, radius: 10, y: 4))
    }
}

private struct SectionHeader: View {
    let title: String
    var action: String?
    var trailing: String?
    var onAction: () -> Void = {}
    var body: some View {
        HStack {
            Text(title).font(.vt(15, .bold)).foregroundColor(.textPrimary)
            Spacer()
            if let action = action { Button(action, action: onAction).font(.vt(12, .semibold)).foregroundColor(.vastuPrimary) }
            if let trailing = trailing { Text(trailing).font(.vt(11.5, .regular)).foregroundColor(slate) }
        }
        .padding(.top, 4)
    }
}

private struct Segmented: View {
    let labels: [String]
    @Binding var selected: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                let on = i == selected
                Button { selected = i } label: {
                    Text(label).font(.vt(12.5, .semibold)).foregroundColor(on ? .textPrimary : slate)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 11).fill(on ? Color.white : .clear)
                            .shadow(color: on ? .black.opacity(0.08) : .clear, radius: 2, y: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xECEAF4)))
    }
}

private struct Pill: View {
    let text: String
    let bg: Color
    let fg: Color
    var body: some View {
        Text(text).font(.vt(11, .bold)).foregroundColor(fg).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(bg))
    }
}

private struct EmptyLine: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.vt(12, .regular)).foregroundColor(slate).lineSpacing(3).padding(.vertical, 14)
    }
}

private let tints: [(Color, Color)] = [
    (Color(hex: 0xEEEAFE), Color(hex: 0x5B4BD6)), (Color(hex: 0xFEF3C7), Color(hex: 0xB45309)),
    (Color(hex: 0xFCE7F3), Color(hex: 0xBE185D)), (Color(hex: 0xDCFCE7), Color(hex: 0x15803D)),
    (Color(hex: 0xE0F2FE), Color(hex: 0x0369A1)), (Color(hex: 0xFFEDD5), Color(hex: 0xC2410C))
]

/// A stable tint per name (not String.hashValue, which changes between launches).
private func tintFor(_ name: String) -> (Color, Color) {
    let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    return tints[sum % tints.count]
}

private func greeting() -> String {
    switch Calendar.current.component(.hour, from: Date()) {
    case 5...11: return "Good morning"
    case 12...16: return "Good afternoon"
    default: return "Good evening"
    }
}

private let dayMillis: Int64 = 24 * 60 * 60 * 1000

private func startOfDay(_ millis: Int64) -> Int64 {
    Int64(Calendar.current.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(millis) / 1000)).timeIntervalSince1970 * 1000)
}

private func isToday(_ millis: Int64) -> Bool { startOfDay(millis) == startOfDay(millisNow()) }

/// Monday 00:00 of this week.
private func startOfWeek() -> Int64 {
    let today = startOfDay(millisNow())
    let weekday = Calendar.current.component(.weekday, from: Date()) // Sun 1 … Sat 7
    let back = (weekday + 5) % 7 // Mon → 0 … Sun → 6
    return today - Int64(back) * dayMillis
}

private func durationLabel(_ seconds: Int) -> String { seconds < 60 ? "\(seconds)s" : "\((seconds + 30) / 60) min" }

private func dateLabel(_ millis: Int64) -> String {
    let today = startOfDay(millisNow())
    let day = startOfDay(millis)
    if day == today { return "Today" }
    if day == today - dayMillis { return "Yesterday" }
    let f = DateFormatter()
    f.dateFormat = "d MMM"
    f.locale = Locale(identifier: "en_IN")
    return f.string(from: Date(timeIntervalSince1970: TimeInterval(millis) / 1000))
}
