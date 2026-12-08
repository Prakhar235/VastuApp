import Combine
import FirebaseAuth
import UIKit

/// Keeps the text chat with Ananya on the phone, so it's still there next
/// time and she picks up where she left off. Saves three things in the
/// app's private storage (Application Support/agent_chat/<uid>/):
///  - the chat as shown: every message, its images as JPEGs;
///  - the conversation as the model sees it (VastuAgent.exportHistory),
///    which includes her marks, so follow-up questions have the context;
///  - the last photo or video frames she can still mark up.
///
/// The call with her saves into the same chat, so what was said on a
/// call is there in the chat afterwards (and the other way round).
///
/// Writes from every instance happen in order on one background queue.
final class AgentChatStore {
    struct Saved {
        let messages: [AgentChatMessage]
        let history: String
        let markable: [UIImage]
    }

    private let dir: URL
    private let chatFile: URL
    private var io: DispatchQueue { Self.io }

    private static let io = DispatchQueue(label: "AgentChatStore")
    /// Sends (on the main queue) once each save from a call is on disk.
    static let callSaves = PassthroughSubject<Void, Never>()

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // One chat per account, so signing in with another account on this phone doesn't show the last one's.
        let uid = Auth.auth().currentUser?.uid ?? "signed_out"
        dir = support.appendingPathComponent("agent_chat", isDirectory: true).appendingPathComponent(uid, isDirectory: true)
        chatFile = dir.appendingPathComponent("chat.json")
    }

    /// The saved chat, or nil if there isn't one (or it can't be read). Call off the main thread.
    func load() -> Saved? {
        io.sync {
            guard let data = try? Data(contentsOf: chatFile),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = json["messages"] as? [[String: Any]] else { return nil }
            let messages = list.map { m -> AgentChatMessage in
                let imageName = m["image"] as? String ?? ""
                return AgentChatMessage(
                    id: Int(int64(m["id"])),
                    text: m["text"] as? String ?? "",
                    sender: m["sender"] as? String == "USER" ? .user : .agent,
                    image: imageName.isEmpty ? nil : UIImage(contentsOfFile: dir.appendingPathComponent(imageName).path),
                    hasReport: m["report"] as? Bool ?? false,
                    time: int64(m["time"]),
                    sources: (m["sources"] as? [String] ?? []).filter { !$0.isEmpty },
                    links: (m["links"] as? [[String: Any]] ?? []).compactMap { l in
                        guard let url = l["url"] as? String, !url.isEmpty else { return nil }
                        return WebLink(title: l["title"] as? String ?? url, url: url)
                    },
                    question: m["question"] as? String ?? ""
                )
            }
            let markable = (0..<Int(int64(json["markableCount"]))).compactMap {
                UIImage(contentsOfFile: dir.appendingPathComponent(markableName($0)).path)
            }
            return Saved(messages: messages, history: json["history"] as? String ?? "[]", markable: markable)
        }
    }

    /// Saves the chat and the model's history. Images already on disk aren't
    /// written again. `fromCall` tells an open chat screen to reload it.
    func save(messages: [AgentChatMessage], history: String, markableCount: Int, fromCall: Bool = false) {
        io.async { [dir, chatFile] in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let list: [[String: Any]] = messages.map { m in
                var imageName = ""
                if let image = m.image {
                    imageName = "msg_\(m.id).jpg"
                    let file = dir.appendingPathComponent(imageName)
                    if !FileManager.default.fileExists(atPath: file.path) {
                        try? image.jpegData(compressionQuality: 0.85)?.write(to: file)
                    }
                }
                return ["id": m.id, "text": m.text, "sender": m.sender == .user ? "USER" : "AGENT",
                        "image": imageName, "report": m.hasReport, "time": m.time, "sources": m.sources,
                        "question": m.question, "links": m.links.map { ["title": $0.title, "url": $0.url] }]
            }
            let json: [String: Any] = ["messages": list, "history": history, "markableCount": markableCount]
            // Written atomically, so a crash mid-write can't corrupt the saved chat.
            if let data = try? JSONSerialization.data(withJSONObject: json) {
                try? data.write(to: chatFile, options: .atomic)
            }
            if fromCall { DispatchQueue.main.async { Self.callSaves.send() } }
        }
    }

    /// Saves the photo or video frames her marks go on (replacing the previous ones).
    func saveMarkable(_ images: [UIImage]) {
        io.async { [dir] in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let old = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            old.filter { $0.hasPrefix("markable_") }.forEach { try? FileManager.default.removeItem(at: dir.appendingPathComponent($0)) }
            for (i, image) in images.enumerated() {
                try? image.jpegData(compressionQuality: 0.9)?.write(to: dir.appendingPathComponent(self.markableName(i)))
            }
        }
    }

    /// Saves a room scan's full report (photos, directions and the read) for the message `messageId`.
    func saveReport(messageId: Int, walls: [WallPhoto], analysis: RoomAnalysis) {
        io.async { [dir] in
            let reportDir = dir.appendingPathComponent(self.reportName(messageId), isDirectory: true)
            try? FileManager.default.createDirectory(at: reportDir, withIntermediateDirectories: true)
            var wallList: [[String: Any]] = []
            for (i, wall) in walls.enumerated() {
                try? wall.image.jpegData(compressionQuality: 0.9)?.write(to: reportDir.appendingPathComponent("wall_\(i).jpg"))
                if let facing = wall.facing {
                    wallList.append(["degrees": facing.degrees, "source": facing.source.rawValue])
                } else {
                    wallList.append([:])
                }
            }
            let json: [String: Any] = ["walls": wallList, "analysis": analysis.toJson()]
            if let data = try? JSONSerialization.data(withJSONObject: json) {
                try? data.write(to: reportDir.appendingPathComponent("report.json"), options: .atomic)
            }
        }
    }

    /// The room report saved for `messageId`, or nil. Call off the main thread.
    func loadReport(messageId: Int) -> RoomScanHandoff.Scan? {
        io.sync {
            let reportDir = dir.appendingPathComponent(reportName(messageId), isDirectory: true)
            guard let data = try? Data(contentsOf: reportDir.appendingPathComponent("report.json")),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let wallList = json["walls"] as? [[String: Any]],
                  let analysisJson = json["analysis"] as? String else { return nil }
            var walls: [WallPhoto] = []
            for (i, w) in wallList.enumerated() {
                guard let image = UIImage(contentsOfFile: reportDir.appendingPathComponent("wall_\(i).jpg").path) else { return nil }
                let source = PhotoFacing.Source(rawValue: w["source"] as? String ?? "") ?? .caller
                let facing = (w["degrees"] as? NSNumber).map { PhotoFacing(degrees: $0.doubleValue, source: source) }
                walls.append(WallPhoto(image: image, facing: facing))
            }
            guard let analysis = try? RoomAnalysis.parse(analysisJson, photoCount: walls.count) else { return nil }
            return RoomScanHandoff.Scan(walls: walls, analysis: analysis)
        }
    }

    /// What "Share my Anayra report" sends to an expert: the latest home scan
    /// if there is one, else the last few chat turns. nil if there's nothing yet.
    /// Call off the main thread.
    func sharedSummary() -> String? {
        let fm = FileManager.default
        let reports = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("report_") }
            .compactMap { name -> (Int, String)? in Int(name.dropFirst(7)).map { ($0, name) } }
        if let latest = reports.max(by: { $0.0 < $1.0 }) {
            let reportDir = dir.appendingPathComponent(latest.1, isDirectory: true)
            if let data = try? Data(contentsOf: reportDir.appendingPathComponent("report.json")),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let walls = json["walls"] as? [Any],
               let analysisJson = json["analysis"] as? String,
               let analysis = try? RoomAnalysis.parse(analysisJson, photoCount: walls.count) {
                return "Anayra home scan\n" + analysis.asText()
            }
        }
        let messages = (load()?.messages ?? []).filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.text.hasPrefix("…")
        }
        guard messages.count >= 2 else { return nil }
        return "Recent chat with Anayra\n" + messages.suffix(6).map {
            ($0.sender == .user ? "Client: " : "Anayra: ") + String($0.text.replacingOccurrences(of: "**", with: "").prefix(400))
        }.joined(separator: "\n")
    }

    /// Deletes the saved chat, for a fresh start.
    func clear() {
        io.async { [dir] in try? FileManager.default.removeItem(at: dir) }
    }

    private func markableName(_ i: Int) -> String { "markable_\(i).jpg" }
    private func reportName(_ messageId: Int) -> String { "report_\(messageId)" }
}
