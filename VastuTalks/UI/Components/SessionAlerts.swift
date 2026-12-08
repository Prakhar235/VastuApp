import FirebaseFirestore
import SwiftUI

/// "mm:ss" or "h:mm:ss".
func sessionDuration(_ seconds: Int) -> String {
    seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        : String(format: "%02d:%02d", seconds / 60, seconds % 60)
}

/// The design's orange "Low Balance Warning" card, floated near the top of a session.
struct LowBalanceBanner: View {
    let text: String
    let onAddCredits: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10.5) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 15)).foregroundColor(.white)
                .frame(width: 35, height: 35).background(Circle().fill(Color.white.opacity(0.2)))
            VStack(alignment: .leading, spacing: 0) {
                Text("Low Balance Warning").font(.vt(12.25, .bold)).foregroundColor(.white)
                Text(text).font(.vt(12, .regular)).foregroundColor(.white.opacity(0.9)).padding(.top, 3.5).padding(.bottom, 10.5)
                Button(action: onAddCredits) {
                    Text("Add Credits").font(.vt(12, .bold)).foregroundColor(Color(hex: 0xEA580C))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundColor(.white.opacity(0.8))
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(LinearGradient(colors: [Color(hex: 0xF97316), Color(hex: 0xEF4444)], startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white, lineWidth: 2))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .padding(.horizontal, 17.5)
    }
}

/// The design's "Session Disconnected" / "Call Disconnected" card: why it
/// ended, how long it lasted and what it cost, then Go Back.
struct SessionEndedDialog: View {
    let call: Bool
    let durationSeconds: Int
    let cost: Int
    let onBack: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture(perform: onBack)
            VStack(spacing: 0) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 32)).foregroundColor(Color(hex: 0xF56565))
                    .frame(width: 70, height: 70).background(Circle().fill(Color(hex: 0xFEE2E2)))
                Text(call ? "Call Disconnected" : "Session Disconnected").font(.vt(17.5, .bold)).foregroundColor(.textPrimary).padding(.top, 14)
                Text(call ? "Your call has been disconnected due to insufficient balance. Please add credits to make another call."
                     : "Your session has been disconnected due to insufficient balance. Please add credits to continue.")
                    .font(.vt(12.25, .regular)).foregroundColor(Color(hex: 0x5B6475)).multilineTextAlignment(.center)
                    .padding(.top, 7).padding(.bottom, 21)
                VStack(spacing: 3.5) {
                    Text(call ? "Call Duration" : "Session Duration").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
                    Text(sessionDuration(durationSeconds)).font(.vt(15.75, .bold)).foregroundColor(.textPrimary)
                    Text("Total Cost").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475)).padding(.top, 7)
                    Text("₹\(cost)").font(.vt(17.5, .bold)).foregroundColor(.vastuPrimary)
                }
                .frame(maxWidth: .infinity).padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF9FAFB)))
                Button(action: onBack) {
                    Text("Go Back").font(.vt(14, .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                        .background(RoundedRectangle(cornerRadius: 14)
                            .fill(LinearGradient(colors: [.vastuPrimary, .vastuIndigo], startPoint: .leading, endPoint: .trailing)))
                }
                .buttonStyle(.plain)
                .padding(.top, 21)
            }
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 21).fill(Color.white))
            .padding(24)
        }
    }
}

/// A finished session with an expert, waiting for the caller to rate it.
struct RatingRequest: Equatable {
    let sessionId: String
    let expertName: String
    let video: Bool
    let durationSeconds: Int
    let cost: Int
    /// The call request, whose "remedies" the expert fills in when they finish.
    let callId: String
}

/// Expert side: a call just ended, waiting for the "Session complete" summary.
struct ExpertSummaryRequest: Equatable {
    let callId: String
    let clientName: String
    let durationSeconds: Int
    let earnedPaise: Int64
}

/// Sheets that outlive the call screen: set when a paid call ends, shown by RootView over whatever comes next.
@MainActor
final class SessionSheets: ObservableObject {
    static let shared = SessionSheets()
    @Published var rating: RatingRequest?
    @Published var expertSummary: ExpertSummaryRequest?
}

/// The design's "How was your session with …?" sheet: stars, the expert's
/// summary (remedies) once they send it, Submit rating or Skip. The rating
/// goes to the rateSession Cloud Function, which only accepts it for a
/// session the user was billed for.
struct SessionRatingSheet: View {
    let request: RatingRequest
    let onClose: () -> Void

    @State private var stars = 0
    @State private var hint: String?
    @State private var remedies: [String] = []
    @State private var registration: ListenerRegistration?

