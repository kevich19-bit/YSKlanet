import Foundation

// The project book is independent of the window, the file system and AppKit.
enum MacTool: String, Codable, CaseIterable, Sendable {
    case calculator, calendar, monitor, settings, notes, reminders, freeform, quicktime, preview, textedit
    case mail, clock, shortcuts, photos, safari, chrome, chatgpt, telegram
    case finalCut,resolve,premiere,figma
    static let editors:[MacTool]=[.finalCut,.resolve,.premiere,.figma]
    static let base: [MacTool] = [.calculator,.calendar,.monitor,.settings]
}

enum ProjectKind: String, CaseIterable {
    case empty, video, development, design, research
    func name(_ lang: Language) -> String {
        switch self {
        case .empty: lang == .ru ? "Чистый лист" : "Blank"
        case .video: lang == .ru ? "Ролик" : "Video"
        case .development: lang == .ru ? "Разработка" : "Development"
        case .design: lang == .ru ? "Дизайн" : "Design"
        case .research: lang == .ru ? "Исследование" : "Research"
        }
    }
    func steps(_ lang: Language) -> [String] {
        switch self {
        case .empty: []
        case .video: lang == .ru
            ? ["Собрать референсы", "Написать сценарий", "Смонтировать черновик", "Проверить титры и звук", "Подготовить финал"]
            : ["Gather references", "Write the script", "Edit the first cut", "Check audio and captions", "Prepare the master"]
        case .development: lang == .ru
            ? ["Описать задачу", "Собрать прототип", "Проверить граничные случаи", "Прогнать тесты", "Подготовить релиз"]
            : ["Define the scope", "Build the prototype", "Check edge cases", "Run tests", "Prepare release"]
        case .design: lang == .ru
            ? ["Уточнить бриф", "Собрать примеры", "Нарисовать макет", "Проверить доступность", "Передать исходники"]
            : ["Clarify brief", "Gather references", "Sketch layout", "Review accessibility", "Hand off files"]
        case .research: lang == .ru
            ? ["Сформулировать вопрос", "Найти первоисточники", "Сопоставить результаты", "Записать выводы"]
            : ["Frame the question", "Find primary sources", "Cross-check results", "Write conclusions"]
        }
    }
}

enum TagColor: Int, Codable, CaseIterable {
    case orange = 0xff8b46, ice = 0x7dbaff, teal = 0x6ad9c4, gold = 0xf3cb74, rose = 0xf08d99, lilac = 0xb9a7ff
}
struct WorkStep: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var done = false
    var due:PlanDay?
}

enum CleanInput {
    static func title(_ text: String, max: Int = 80) -> String {
        let cleaned = text.unicodeScalars.filter {
            $0.properties.generalCategory != .control && $0.properties.generalCategory != .format &&
            $0.properties.generalCategory != .lineSeparator && $0.properties.generalCategory != .paragraphSeparator
        }
        let value = String(String(cleaned).prefix(max)).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.utf8.count <= max * 8 ? value : ""
    }

    // Only the user's default browser handles links. No embedded web view or network client.
    static func web(_ input: String, clean: Bool = false) -> URL? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.utf8.count <= 2048, raw.lowercased().hasPrefix("https://"),
              !raw.contains("\\"), raw.rangeOfCharacter(from: .controlCharacters) == nil,
              var c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              c.user == nil, c.password == nil, c.port == nil || c.port == 443,
              let host = c.host?.lowercased(), host.utf8.count <= 253,
              !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
              !host.hasSuffix(".internal"), !host.hasSuffix(".home"), host.contains(".")
        else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard let last = parts.last, last.count >= 2,
              last.allSatisfy({ $0.isASCII && $0.isLetter }),
              parts.allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                  label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        if clean, let items = c.queryItems {
            let kept = items.filter {
                let key = $0.name.lowercased()
                return !key.hasPrefix("utm_") && !["fbclid","gclid","yclid","_hsenc","mc_cid","mc_eid"].contains(key)
            }
            if kept.count != items.count { c.queryItems = kept.isEmpty ? nil : kept }
        }
        guard let url = c.url, url.host?.lowercased() == host, url.absoluteString.utf8.count <= 2048 else { return nil }
        return url
    }
}

