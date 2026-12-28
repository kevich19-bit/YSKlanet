import AppKit
import Observation

enum ActivitySource:String,CaseIterable,Identifiable,Sendable {
    case jobs, focus, exports, projects, tools, applications
    var id:String { rawValue }
    func label(_ ru:Bool)->String {
        switch self {
        case .jobs:ru ? "Статусы задач":"Status feed"
        case .focus:ru ? "Таймер":"Timer"
        case .exports:ru ? "Экспорт и загрузки":"Exports and downloads"
        case .projects:ru ? "Сроки проектов":"Project deadlines"
        case .tools:ru ? "Инструменты":"Tools"
        case .applications:ru ? "Выбранные приложения":"Followed apps"
        }
    }
}

enum ActivityPhase:Int,CaseIterable,Sendable {
    case attention, running, due, waiting, stale, settled, recent
    func label(_ ru:Bool)->String {
        switch self {
        case .attention:ru ? "Нужно внимание":"Needs attention"
        case .running:ru ? "В работе":"In progress"
        case .due:ru ? "Сроки":"Deadlines"
        case .waiting:ru ? "Ожидание":"Waiting"
        case .stale:ru ? "Нет обновлений":"No updates"
        case .settled:ru ? "Без изменений":"Stable"
        case .recent:ru ? "Недавние":"Recent"
        }
    }
}

enum ActivityRoute:Hashable,Sendable {
    case job(String), feed, focus, file(UUID), download, step(UUID,UUID), application(UUID)
    case record, convert, media, batch, cleanup, review, brew
    var source:ActivitySource {
        switch self {
        case .job,.feed:.jobs
        case .file,.download,.convert:.exports
        case .focus:.focus
        case .step:.projects
        case .record,.media,.batch,.cleanup,.review,.brew:.tools
        case .application:.applications
        }
    }
}

struct ActivityLine:Identifiable,Equatable,Sendable {
    let id:ActivityRoute
    var phase:ActivityPhase
    let title:String
    let project:String
    let note:String
    let state:String
    let icon:String
    var percent:Int?
    var when:Date?
    var reminder:TaskRevisit?
    var role:ActivitySource {id.source}
    var searchText:String { [title,project,note,state].joined(separator:" ") }

    static func job(_ task:AIJob,now:Date,lang:Language) -> Self {
        let phase:ActivityPhase
        let future=task.date.timeIntervalSince(now)>120
        if task.inactive(now) {phase = .stale}
        else {
            phase = switch task.state {
            case .failed,.blocked,.review,.waiting:.attention
            case .queued,.deferred:.waiting
            case .running:.running
            case .complete,.cancelled:.recent
            }
        }
        let state = phase == .stale ? (future ? (lang == .ru ? "Проверьте часы":"Check clock"):phase.label(lang == .ru)):task.state.label(lang)
        return Self(id:.job(task.id),phase:phase,title:task.title,project:task.project,note:task.agent+" · "+task.detail,
                    state:state,icon:task.glyph,percent:phase == .stale ? nil:task.progress,when:task.date)
    }
}

/// A user's explicit choice of one running instance. Never infer that its exit is a successful task.
struct FollowedApplication:Identifiable {
    static let maximum = 4
    static let lifetime:TimeInterval = 6*3600
    static let retention:TimeInterval = 15*60
    let id=UUID()
    let title:String
    let instance:NSRunningApplication
    let started:TimeInterval
    var exited:TimeInterval?
    func expired(at now:TimeInterval)->Bool {
        now < started || now-started >= Self.lifetime || exited.map{now-$0 >= Self.retention} == true
    }
}

