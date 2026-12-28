import AppKit
import Observation

enum AIState: String, Codable, Sendable {
    case queued, running, waiting, review, blocked, deferred, failed, complete, cancelled
    var closed: Bool { self == .complete || self == .cancelled }
    var needsAttention:Bool { [.waiting,.review,.blocked,.failed].contains(self) }
    var symbol: String {
        switch self {
        case .running: "waveform"
        case .queued: "clock"
        case .review: "eye"
        case .waiting: "ellipsis.bubble"
        case .blocked: "lock"
        case .deferred: "pause.circle"
        case .failed: "exclamationmark.triangle"
        case .complete: "checkmark.circle.fill"
        case .cancelled: "xmark.circle"
        }
    }

    func label(_ lang: Language) -> String {
        let words: (String,String) = switch self {
        case .running: ("В работе","Running")
        case .queued: ("В очереди","Queued")
        case .review: ("На проверке","In review")
        case .waiting: ("Ждёт ответа","Waiting")
        case .blocked: ("Нужна помощь","Blocked")
        case .deferred: ("Отложено","Deferred")
        case .failed: ("Ошибка","Failed")
        case .complete: ("Готово","Done")
        case .cancelled: ("Отменено","Cancelled")
        }
        return lang == .ru ? words.0 : words.1
    }
}

struct AIJob: Identifiable, Codable, Equatable, Sendable {
    let id, agent, project, title, detail: String
    let state: AIState
    let updated: Double
    var progress: Int?
    var result: String?
    var threadKey: String?
    var usage: TokenSnapshot?
    var date: Date { Date(timeIntervalSince1970: updated) }
    func inactive(_ now: Date) -> Bool {
        // Compare in the same epoch used in status.json. A Date round-trip between the
        // 1970 and 2001 epochs can otherwise shift the exact boundary by an ulp.
        let stamp=now.timeIntervalSince1970
        return updated>stamp+120 || (state == .running && stamp>=updated+3600)
    }
    func asksForAttention(after previous:AIJob?,at now:Date)->Bool {
        guard state.needsAttention, !inactive(now), now.timeIntervalSince(date)<=300 else {return false}
        guard let previous else {return true}
        return id==previous.id && updated>previous.updated && state != previous.state
    }
    func completes(_ previous:AIJob?,at now:Date)->Bool {
        guard let previous,state == .complete,!previous.state.closed,!inactive(now),
              now.timeIntervalSince(date)<=300,updated>=previous.updated else {return false}
        return id==previous.id && project==previous.project && agent==previous.agent
    }
    var valid: Bool {
        guard id.range(of: "^[a-zA-Z0-9._-]{1,80}$", options:.regularExpression) != nil,
              updated > 0, updated < 4_102_444_800, (0...100).contains(progress ?? 0),
              (progress == 100) == (state == .complete) else { return false }
        for (text,limit) in [(id,80),(agent,45),(project,85),(title,130),(detail,380)] {
            guard text == CleanInput.title(text,max:limit), !text.isEmpty else { return false }
        }
        if let threadKey {
            guard threadKey.utf8.count==30,threadKey.hasPrefix("codex-"),
                  threadKey.dropFirst(6).allSatisfy({$0.isASCII && $0.isHexDigit}) else {return false}
        }
        guard usage?.valid != false else {return false}
        if let result {
            guard state == .complete, result == CleanInput.title(result),
                  result.range(of: #"^result-[0-9a-f]{32}\.(png|jpg|jpeg|webp|pdf|txt|md|mov|mp4|wav|mp3|m4a)$"#,
                               options:.regularExpression) != nil else { return false }
        }
        return true
    }
}

struct AIFile: Codable, Sendable {
    let version: Int
    let tasks: [AIJob]

    static func decode(_ data: Data) -> [AIJob]? {
        guard data.count <= 1_048_576, let file = try? JSONDecoder().decode(Self.self, from: data),
              file.version == 1, file.tasks.count <= 240, file.tasks.allSatisfy(\.valid),
              Set(file.tasks.map(\.id)).count == file.tasks.count else { return nil }
        return file.tasks.sorted { $0.updated == $1.updated ? $0.id < $1.id : $0.updated > $1.updated }
    }