struct Material: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case file, folder, web, snippet, app }
    var id = UUID()
    var kind: Kind
    var title: String
    var content = ""
    var bookmark: Data?
    var pinned = false

    var valid: Bool {
        guard !title.isEmpty, CleanInput.title(title, max: 160) == title else { return false }
        switch kind {
        case .app: return bookmark == nil && MacTool(rawValue:content) != nil
        case .web: return bookmark == nil && CleanInput.web(content) != nil
        case .snippet: return !pinned && bookmark == nil && !content.isEmpty && content.utf8.count <= 8192
        case .folder, .file: return content.isEmpty && (1...65536).contains(bookmark?.count ?? 0)
        }
    }

    func expanded(in project: WorkProject, date: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let macros = ["{project}": project.title, "{task}": project.next?.title ?? "",
                      "{date}": String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0),
                      "{time}": String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)]
        // Expand the original string exactly once. Project names cannot introduce macros.
        var value = ""
        var rest = content[...]
        while !rest.isEmpty {
            if rest.first == "{", let match = macros.first(where: { rest.hasPrefix($0.key) }) {
                value += match.value
                rest = rest.dropFirst(match.key.count)
            } else { value.append(rest.removeFirst()) }
        }
        return value
    }
}

struct WorkProject: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var color: TagColor = .orange
    var steps = [WorkStep]()
    var memo = ""
    // Local handoff. No filenames or snippets are copied into a plan.
    var handoff:String?
    var lastStep:UUID?
    var recentStep:WorkStep? {steps.first{$0.id==lastStep}}
    var shelf = [Material]()
    var scene: SavedLook?
    var archived = false
    var focusSeconds = 0
    var colors = [Int]()
    // Omit this field to inherit the global default. Identifiers are inert.
    var favoriteTools:[String]?
    var shortcuts: [MacTool] {
        let custom = (pins + shelf.filter { !$0.pinned }).compactMap { $0.kind == .app ? MacTool(rawValue:$0.content) : nil }
        return Array((custom + MacTool.base.filter { !custom.contains($0) }).prefix(4))
    }
    var next: WorkStep? { steps.first(where: { !$0.done }) }
    var completed: Int { steps.filter(\.done).count }
    var pins: [Material] { shelf.filter(\.pinned) }

    var valid: Bool {
        if let handoff, handoff.isEmpty || CleanInput.title(handoff,max:240) != handoff { return false }
        if let lastStep,!steps.contains(where:{$0.id==lastStep}) {return false}
        if let keys=favoriteTools {
            guard keys.count<=8,Set(keys).count==keys.count,
                  keys.allSatisfy({ (1...32).contains($0.utf8.count) && $0.utf8.allSatisfy{(97...122).contains($0)} })
            else {return false}
        }
        guard colors.count <= 8, Set(colors).count == colors.count, colors.allSatisfy({ (0...0xffffff).contains($0) }),
              title == CleanInput.title(title), !title.isEmpty, steps.count <= 120, shelf.count <= 48,
              memo.utf8.count <= 32768, (0...315_360_000).contains(focusSeconds),
              Set(steps.map(\.id)).count == steps.count, Set(shelf.map(\.id)).count == shelf.count,
              pins.count <= 6 else { return false }
        return steps.allSatisfy { !$0.title.isEmpty && CleanInput.title($0.title, max: 240) == $0.title && ($0.due?.valid ?? true) }
            && shelf.allSatisfy(\.valid)
    }
    mutating func add(_ text: String,due:PlanDay?=nil) {
        let name = CleanInput.title(text, max: 240)
        guard steps.count < 120, !name.isEmpty else { return }
        steps.append(WorkStep(title:name,due:due))
    }
    mutating func prioritize(_ id: UUID) {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        var task = steps.remove(at: i)
        lastStep=id
        task.done = false
        steps.insert(task, at: 0)
    }
    mutating func toggle(_ id: UUID) {
        if let i = steps.firstIndex(where: { $0.id == id }) { steps[i].done.toggle();lastStep=id }
    }
    mutating func use(_ kind: ProjectKind, _ lang: Language) {
        guard steps.isEmpty else { return }
        steps = kind.steps(lang).map { WorkStep(title: $0) }
    }
    func checklist() -> String {
        (["# " + title, ""] + steps.map { ($0.done ? "- [x] " : "- [ ] ") + $0.title }
         + (memo.isEmpty ? [] : ["", memo])).joined(separator: "\n")
    }
}