@Observable @MainActor
final class BackgroundDesk {
    var epoch=UUID()
    var visible=false
    var folded=false
    var order:ActivityRoute?
    var previewOnEdge:ActivityRoute?
    var openJobID:String?
    var presentSummary=false
    private(set) var watched:[FollowedApplication]=[]
    private(set) var reminders=[ActivityRoute:TaskRevisit]()
    @ObservationIgnored var presentReminder:(()->Void)?
    @ObservationIgnored var showPanel:(()->Void)?
    @ObservationIgnored var closePanel:(()->Void)?
    var observing:Bool {!reminders.isEmpty || watched.contains{$0.exited==nil}}
    func canFollow(_ app:NSRunningApplication) -> Bool {
        app.activationPolicy == .regular && !app.isTerminated && app.processIdentifier>0 && app != NSRunningApplication.current &&
          !watched.contains{$0.instance==app} && watched.count < FollowedApplication.maximum
    }
    func follow(_ app:NSRunningApplication,now:TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard canFollow(app),let title=app.localizedName.map({CleanInput.title($0)}),!title.isEmpty else {return}
        watched.append(FollowedApplication(title:title,instance:app,started:now))
    }
    func remove(_ id:UUID) {
        cancel(.application(id))
        if order == .application(id) {order=nil}
        watched.removeAll{$0.id==id}
    }
    func tick(_ model:EdgeModel,now:TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !watched.isEmpty || !reminders.isEmpty else {return}
        if model.suspended || model.prefs.hideIslandContent {clear();return}
        for item in watched where item.expired(at:now) {remove(item.id)}
        for i in watched.indices where watched[i].exited==nil && watched[i].instance.isTerminated {
            watched[i].exited=now
            model.post(.application,watched[i].title+model.l(" · Приложение закрылось"," · App closed"))
        }
        if !reminders.isEmpty {revisit(model,now:now)}
    }
    func schedule(_ route:ActivityRoute,minutes:Int,model:EdgeModel,now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        guard model.mayFloatActivity, model.mac.choices.includes(route.source),
              reminders[route] != nil || reminders.count<TaskRevisit.maximum,
              let plan=TaskRevisit(route:route,minutes:minutes,now:now,feed:model.ai.sessionID),
              plan.isCurrent(route,in:model) else {return}
        reminders[route]=plan
    }
    func cancel(_ route:ActivityRoute) {
        if reminders[route] != nil {reminders.removeValue(forKey:route)}
    }
    /// Use the same heartbeat as the panel. Store no titles, paths or text.
    private func revisit(_ model:EdgeModel,now:TimeInterval) {
        var notify=false
        let available=model.mayFloatActivity && !model.mac.mirror.active && !model.work.live.busy &&
            model.work.media.state != .capture && model.deskSheet==nil
        for (route,plan) in reminders {
            guard plan.isCurrent(route,in:model),now.isFinite,now>=plan.started,now<plan.deadline+900 else {
                cancel(route)
                continue
            }
            guard !plan.due,now>=plan.deadline else {continue}
            // A paused or filtered session must not unexpectedly surface private data much later.
            guard now<plan.deadline+300 else {cancel(route);continue}
            guard available,model.mac.choices.includes(route.source) else {continue}
            reminders[route]?.due=true
            notify=true
        }
        if notify {
            model.post(.assistant,model.l("Пора проверить задачу","Time to check a task"))
            presentReminder?()
        }
    }
    func clear() {
        if !reminders.isEmpty {reminders=[:]}
        epoch=UUID()
        order=nil
        previewOnEdge=nil
        openJobID=nil
        presentSummary=false
        if !watched.isEmpty {watched=[]}
        closePanel?()
        visible=false
    }
}

extension MacChoices {
    func includes(_ source:ActivitySource)->Bool {
        !(hiddenActivities ?? []).contains(source.rawValue)
    }
    mutating func setActivity(_ source:ActivitySource,show:Bool) {
        var next=Set((hiddenActivities ?? []).compactMap(ActivitySource.init(rawValue:)))
        if show {next.remove(source)} else if next.count < ActivitySource.allCases.count-1 {next.insert(source)}
        hiddenActivities=next.isEmpty ? nil:next.map(\.rawValue).sorted()
    }
}