    var body: some View {
        let first: String = {
            let n = request.expertName.hasPrefix("Dr. ") ? String(request.expertName.dropFirst(4)) : request.expertName
            return n.split(separator: " ").first.map(String.init) ?? n
        }()
        DesignSheet(onDismiss: onClose) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("How was your session with \(first)?").font(.vt(18, .bold)).foregroundColor(.textPrimary)
                    Text((request.video ? "Video call" : "Chat") + " · " + sessionDuration(request.durationSeconds) + " · ₹\(request.cost)")
                        .font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x5B6475))
                }
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { n in
                        Button { stars = n; hint = nil } label: {
                            Image(systemName: n <= stars ? "star.fill" : "star").font(.system(size: 32))
                                .foregroundColor(n <= stars ? Color(hex: 0xFBBF24) : Color(hex: 0xCBD5E0))
                                .frame(width: 52, height: 52)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(n) star" + (n > 1 ? "s" : ""))
                    }
                }
                .frame(maxWidth: .infinity)
                if !remedies.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Summary · saved to your History").font(.vt(13, .bold)).foregroundColor(.textPrimary)
                        ForEach(remedies, id: \.self) { Text("•  \($0)").font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x334155)) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cardBorder, lineWidth: 1))
                }
                if let hint = hint {
                    Text(hint).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xDC2626)).frame(maxWidth: .infinity)
                }
                Button {
                    guard stars > 0 else { hint = "Tap a star to rate"; return }
                    let chosen = stars
                    let sessionId = request.sessionId
                    onClose()
                    Task { _ = await SessionRatings.rate(sessionId: sessionId, stars: chosen, comment: "") }
                } label: {
                    Text("Submit rating").font(.vt(14, .semibold)).foregroundColor(stars > 0 ? .white : Color(hex: 0x5B6475))
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14).fill(stars > 0 ? Color.vastuPrimary : Color.cardBorder))
                }
                .buttonStyle(.plain)
                Button("Skip", action: onClose).font(.vt(13, .semibold)).foregroundColor(Color(hex: 0x5B6475))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .padding(.top, 12).padding(.bottom, 16)
        }
        .onAppear {
            guard registration == nil, !request.callId.isEmpty else { return }
            registration = Firestore.firestore().collection("callRequests").document(request.callId).addSnapshotListener { snap, _ in
                remedies = snap?.data()?["remedies"] as? [String] ?? []
            }
        }
        .onDisappear { registration?.remove(); registration = nil }
    }
}

/// The design's "Session complete" sheet for the expert: duration, what
/// they earned, and remedy notes for the client. The notes (one per line)
/// go on the call request as "remedies", which the client's rating sheet
/// shows as the session summary.
struct ExpertSummarySheet: View {
    let request: ExpertSummaryRequest
    let onClose: () -> Void
    @State private var note = ""

    var body: some View {
        let first = request.clientName.split(separator: " ").first.map(String.init) ?? "your client"
        let ready = !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        DesignSheet(onDismiss: onClose) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.system(size: 18, weight: .bold)).foregroundColor(Color(hex: 0x15803D))
                        .frame(width: 44, height: 44).background(Circle().fill(Color(hex: 0xECFDF5)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Session complete").font(.vt(18, .bold)).foregroundColor(.textPrimary)
                        Text("with \(request.clientName.isEmpty ? "a client" : request.clientName)").font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x5B6475))
                    }
                }
                HStack(spacing: 10) {
                    tile("Duration", sessionDuration(request.durationSeconds), .textPrimary)
                    tile("You earned", rupees(paise: request.earnedPaise), Color(hex: 0x15803D))
                }
                Text("Remedy notes for \(first)").font(.vt(12.5, .semibold)).foregroundColor(.textPrimary)
                ZStack(alignment: .topLeading) {
                    if note.isEmpty {
                        Text("e.g. Brass pyramid near the SW door, cream door colour, keep NE clutter-free.")
                            .font(.vt(13, .regular)).foregroundColor(Color(hex: 0x94A3B8))
                    }
                    TextField("", text: Binding(get: { note }, set: { note = String($0.prefix(1500)) }), axis: .vertical)
                        .lineLimit(3...6).font(.vt(13, .regular)).foregroundColor(.textPrimary).tint(.vastuPrimary)
                }
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFAFAFC)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xCBD5E1), lineWidth: 1))
                Button {
                    let remedies = Array(note.split(whereSeparator: { $0 == "\n" || $0 == "," })
                        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•")) }
                        .filter { !$0.isEmpty }.prefix(12))
                    let callId = request.callId
                    onClose()
                    if !callId.isEmpty {
                        Firestore.firestore().collection("callRequests").document(callId).updateData(["remedies": remedies])
                    }
                } label: {
                    Text("Send summary & finish").font(.vt(14, .semibold)).foregroundColor(ready ? .white : Color(hex: 0x5B6475))
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14).fill(ready ? Color.vastuPrimary : Color.cardBorder))
                }
                .buttonStyle(.plain)
                .disabled(!ready)
                Button("Skip for now", action: onClose).font(.vt(13, .semibold)).foregroundColor(Color(hex: 0x5B6475))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .padding(.top, 12).padding(.bottom, 16)
        }
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
            Text(value).font(.vt(17, .bold)).foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7F7FB)))
    }
}

/// The client's Anayra report / home scan, as they shared it before the call.
struct SharedReportSheet: View {
    let clientName: String
    let report: String
    let onDismiss: () -> Void

    var body: some View {
        DesignSheet(onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(clientName.isEmpty ? "Client" : clientName)’s Anayra report").font(.vt(18, .bold)).foregroundColor(.textPrimary)
                Text("Shared by the client before the call").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
                ScrollView {
                    Text(report.replacingOccurrences(of: "**", with: "")).font(.vt(13, .regular)).foregroundColor(Color(hex: 0x334155))
                        .lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7F7FB)))
                }
                .frame(maxHeight: 440)
            }
            .padding(.top, 12).padding(.bottom, 16)
        }
    }
}