    static func read(_ folder: URL) -> [AIJob]? {
        bytes(folder,name:"status.json",limit:1_048_576).flatMap(decode)
    }

    static func bytes(_ folder: URL, name: String, limit: Int) -> Data? {
        guard !name.isEmpty,!name.hasPrefix("."),!name.contains("/"),!name.contains("\\"),
              folder.isFileURL,limit>0,limit<=4_194_304 else {return nil}
        let target=folder.appendingPathComponent(name)
        guard let original=LocalNode.at(target),original.safeDocument,original.bytes<=limit,
              let data=BoundedRead.bytes(target,limit:limit),LocalNode.at(target)==original else {return nil}
        return data
    }
}

struct TaskChange:Equatable,Sendable {
    let code:String
    let at:Date
    let phase:AIState
    let percentage:Int?
    init(_ job:AIJob) {
        code=job.id; at=job.date;phase=job.state;percentage=job.progress
    }
    static let maximum=128
    static let retention:TimeInterval=3600
}

@MainActor @Observable
final class AIHub {
    private static let key = "YSKlanet.statusBookmark.v1"
    private static let signalsKey="YSKlanet.localSources.v1"
    private(set) var signalKinds:Set<SignalKind>=[]
    private(set) var signals:[ProcessSignal]=[]
    private(set) var signalMissing=false
    @ObservationIgnored private var manualCards:[AIJob]=[]
    @ObservationIgnored private var saveKinds=false
    var language:Language = .ru {
        didSet {if oldValue != language,!signals.isEmpty {rebuildCards()}}
    }
    private(set) var jobs: [AIJob] = []
    private(set) var sessionID=UUID()
    private(set) var feed: CodexFeed?
    private(set) var observing = false
    private(set) var changes:[TaskChange]=[]
    @ObservationIgnored var allowChanges:(()->Bool)?
    @ObservationIgnored private var hydrated=false
    @ObservationIgnored private var files:[String:(node:LocalNode,source:DispatchSourceFileSystemObject)]=[:]
    @ObservationIgnored private var root:LocalNode?
    @ObservationIgnored private var expiry: Task<Void,Never>?
    @ObservationIgnored private var taskCards: [AIJob] = []
    private(set) var folder: URL?
    private(set) var unavailable = false
    private(set) var finished: AIJob?
    private(set) var attention: AIJob?
    @ObservationIgnored var onAttention: ((AIJob)->Bool)?
    var selected: String?
    var showingExample = false
    var wantsSources=false
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var scoped = false
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var load: Task<Void,Never>?
    @ObservationIgnored private var reloadAgain=false
    @ObservationIgnored private var dismiss: Task<Void,Never>?
    @ObservationIgnored var onCompletion: (() -> Void)?

    init(defaults: UserDefaults?) { self.defaults = defaults }
    var active: [AIJob] { jobs.filter { !$0.state.closed } }
    var history: [AIJob] { jobs.filter { $0.state.closed } }

    func current(at now: Date) -> AIJob? {
        guard !unavailable else { return nil }
        if let selected, let job = active.first(where: { $0.id == selected }) { return job }
        let live = active.filter { !$0.inactive(now) }
        return live.first(where: { $0.state == .running }) ?? live.first ?? active.first
    }