/// One ephemeral index per book and civil day. The status item only needs integers.
/// Build text lazily, once per language, when somebody actually opens a list.
@MainActor
final class ActivityDeadlines {
    let day:PlanDay
    private let tomorrow:PlanDay
    private let entries:[PlanItem]
    let overdue:Int
    var count:Int {entries.count}
    private var rendered:(ru:Bool,lines:[ActivityLine])?
    #if EDGE_TESTS
    var hasLabels:Bool {rendered != nil}
    #endif
    init(_ book:ProjectBook,day:PlanDay) {
        self.day=day
        let end=day.plus(1) ?? day
        tomorrow=end
        var entries=[PlanItem]()
        var late=0
        for p in book.list where !p.archived {
            for step in p.steps where !step.done {
                guard let due=step.due,due<=end,due.valid else {continue}
                if due<day {late+=1}
                entries.append(PlanItem(project:p.id,name:p.title,step:step,date:due))
            }
        }
        overdue=late
        self.entries=entries
    }
    func rows(ru:Bool)->[ActivityLine] {
        if let rendered,rendered.ru==ru {return rendered.lines}
        let yesterday=day.plus(-1)
        let zone=TimeZone(secondsFromGMT:0) ?? .current
        func formatter(_ template:String)->DateFormatter {
            let formatter=DateFormatter()
            formatter.locale=Locale(identifier:ru ? "ru_RU":"en_US")
            formatter.timeZone=zone
            formatter.calendar=Calendar(identifier:.gregorian)
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter
        }
        var dates=[PlanDay:String]()
        var brief:DateFormatter?
        var full:DateFormatter?
        func label(_ date:PlanDay)->String {
            if date==day {return ru ? "Сегодня":"Today"}
            if date==tomorrow {return ru ? "Завтра":"Tomorrow"}
            if date==yesterday {return ru ? "Вчера":"Yesterday"}
            if let text=dates[date] {return text}
            guard let stamp=date.date(in:zone) else {return "—"}
            let text:String
            if date.year==day.year {
                let current=brief ?? formatter("dMMM")
                brief=current
                text=current.string(from:stamp)
            } else {
                let current=full ?? formatter("dMMMyyyy")
                full=current
                text=current.string(from:stamp)
            }
            dates[date]=text
            return text
        }
        let rows=entries.sorted{$0.date<$1.date}.map {item -> ActivityLine in
            let late=item.date<day
            return ActivityLine(id:.step(item.project,item.step.id),phase:late ? .attention:.due,
                title:item.step.title,project:item.name,note:late ? (ru ? "Срок прошёл":"Overdue"):(ru ? "План проекта":"Project plan"),
                state:label(item.date),icon:late ? "calendar.badge.exclamationmark":"calendar")
        }
        rendered=(ru,rows)
        return rows
    }
}

struct ActivityDigest {
    private(set) var lines:[ActivityLine]
    private(set) var counts:[ActivityPhase:Int]
    var busy:Int {counts[.running,default:0]}
    var attention:Int {counts[.attention,default:0]}
    var pending:Int {counts[.waiting,default:0] + counts[.due,default:0]}
    var monitor:Int {lines.count - counts[.recent,default:0]}
    var status:String {Self.badge(attention:attention,busy:busy,monitor:monitor)}
    static func badge(attention:Int,busy:Int,monitor:Int)->String {
        attention>0 ? "!\(attention)":busy>0 ? "▸\(busy)":"◦\(monitor)"
    }
    init(_ raw:[ActivityLine],first:ActivityRoute?=nil) {
        counts=[:]
        for row in raw {counts[row.phase,default:0]+=1}
        lines=raw.sorted {
            if $0.id != $1.id,let first, $0.id==first || $1.id==first {return $0.id==first}
            return $0.phase.rawValue < $1.phase.rawValue
        }
    }
    func matching(_ term:String,phase:ActivityPhase?=nil,project:String="")->[ActivityLine] {
        let cleaned=term.trimmingCharacters(in:.whitespacesAndNewlines)
        return lines.filter {
            (phase==nil || $0.phase==phase) && (project.isEmpty || $0.project==project)
            && (cleaned.isEmpty || $0.searchText.localizedCaseInsensitiveContains(cleaned))
        }
    }
}