struct ProjectBook: Codable, Equatable {
    static let maxBytes = 12 * 1024 * 1024
    var version = 3
    var templates:[PlanTemplate]?
    var list: [WorkProject]
    var active: UUID
    init(_ lang: Language = .ru) {
        let first = WorkProject(title: lang == .ru ? "Мой проект" : "My project")
        list = [first]
        active = first.id
    }
    var projects: [WorkProject] { list.filter { !$0.archived } }
    var current: WorkProject { list.first(where: { $0.id == active }) ?? list[0] }
    var valid: Bool {
        guard (1...3).contains(version), (1...32).contains(list.count), list.allSatisfy(\.valid),
              Set(list.map(\.id)).count == list.count,
              list.contains(where: { $0.id == active && !$0.archived }) else { return false }
        // Keep bookmark and text budgets bounded in aggregate as well as by record.
        let library=templates ?? []
        guard library.count<=PlanTemplate.limit,Set(library.map(\.id)).count==library.count else {return false}
        var payload=library.reduce(0){$0+$1.bytes}
        for item in list {
            payload += item.memo.utf8.count + (item.handoff?.utf8.count ?? 0)
            for step in item.steps { payload += step.title.utf8.count }
            for file in item.shelf {
                payload += file.title.utf8.count + file.content.utf8.count
                payload += (file.bookmark?.count ?? 0) * 2
            }
        }
        return payload <= 8 * 1024 * 1024
    }
    static func decode(_ data: Data?) -> Self? {
        guard let data, data.count <= maxBytes, var book = try? JSONDecoder().decode(Self.self, from: data),
              book.valid else { return nil }
        book.version=3
        for i in book.list.indices {
            if let scene = book.list[i].scene {
                var prefs = Preferences()
                scene.apply(&prefs)
                var safe=SavedLook(prefs, active: scene.theme)
                safe.title=SavedLook.safeTitle(scene.title)
                book.list[i].scene=safe
            }
        }
        return book
    }
    func neighbour(_ delta: Int) -> UUID {
        let visible = projects
        guard let i = visible.firstIndex(where: { $0.id == active }) else { return active }
        return visible[(i + delta % visible.count + visible.count) % visible.count].id
    }
    mutating func create(_ name: String, color: TagColor, kind: ProjectKind = .empty, lang: Language = .ru) {
        let title = CleanInput.title(name)
        guard !title.isEmpty, list.count < 32 else { return }
        var project = WorkProject(title: title, color: color)
        project.use(kind, lang)
        list.append(project)
        active = project.id
    }
    mutating func archive(_ id: UUID) {
        guard let i = list.firstIndex(where: { $0.id == id }), !list[i].archived, projects.count > 1 else { return }
        if active == id { active = neighbour(1) }
        list[i].archived = true
    }
    mutating func restore(_ id: UUID) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].archived = false
        active = id
    }
}


enum Swatch {
    static func parse(_ raw:String) -> Int? {
        var str = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.first == "#" { str.removeFirst() }
        guard str.count == 6, str.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return Int(str,radix:16)
    }
    static func hex(_ value:Int) -> String { String(format:"#%06X", value & 0xFFFFFF) }
    static func rgb(_ value:Int) -> String {
        "rgb(\(value >> 16 & 255), \(value >> 8 & 255), \(value & 255))"
    }
    private static func luminance(_ value:Int) -> Double {
        func channel(_ shift:Int) -> Double {
            let v = Double((value >> shift) & 255)/255
            return v <= 0.04045 ? v/12.92 : pow((v+0.055)/1.055,2.4)
        }
        return 0.2126*channel(16) + 0.7152*channel(8) + 0.0722*channel(0)
    }
    static func contrast(_ a:Int,_ b:Int) -> Double {
        let c1 = luminance(a), c2 = luminance(b)
        return (max(c1,c2)+0.05)/(min(c1,c2)+0.05)
    }
}