    func restore() {
        guard let data = defaults?.data(forKey: Self.key) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData:data, options:[.withSecurityScope,.withoutUI,.withoutMounting],
                                 relativeTo:nil, bookmarkDataIsStale:&stale),
              attach(url, remember:stale,restoring:true) else { unavailable = true; return }
    }

    @discardableResult
    func attach(_ url: URL, remember: Bool = true,restoring:Bool=false) -> Bool {
        let scope = url.startAccessingSecurityScopedResource()
        var keep = false
        defer { if scope && !keep { url.stopAccessingSecurityScopedResource() } }
        guard ShelfAccess.classify(url) == .folder, AIFile.read(url) != nil else { return false }
        let bookmark = remember ? ShelfAccess.bookmark(url) : nil
        guard !remember || bookmark != nil else { return false }
        let fd = open(url.path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        guard let parent=LocalNode.openFile(fd),parent.folder,LocalNode.at(url)?.sameObject(parent)==true else {
            close(fd);return false
        }
        stop()
        root=parent
        keep = true
        scoped = scope
        folder = url
        showingExample = false
        saveKinds=remember || restoring
        if let bookmark {
            if !restoring {defaults?.removeObject(forKey:Self.signalsKey)}
            defaults?.set(bookmark, forKey:Self.key)
        }
        if restoring {
            signalKinds=Set((defaults?.stringArray(forKey:Self.signalsKey) ?? []).compactMap(SignalKind.init(rawValue:)))
        }
        // The parent detects atomic replacements. refreshObservers also tracks in-place edits.
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd, eventMask:[.write,.rename,.delete,.revoke], queue:.main)
        source.setEventHandler { [weak self] in
            guard let self, self.watcher?.handle == fd else { return }
            if self.watcher?.data.intersection([.delete,.rename,.revoke]).isEmpty == false {
                self.stop()
                self.unavailable = true
            } else { self.reload() }
        }
        source.setCancelHandler { close(fd) }
        watcher = source
        source.resume()
        reload(initial:true)
        return true
    }

    func setSignal(_ kind:SignalKind,enabled:Bool) {
        guard folder != nil,!unavailable,signalKinds.contains(kind) != enabled else {return}
        if enabled {signalKinds.insert(kind)} else {
            signalKinds.remove(kind)
            signals.removeAll{$0.source==kind}
            if signalKinds.isEmpty {
                signalMissing=false
                files.removeValue(forKey:SignalFile.name)?.source.cancel()
            }
            rebuildCards()
        }
        if saveKinds {defaults?.set(signalKinds.map(\.rawValue).sorted(),forKey:Self.signalsKey)}
        hydrated=false
        reload(initial:true)
    }

    private func cards(_ snapshot:CodexFeed?) ->[AIJob] {
        let added=SignalFile.extra(signals,manual:manualCards,feed:snapshot,now:Date().timeIntervalSince1970,lang:language)
        return added.isEmpty ? manualCards:(manualCards+added).sorted{$0.updated==$1.updated ? $0.id<$1.id:$0.updated>$1.updated}
    }
    private func rebuildCards() {
        taskCards=cards(feed)
        updateFeed(feed)
        let ids=Set(taskCards.map(\.id))
        changes.removeAll{!ids.contains($0.code)}
        if let selected,!active.contains(where:{$0.id==selected}) {self.selected=nil}
        if let attention,!taskCards.contains(attention) {self.attention=nil}
        if let finished,!taskCards.contains(finished) {self.finished=nil}
    }

    // The parent detects atomic replacement. Vnode observers detect writes to an existing file.
    // These are wakeups only. AIFile still independently validates and bounds every read.
    private func refreshObservers(_ parent:URL) -> Bool {
        guard let root,LocalNode.at(parent)?.sameObject(root)==true else {
            stop();unavailable=true;return false
        }
        let names=["status.json","codex.json"]+(signalKinds.isEmpty ? []:[SignalFile.name])
        for name in names {
            let item=parent.appendingPathComponent(name)
            let node=LocalNode.at(item)
            if let file=files[name],let node,node.sameObject(file.node),node.links==1 {continue}
            files.removeValue(forKey:name)?.source.cancel()
            guard let node,node.regular,node.owner==getuid(),node.links==1,node.mode & 0o111==0,
                  node.flags & UInt32(SF_DATALESS | UF_HIDDEN)==0,node.volume==root.volume else {continue}
            let fd=open(item.path,O_EVTONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
            guard fd>=0 else {continue}
            guard LocalNode.openFile(fd)?.sameObject(node)==true else {close(fd);continue}
            let source=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,
                eventMask:[.write,.extend,.rename,.delete,.revoke,.attrib,.link],queue:.main)
            source.setEventHandler { [weak self] in
                guard let self,self.files[name]?.source.handle==fd else {return}
                self.reload()
            }
            source.setCancelHandler {close(fd)}
            files[name]=(node,source)
            source.resume()
        }
        return true
    }

    private func recordChanges(_ items:[AIJob],previous:[String:AIJob]) {
        let now=Date()
        guard allowChanges?() != false else {clearChanges();return}
        trimChanges(now)
        let current=Set(items.filter{row in
            guard let old=previous[row.id] else {return false}
            return old.agent==row.agent && old.project==row.project && row.updated>=old.updated &&
                !(old.state.closed && !row.state.closed)
        }.map(\.id))
        var log=changes.filter{current.contains($0.code)}
        for job in items.reversed() where current.contains(job.id) && !job.inactive(now) {
            guard let old=previous[job.id],job.updated>old.updated,
                  now.timeIntervalSince(job.date)<TaskChange.retention,
                  job.progress != old.progress || job.state != old.state else {continue}
            if !log.contains(where:{$0.code==job.id}) && !old.inactive(now) &&
                now.timeIntervalSince(old.date)<TaskChange.retention {log.append(TaskChange(old))}
            log.append(TaskChange(job))
        }
        log=Array(log.suffix(TaskChange.maximum))
        if log != changes {changes=log}
    }
    func expireChanges(_ now:Date) {
        let count=signals.count
        if count>0 {
            signals.removeAll{now.timeIntervalSince1970-$0.stamp>=SignalFile.lifetime}
            if signals.count<count {rebuildCards()}
        }
        trimChanges(now)
    }
    private func trimChanges(_ now:Date) {
        guard !changes.isEmpty else {return}
        let keep=changes.filter{(-120..<TaskChange.retention).contains(now.timeIntervalSince($0.at))}
        if keep.count != changes.count {changes=keep}
    }
    func clearChanges() {if !changes.isEmpty {changes=[]}}
    func trail(for job:AIJob)->[TaskChange] {
        guard !unavailable,allowChanges?() != false else {return []}
        return changes.filter{$0.code==job.id}
    }
    func reload(initial: Bool = false) {
        guard let folder else { restore(); return }
        // A trailing debounce can starve the UI when a renderer writes faster than 75 ms.
        // Keep one scheduled read plus a single follow-up if anything changed during I/O.
        if !initial,load != nil {reloadAgain=true;return}
        load?.cancel()
        reloadAgain=false
        load = Task { [weak self] in
            defer {
                if !Task.isCancelled,let self {
                    self.load=nil
                    if self.reloadAgain {self.reload()}
                }
            }
            if !initial { try? await Task.sleep(for:.milliseconds(75)) }
            guard !Task.isCancelled,self?.refreshObservers(folder)==true else {return}
            self?.reloadAgain=false
            let kinds=self?.signalKinds ?? []
            let (manual,snapshot,observations) = await Task.detached(priority:.utility) {
                (AIFile.read(folder),CodexFeed.read(folder),SignalFile.read(folder,kinds:kinds))
            }.value
            guard let self, !Task.isCancelled else { return }
            guard let root=self.root,LocalNode.at(folder)?.sameObject(root)==true else {
                self.stop();self.unavailable=true;return
            }
            guard let manual else {
                self.unavailable=true;self.hydrated=false;self.dismissAlerts();self.clearChanges()
                self.manualCards=[];self.signals=[];self.signalMissing=false
                self.taskCards=[];self.updateFeed(nil)
                return
            }
            let mayNotify = !initial && !self.unavailable && self.hydrated
            self.hydrated=true
            let previous = Dictionary(uniqueKeysWithValues:self.taskCards.map { ($0.id,$0) })
            self.unavailable = false
            self.manualCards=manual
            self.signalMissing=observations==nil
            self.signals=observations ?? []
            let items=self.cards(snapshot)
            if mayNotify {self.recordChanges(items,previous:previous)}
            self.taskCards = items
            self.updateFeed(snapshot)
            if let selected = self.selected, !self.active.contains(where: { $0.id == selected }) { self.selected = nil }
            if let finished = self.finished, !items.contains(finished) { self.finished = nil }
            if let attention = self.attention, !items.contains(attention) {self.attention=nil}
            guard mayNotify else {return}
            let now=Date()
            if let request=items.first(where:{$0.asksForAttention(after:previous[$0.id],at:now)}),
               self.onAttention?(request)==true {
                self.finished=nil
                self.attention=request
                self.expireAlert()
            } else if let done = items.first(where:{$0.completes(previous[$0.id],at:now)}) {
                self.attention=nil
                self.finished=done
                self.onCompletion?()
                self.expireAlert()
            }
        }
    }

    private func expireAlert() {
        dismiss?.cancel()
        dismiss=Task { [weak self] in
            try? await Task.sleep(for:.seconds(7))
            if !Task.isCancelled {self?.dismissAlerts()}
        }
    }
    func dismissAlerts() {
        dismiss?.cancel()
        dismiss=nil
        finished=nil
        attention=nil
    }

    private func updateFeed(_ snapshot: CodexFeed?) {
        expiry?.cancel()
        let now = Date().timeIntervalSince1970
        feed = snapshot
        observing = snapshot?.isLive(now) == true
        let merged = snapshot?.merged(with:taskCards,now:now) ?? taskCards
        if jobs != merged { jobs = merged }
        if observing, let snapshot {
            expiry = Task { [weak self] in
                try? await Task.sleep(for:.seconds(max(1,91+snapshot.checked-now)))
                guard let self, !Task.isCancelled else { return }
                self.observing = false
                self.jobs = self.taskCards
                if let id = self.selected, !self.active.contains(where:{ $0.id == id }) { self.selected = nil }
            }
        }
    }

    func stop(forget: Bool = false) {
        sessionID=UUID()
        for file in files.values {file.source.cancel()}
        files=[:]
        root=nil
        hydrated=false
        clearChanges()
        watcher?.cancel()
        watcher = nil
        load?.cancel()
        load=nil
        reloadAgain=false
        dismissAlerts()
        if scoped { folder?.stopAccessingSecurityScopedResource() }
        scoped = false
        folder = nil
        finished = nil
        selected = nil
        expiry?.cancel()
        taskCards = []
        manualCards=[]
        saveKinds=false
        signalKinds=[]
        signals=[]
        signalMissing=false
        jobs = []
        feed = nil
        observing = false
        unavailable = false
        if forget {
            defaults?.removeObject(forKey:Self.key)
            defaults?.removeObject(forKey:Self.signalsKey)
        }
    }

    func resultURL(_ job:AIJob)->URL? {
        guard let folder,let root,!unavailable,job.valid,taskCards.contains(job),let name=job.result,
              let container=FolderIdentity(folder),container.node.sameObject(root) else {return nil}
        let url=folder.appendingPathComponent(name)
        guard container.directChild(url),let original=LocalNode.at(url),original.safeDocument,
              original.volume==root.volume,ShelfAccess.classify(url) == .file,
              ShelfAccess.documents.contains(url.pathExtension.lowercased()),
              container.valid,LocalNode.at(url)==original else {return nil}
        return url
    }
    func openResult(_ job: AIJob) -> Bool {
        guard let url=resultURL(job) else {return false}
        return NSWorkspace.shared.open(url)
    }
}