extension EdgeModel {
    /// Explicit demo data never enters the live shelf, count, event feed or notifications.
    func activity(example:Bool=false,peripheral:Bool=false) -> ActivityDigest {
        guard !suspended, !peripheral || !prefs.hideIslandContent else {return ActivityDigest([])}
        let language = prefs.language
        if example {
            return ActivityDigest(AICenter.examples(self).map{ActivityLine.job($0,now:date,lang:language)})
        }
        var rows=liveActivity(language:language)
        if let index=deadlineIndex {
            rows.append(contentsOf:index.rows(ru:ru))
        }
        if !background.reminders.isEmpty {
            for i in rows.indices {
                guard let plan=background.reminders[rows[i].id],plan.isCurrent(rows[i].id,in:self) else {continue}
                rows[i].reminder=plan
                if plan.due {rows[i].phase = .attention}
            }
        }
        return ActivityDigest(rows,first:background.order)
    }

    private var deadlineIndex:ActivityDeadlines? {
        guard mac.choices.includes(.projects),!projects.storageUnavailable else {return nil}
        return projects.deadlines(on:PlanDay(date))
    }

    func activityBadge() -> String {
        guard let counts=activityCount() else {return ""}
        return ActivityDigest.badge(attention:counts.attention,busy:counts.busy,monitor:counts.monitor)
    }

    func activityCount() -> (attention:Int,busy:Int,monitor:Int)? {
        guard !suspended,!prefs.hideIslandContent else {return nil}
        let index=deadlineIndex
        var attention=index?.overdue ?? 0
        if let index {
            for (route,plan) in background.reminders where plan.due {
                if case .step(let project,let step)=route,let task=projects.book.projects.first(where:{$0.id==project})?.steps.first(where:{$0.id==step}),
                   let due=task.due,due>=index.day,plan.isCurrent(route,in:self) {attention+=1}
            }
        }
        var monitor=index?.count ?? 0
        var busy=0
        for row in liveActivity(language:prefs.language) where row.phase != .recent {
            monitor+=1
            if row.phase == .attention || (background.reminders[row.id].map{$0.due && $0.isCurrent(row.id,in:self)} == true) {attention+=1}
            else if row.phase == .running {busy+=1}
        }
        return (attention,busy,monitor)
    }

    private func liveActivity(language:Language)->[ActivityLine] {
        let choices=mac.choices
        var rows=[ActivityLine]()
        if choices.includes(.jobs) {
            if ai.unavailable {
                rows.append(ActivityLine(id:.feed,phase:.attention,title:l("Недоступны статусы задач","Task feed unavailable"),
                    project:"YSK Status",note:l("Проверьте папку и формат файла","Check folder access and file format"),
                    state:l("Переподключить","Reconnect"),icon:"folder.badge.questionmark"))
            } else {
                var history=0
                for item in ai.jobs {
                    if item.state.closed {
                        guard history<3,date.timeIntervalSince(item.date)<24*3600 else {continue}
                        history+=1
                    }
                    rows.append(ActivityLine.job(item,now:date,lang:language))
                }
            }
        }
        if choices.includes(.focus),timer.phase != .ready {
            let name=projects.book.projects.first(where:{$0.id==activeTimerProject})?.title ?? l("Фокус","Focus")
            let state:ActivityPhase=timer.phase == .running ? .running:(timer.phase == .finished ? .recent:.waiting)
            let kind=timer.mode == .countdown ? l("Таймер","Timer"):l("Секундомер","Stopwatch")
            let spent=timer.mode == .countdown ? Int(100*timer.progress(seconds)):nil
            rows.append(ActivityLine(id:.focus,phase:state,title:kind,project:name,
                note:timer.phase == .finished || timer.phase == .paused ? timerTitle:state.label(ru),
                state:text,icon:"timer",percent:spent))
        }
        if choices.includes(.exports) {appendExports(to:&rows)}
        if choices.includes(.tools) {appendTools(to:&rows)}
        if choices.includes(.applications),!prefs.hideIslandContent {
            for app in background.watched {
                let active=app.exited==nil
                rows.append(ActivityLine(id:.application(app.id),phase:active ? .waiting:.recent,title:app.title,
                    project:l("Приложение","Application"),note:active ? l("Сообщить при выходе","Watching for exit"):l("Успех задачи неизвестен","Job outcome unknown"),
                    state:active ? l("Запущено","Open"):l("Закрылось","Exited"),icon:"app"))
            }
        }
        return rows
    }

