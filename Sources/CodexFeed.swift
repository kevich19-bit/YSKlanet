import Foundation

// A Codex turn ending means a reply was recorded, not that the requested work is done.
enum ChatPhase: String, Codable, Sendable {
    case running, answered, cancelled, failed, unknown

    func label(_ lang: Language) -> String {
        let copy: (String,String) = switch self {
        case .running: ("В работе","Running")
        case .answered: ("Ответ получен","Answered")
        case .cancelled: ("Остановлено","Interrupted")
        case .failed: ("Ошибка","Error")
        case .unknown: ("Нет данных","Unknown")
        }
        return lang == .ru ? copy.0 : copy.1
    }
}

struct CodexChat: Identifiable, Codable, Equatable, Sendable {
    let id, title, project: String
    let state: ChatPhase
    let started, updated: Double

    var valid: Bool {
        id.count == 30 && id.hasPrefix("codex-") && id.dropFirst(6).allSatisfy { $0.isASCII && $0.isHexDigit }
        && !title.isEmpty && title == CleanInput.title(title,max:130)
        && !project.isEmpty && project == CleanInput.title(project,max:85)
        && updated > 0 && updated < 4_102_444_800 && started >= 0 && started <= updated
        && (state != .running || started > 0)
    }

    func job() -> AIJob {
        AIJob(id:id,agent:"Codex",project:project,title:title,detail:project,state:.running,updated:updated)
    }
}

struct CodexFeed: Codable, Sendable {
    let version: Int
    let checked: Double
    let live: Bool
    let chats: [CodexChat]

    static func read(_ folder: URL) -> Self? {
        guard let data = AIFile.bytes(folder, name:"codex.json", limit:4_194_304),
              let feed = try? JSONDecoder().decode(Self.self,from:data),
              feed.version == 1, feed.chats.count <= 4000, feed.checked > 0,
              feed.checked < 4_102_444_800, feed.chats.allSatisfy(\.valid),
              Set(feed.chats.map(\.id)).count == feed.chats.count else { return nil }
        return feed
    }

    func isLive(_ now: Double) -> Bool { live && (-5..<90).contains(now-checked) }

    func merged(with tasks: [AIJob], now: Double) -> [AIJob] {
        guard isLive(now) else { return tasks }
        var times: [String:Double] = [:]
        let ids = Set(tasks.map(\.id))
        for job in tasks {
            if let key = job.threadKey { times[key] = max(times[key] ?? 0,job.updated) }
        }
        var result = tasks
        for chat in chats where chat.state == .running && !ids.contains(chat.id) {
            // A detailed card from this turn supersedes the generic one. A new turn can surface again.
            if let time = times[chat.id], time >= chat.started { continue }
            if now-chat.updated < 3600 { result.append(chat.job()) }
        }
        return result.sorted { $0.updated == $1.updated ? $0.id < $1.id : $0.updated > $1.updated }
    }
}
