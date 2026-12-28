import Foundation

/// Data-only progress receipts. Support is per linked folder, never inferred from installed programs.
enum SignalKind:String,CaseIterable,Codable,Sendable,Identifiable {
    case codex,claude,render,generation,build
    var id:String {rawValue}
    var isChat:Bool {self == .codex || self == .claude}
    func name(_ lang:Language)->String {
        switch self {
        case .codex:"Codex"
        case .claude:"Claude Code"
        case .render:lang == .ru ? "Рендер":"Rendering"
        case .generation:lang == .ru ? "Локальная генерация":"Local generation"
        case .build:lang == .ru ? "Сборка":"Build"
        }
    }
    var symbol:String {
        switch self {
        case .codex:"chevron.left.forwardslash.chevron.right"
        case .claude:"terminal"
        case .render:"film"
        case .generation:"photo.on.rectangle"
        case .build:"hammer"
        }
    }
}

struct ProcessSignal:Codable,Equatable,Sendable,Identifiable {
    let source:SignalKind
    let key:String
    let state:AIState
    let started,updated:Int64 // milliseconds since 1970
    var label:String?
    var done,total:Int?
    var id:String {"ysk7-\(source.rawValue)-\(key)"}
    var stamp:Double {Double(updated)/1000}
    var chatID:String? {source == .codex ? "codex-"+key:nil}
    func valid(_ now:Double)->Bool {
        guard key.utf8.count==24,key.utf8.allSatisfy({(48...57).contains($0) || (97...102).contains($0)}),
              started>0,started<=updated,stamp<=now+120,stamp<4_102_444_800 else {return false}
        if source.isChat {
            return label==nil && done==nil && total==nil && [.running,.waiting,.review,.failed,.cancelled].contains(state)
        }
        if let label {
            guard !label.isEmpty,label==CleanInput.title(label,max:48),label.unicodeScalars.count<=48,
                  label.unicodeScalars.allSatisfy({CharacterSet.alphanumerics.contains($0) || " ._-()–—".unicodeScalars.contains($0)}) else {return false}
        }
        if let total,let done {
            return (1...1_000_000_000).contains(total) && (0...total).contains(done) && (state != .complete || done==total)
        }
        return done==nil && total==nil
    }
    func job(_ lang:Language)->AIJob {
        let ru=lang == .ru
        let name=source.name(lang)
        let project=label ?? name
        let title=label ?? name+" · "+String(key.prefix(5))
        let detail:String
        var percent:Int? = state == .complete ? 100:nil
        if let done,let total,total>0 {
            let count=String(done)+(ru ? " из ":" of ")+String(total)
            if state == .review {
                detail=count+(ru ? " · проверьте результат":" · check the output")
            } else {
                detail=count+(source == .render ? (ru ? " кадров":" frames"):(ru ? " шагов":" steps"))
            }
            if state != .complete {percent=min(99,done*100/total)}
        } else if source.isChat && state == .review {
            detail=ru ? "Ответ получен. Проверьте результат.":"Reply received. Check the result."
        } else if source.isChat && state == .waiting {
            detail=ru ? "Решение нужно принять в самом редакторе.":"Respond in the original app."
        } else {
            detail=ru ? "Состояние сообщил локальный источник":"Reported by a local source"
        }
        return AIJob(id:id,agent:name,project:project,title:title,detail:detail,state:state,updated:stamp,
                     progress:percent,threadKey:chatID)
    }
}

struct SignalFile:Codable,Sendable {
    let version:Int
    let events:[ProcessSignal]
    static let name="activity.json"
    static let limit=65_536
    static let lifetime:Double=86_400
    static func decode(_ data:Data,now:Double)->[ProcessSignal]? {
        guard !data.isEmpty,data.count<=limit,data.last==10,
              let file=try? JSONDecoder().decode(Self.self,from:data),
              file.version==1,file.events.count<=64,Set(file.events.map(\.id)).count==file.events.count,
              file.events.allSatisfy({$0.valid(now)}) else {return nil}
        // Canonical data excludes duplicate keys, unknown fields, links and session text.
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        guard let canonical=try? encoder.encode(file),canonical==data.dropLast() else {return nil}
        return file.events.filter{now-$0.stamp<lifetime}
    }
    static func read(_ folder:URL,kinds:Set<SignalKind>)->[ProcessSignal]? {
        guard !kinds.isEmpty else {return []}
        let path=folder.appendingPathComponent(name)
        guard let dir=LocalNode.at(folder),dir.folder,dir.owner==getuid(),dir.mode & 0o7777 == 0o700,
              let item=LocalNode.at(path),item.mode & 0o7777 == 0o600,item.volume==dir.volume,
              let data=AIFile.bytes(folder,name:name,limit:limit),LocalNode.at(path)==item,
              let events=decode(data,now:Date().timeIntervalSince1970) else {return nil}
        return events.filter{kinds.contains($0.source)}
    }
    static func extra(_ events:[ProcessSignal],manual:[AIJob],feed:CodexFeed?,now:Double,lang:Language)->[AIJob] {
        let ids=Set(manual.map(\.id))
        let live=feed?.isLive(now)==true ? feed?.chats ?? []:[]
        return events.compactMap{event in
            guard now-event.stamp<lifetime,!ids.contains(event.id) else {return nil}
            if let id=event.chatID {
                guard !ids.contains(id),
                      !manual.contains(where:{$0.threadKey==id && $0.updated>=Double(event.started)/1000}),
                      !live.contains(where:{$0.id==id && ($0.started>event.stamp ||
                          ($0.state != .running && $0.updated>event.stamp && event.state == .running))}) else {return nil}
            }
            let job=event.job(lang)
            return job.valid ? job:nil
        }
    }
}