    private func appendExports(to rows:inout [ActivityLine]) {
        let c=work.conversion
        if c.state != .idle && c.state != .cancelled {
            let state:ActivityPhase = c.active ? .running:(c.state == .failed ? .attention:.recent)
            let note=c.state == .stopping ? l("Остановка","Stopping"):c.active ? l("Кодирование","Encoding"):
                c.state == .failed ? l("Ошибка","Failed"):l("Готово","Done")
            let pct = c.progress.isFinite ? Int(max(0,min(c.progress,1))*100):0
            rows.append(ActivityLine(id:.convert,phase:state,title:l("Экспорт","Export")+" "+c.format.rawValue.uppercased(),
                project:"YSKlanet",note:l("Медиа","Media"),state:note,icon:"film",percent:c.active ? pct:nil))
        }
        if work.exports.observer.active {
            rows.append(ActivityLine(id:.download,phase:.waiting,title:l("Новая загрузка","New download"),project:"YSKlanet",
                note:l("Наблюдение за выбранной папкой","Watching chosen folder"),state:l("Жду файл","Waiting for file"),icon:"arrow.down.circle"))
        }
        for item in work.exports.items {
            let signal=item.signal
            guard signal.phase != .expired else {continue}
            let phase:ActivityPhase
            switch signal.phase {
            case .unavailable:phase = .attention
            case .growing:phase = .running
            case .quiet:phase = .settled
            default:phase = .waiting
            }
            let name=projects.book.projects.first{$0.id==item.owner}?.title ?? l("Экспорт","Export")
            let bytes=ByteCountFormatter.string(fromByteCount:signal.size,countStyle:.file)
            let detail=signal.phase == .quiet ? l("Без записи 15 с, проверьте файл","No writes for 15 s, check file"):
                signal.phase == .growing ? (signal.eta.map{l("Осталось ≈ ","About ")+SessionTimer.format($0)} ?? signal.phase.label(ru)):signal.phase.label(ru)
            let share=signal.phase == .growing ? signal.share.map{min(99,Int($0*100))}:nil
            rows.append(ActivityLine(id:.file(item.id),phase:phase,title:CleanInput.title(item.title,max:110),
                project:name,note:detail,state:signal.stamp == nil ? phase.label(ru):bytes,icon:"arrow.down.doc",percent:share))
        }
    }

    private func appendTools(to rows:inout [ActivityLine]) {
        func append(_ id:ActivityRoute,_ title:String,_ icon:String,value:String?=nil,percent:Int?=nil) {
            rows.append(ActivityLine(id:id,phase:.running,title:title,project:"YSKlanet",note:l("На этом Mac","On this Mac"),
                state:value ?? l("В работе","Running"),icon:icon,percent:percent))
        }
        if work.live.busy {
            let movie=work.live.purpose == .movie
            append(.record,movie ? l("Запись окна","Window recording"):l("Просмотр окна","Window preview"),
                   movie ? "record.circle":"macwindow",value:work.live.isRecording ? SessionTimer.format(work.live.seconds):nil)
        }
        if work.media.busy {
            let name = switch work.media.state {
            case .capture:l("Выбор кадра","Capture frame")
            case .reading:l("Чтение файла","Reading file")
            case .frame:l("Кадр из видео","Video frame")
            case .text:l("Распознавание текста","Text recognition")
            case .exporting:l("Сохранение","Saving")
            case .idle:l("Медиа","Media")
            }
            append(.media,name,"photo.on.rectangle")
        }
        if work.batch.writing {append(.batch,l("Обработка файлов","Processing files"),"doc.on.doc")}
        if mac.cleanup.busy {
            let update=mac.cleanup.progress
            let title=mac.cleanup.outstanding ? l("Проверка пар","Verifying pairs"):l("Проверка файлов","File review")
            append(.cleanup,title,"folder",value:update?.label(ru),percent:update?.percent)
        }
        if mac.updates.active {
            let step=ReviewProgress(count:mac.updates.rows.count,total:mac.updates.total)
            append(.review,l("Сверка версий","Comparing versions"),"app.badge",value:step.label(ru),percent:step.percent)
        } else if mac.software.busy {
            let name:String = switch mac.software.status {
                case .mounting:l("Открытие образа","Opening disk image")
                case .ejecting:l("Извлечение образа","Ejecting image")
                case .copying:l("Проверка и копирование","Verify and copy")
                case .removing:l("Перенос в Корзину","Moving to Trash")
                default:l("Проверка приложения","App review")
            }
            append(.review,name,"app.badge")
        }
        if mac.brew.scanning {append(.brew,l("Чтение пакетов","Reading packages"),"shippingbox")}
    }
}