extension EdgeModel {
    func showSources() {
        guard canUsePersonalUI,deskSheet==nil else {return}
        background.presentSummary=false
        background.openJobID=nil
        ai.showingExample=false
        ai.wantsSources=true
        openAI()
    }
    func openAI() {
        guard canUsePersonalUI,deskSheet == nil else { return }
        if !pinned { setExpanded(false) }
        page = .ai
        onOpen?()
    }
    func pickStatuses() {
        guard canUsePersonalUI else {return}
        let epoch=fileSession
        let panel = filePicker()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.message = l("Выберите личную папку с файлом status.json. Например, YSK Status или YSK Activity.", "Choose a private folder with status.json, such as YSK Status or YSK Activity.")
        panel.prompt = l("Подключить", "Link Folder")
        guard panel.runModal() == .OK,canUsePersonalUI,fileSession==epoch,let url = panel.url else { return }
        if !ai.attach(url) { flash(l("Проверьте папку и файл status.json", "Check the folder and status.json")) }
    }
    var islandAI: AIJob? {
        guard canUsePersonalUI,!prefs.hideIslandContent, !ai.unavailable else { return nil }
        return ai.attention ?? ai.finished ?? ai.current(at:date)
    }
}

extension EdgeModel {
    func presentAIIsland() {
        if !prefs.island { prefs.island = true }
        if paused { flash(l("Эффекты на паузе. Нажмите «Вернуть всё».","Effects are paused. Choose Show effects.")); return }
        showIslandPage(6)
        setExpanded(true)
    }
}