extension EdgeModel {
    var mayFloatActivity:Bool { running && !prefs.hideIslandContent && !mac.cleaning.active }
    func revealSummary(_ id:String?=nil) {
        guard deskSheet==nil,!suspended else {return}
        ai.showingExample=false
        background.openJobID=id
        background.presentSummary=true
        openAI()
    }
    func openActivity(_ route:ActivityRoute) {
        guard !suspended,deskSheet==nil else {return}
        switch route {
        case .job(let id):
            guard !ai.unavailable,ai.jobs.contains(where:{$0.id==id}) else {return}
            revealSummary(id)
        case .feed:revealSummary()
        case .step(let project,let step):
            guard !projects.storageUnavailable,
                  projects.book.projects.contains(where:{$0.id==project && $0.steps.contains(where:{$0.id==step})}) else {return}
            selectProject(project)
            openDesk()
            highlight(step)
        case .focus:page = .focus;onOpen?()
        case .file,.download:openTool(.watch)
        case .convert,.record,.media:openTool(.media)
        case .batch:openTool(.files)
        case .cleanup:openMac(.cleaner)
        case .review:openMac(.apps)
        case .brew:openMac(.brew)
        case .application(let id):
            if let app=background.watched.first(where:{$0.id==id}),app.exited==nil,!app.instance.isTerminated {
                _=app.instance.activate(options:[])
            } else {revealSummary()}
        }
    }

    func completeActivity(_ route:ActivityRoute) {
        guard !suspended,!prefs.hideIslandContent,!projects.storageUnavailable,
              case .step(let project,let id)=route,
              let live=projects.book.projects.first(where:{$0.id==project}),
              live.steps.contains(where:{$0.id==id && !$0.done && $0.due != nil}) else {return}
        if projects.edit(project, {p in
            guard let index=p.steps.firstIndex(where:{$0.id==id && !$0.done}) else {return}
            p.steps[index].done=true
            p.lastStep=id
        }) {
            background.cancel(route)
            if background.order==route {background.order=nil}
            post(.project,l("Задача выполнена","Task complete"))
        }
    }

    func gauge(for route:ActivityRoute)->GaugeValue? {
        guard running,!prefs.hideIslandContent,
              let value=liveActivity(language:prefs.language).first(where:{$0.id==route}),
              value.phase == .running || (route == .focus && value.phase == .waiting),
              let percent=value.percent,(0...100).contains(percent) else {return nil}
        return GaugeValue(title:value.title,fraction:Double(percent)/100)
    }
    func tryActivityOnEdge(_ item:ActivityRoute) {
        guard tryOn==nil,animating,deskSheet==nil,!ai.showingExample,gauge(for:item) != nil else {return}
        let current=prefs.design.perimeter
        var style=current.style == .progress ? current:PerimeterOptions.preset(.progress)
        style.source = .pinned
        style.behind=current.behind
        style.safeArea=current.safeArea
        background.previewOnEdge=item
        tryScene(edges:style)
    }
    func pinActivity(_ item:ActivityRoute) {
        guard !suspended,!prefs.hideIslandContent else {return}
        background.order=background.order==item ? nil:item
    }
}
