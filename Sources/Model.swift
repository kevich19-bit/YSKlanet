import AppKit
import Observation
import OSLog

enum Page: CaseIterable {
    case home, desk, workbench, mac, ai, style, scenes, weather, edges, pointer, island, gestures, focus, monitor, settings
}

@MainActor @Observable
final class EdgeModel {
    static let markKey="YSKlanet.interfaceMark.v7"
    var mark:StudioMark {
        didSet {
            guard oldValue != mark else {return}
            defaults?.set(mark.rawValue,forKey:Self.markKey)
            onSettingsChanged?()
        }
    }
    static let coverKey="YSKlanet.presentation.v7"
    private(set) var presenting=false
    @ObservationIgnored var pendingCommand:(epoch:UUID,perform:@MainActor ()->Void)?
    @ObservationIgnored var onConceal:(()->Void)?
    var canUsePersonalUI:Bool {!suspended && !presenting}
    func requestPresentation() {
        guard canUsePersonalUI else {return}
        onConceal?()
    }
    func concealPersonalUI()->Bool {
        guard canUsePersonalUI,deskSheet==nil,!mac.cleaning.active,!work.live.busy,work.media.state != .capture else {return false}
        // Store only the safety latch. Contents, window visibility and previous
        // overlay state are session-only. An unexpected relaunch stays closed.
        defaults?.set(true,forKey:Self.coverKey)
        presenting=true
        overview.reset()
        fileSession=UUID()
        pendingCommand=nil
        ai.dismissAlerts()
        finderRequest=nil
        notice=nil
        mac.mirror.stop()
        profiles.setReady(false)
        projects.flush()
        return true
    }
    func leavePresentation() {
        guard presenting,!suspended else {return}
        presenting=false
        defaults?.removeObject(forKey:Self.coverKey)
        profiles.setReady(true)
        ai.dismissAlerts()
    }
    static let welcomeKey="YSKlanet.welcome.v7"
    private(set) var offerWelcome=false
    func finishWelcome() {
        offerWelcome=false
        defaults?.set(true,forKey:Self.welcomeKey)
    }
    static let legacyKey = "Edge.preferences.v1"
    static let previousKey = "Edge.preferences.v2"
    static let v3Key = "YSKlanet.preferences.v3"
    static let v4Key = "YSKlanet.preferences.v4"
    static let preferencesKey = "YSKlanet.preferences.v5"
    static let restoreKey="YSKlanet.focus.resume.v5"
    static let rememberKey="YSKlanet.focus.save.v5"
    var rememberTimer:Bool {
        didSet {
            guard oldValue != rememberTimer else {return}
            defaults?.set(rememberTimer,forKey:Self.rememberKey)
            checkpointTimer()
        }
    }
    let profiles:WorkProfiles
    let mac:MacDesk
    let economy=Economy()
    let background=BackgroundDesk()
    let work=Workbench()
    let projects: ProjectStore
    let ai: AIHub
    var deskSheet: DeskSheet?
    var notice: String?
    var savingExports=0
    @ObservationIgnored var fileSession=UUID()
    private(set) var taskDrafts=[UUID:String]()
    func holdDraft(_ text:String,for id:UUID,session:UUID) {
        guard session==fileSession,canUsePersonalUI,project.id==id else {return}
        if text.isEmpty {taskDrafts.removeValue(forKey:id);return}
        guard text.count<=240,text.utf8.count<=1920 else {
            flash(l("До 240 знаков. Длинный текст можно сохранить в заметке.","Up to 240 characters. Use the note for longer text."))
            return
        }
        taskDrafts[id]=text
    }
    func tidyDrafts(clear:Bool=false) {
        if clear {taskDrafts.removeAll();return}
        guard !taskDrafts.isEmpty else {return}
        let kept=Set(projects.book.list.map(\.id))
        taskDrafts=taskDrafts.filter{kept.contains($0.key)}
    }
    @discardableResult
    func finishDraft(_ id:UUID,session:UUID)->Bool {
        guard session==fileSession,canUsePersonalUI,project.id==id,
              let value=taskDrafts[id],project.steps.count<120,!CleanInput.title(value,max:240).isEmpty,
              projects.edit(id,{$0.add(value)}) else {return false}
        taskDrafts.removeValue(forKey:id)
        return true
    }
    var highlightedTask: UUID?
    var pendingRestore: ProjectRestore?
    @ObservationIgnored var restoreExpiry: Task<Void,Never>?
    @ObservationIgnored var highlightExpiry: Task<Void,Never>?
    var activeTimerProject: UUID?
    private var creditedTime = 0
    @ObservationIgnored var clearNotice: Task<Void, Never>?
    @ObservationIgnored var onTurn: ((Int, Bool) -> Void)?
    @ObservationIgnored var onTransit: (() -> Void)?
    @ObservationIgnored var onPad: (() -> Void)?
    @ObservationIgnored var onWheel: (() -> Void)?

    static let oldLooksKey = "Edge.looks.v2"
    static let v4LooksKey = "YSKlanet.looks.v4"
    static let looksKey = "YSKlanet.looks.v5"
    private(set) var looks: [SavedLook?] = SavedLook.empty
    private(set) var lastGesture: GestureStep?
    private(set) var lastAction: GestureAction = .none
    private(set) var gestureCount = 0
    var gaze = CGPoint(x:0.5,y:0.5)
    private var currentSlot: Int?
    private var currentStarter: Starter?
    var undoScene: Preferences?
    var page: Page = .home {
        didSet {
            if oldValue == .mac && page != .mac {mac.mirror.stop()}
            guard page != oldValue, settingsVisible else { return }
            if page == .home || page == .monitor || page == .workbench {invalidateMeterDeadline()}
            turn((Page.allCases.firstIndex(of: page) ?? 0) > (Page.allCases.firstIndex(of: oldValue) ?? 0) ? 1 : -1)
        }
    }
    var prefs: Preferences {
        didSet {
            guard prefs != oldValue else { return }
            if !prefs.metrics && oldValue.metrics {overview.reset()}
            if prefs.hideIslandContent && !oldValue.hideIslandContent {overview.clearFolder()}
            if prefs.language != oldValue.language {ai.language=prefs.language}
            if prefs.hideIslandContent || !prefs.island {endPreview()}
            if prefs.hideIslandContent {mac.feed.clear(); background.clear();projects.dropDeadlines();ai.dismissAlerts();ai.clearChanges()}
            persist()
            let next = prefs.resolved(on: date)
            if baseTheme != next { baseTheme = next }
            onSettingsChanged?()
        }
    }
    private var baseTheme:Theme
    var theme:Theme {workProfile?.theme ?? baseTheme}
    private(set) var timer = SessionTimer()
    private(set) var date = Date()
    private(set) var seconds = 0.0
    private(set) var meter = MeterReading()
    private(set) var history = [MeterReading]()
    private let sleepControl = StayAwakeSession(driver: PreventIdleSleep())
    var companion = false
    var systemReduced = false
    var lowPower = false
    private(set) var heatPolicy=ThermalPolicy()
    var thermal:ProcessInfo.ThermalState {heatPolicy.level}
    var thermalLimit:Bool {heatPolicy.limited}
    var earlyThermalPause:Bool {mac.choices.earlyThermalPause==true}
    func preferEarlyPause(_ enabled:Bool,at now:ContinuousClock.Instant = .now) {
        guard earlyThermalPause != enabled else {return}
        mac.choices.earlyThermalPause=enabled ? true:nil
        readThermal(thermal,at:now)
        onSettingsChanged?()
    }
    func readThermal(_ next:ProcessInfo.ThermalState,at now:ContinuousClock.Instant = .now) {
        let updated=heatPolicy.reading(next,early:earlyThermalPause,at:now)
        guard updated != heatPolicy else {return}
        let limited=thermalLimit
        heatPolicy=updated
        if thermalLimit && !limited {
            post(.temperature,l("Из-за нагрева Mac эффекты приостановлены.","Visual effects paused due to thermal pressure."))
        } else if limited && !thermalLimit {
            post(.temperature,l("Ограничение по нагреву снято.","Thermal limit lifted."))
        }
    }
    var paused = false
    var suspended = false
    var finderRequest:FinderRequest?
    private func endPreview() {
        if work.live.purpose == .preview,work.live.busy {work.live.stop()}
    }
    var expanded = false {didSet {if !expanded {endPreview()}}}
    var pinned = false {didSet {if !pinned {endPreview()}}}
    var islandPage = 0 {didSet {if islandPage != 7 {endPreview()}}}
    var islandDirection = 1
    var monthOffset = 0
    private(set) var tryOn: TryOn?
    var trialSeconds: Int { tryOn?.remaining(at: seconds) ?? 0 }
    var panelHeader: CGFloat = 34
    var floating = true
    var displayName = ""
    var settingsVisible = false
    // A covered window can still own a recording. Only gate its visual work.
    var settingsOccluded = false
    var settingsExposed:Bool {
        EnergyPolicy.shouldRefreshWindow(shown:settingsVisible,occluded:settingsOccluded)
    }
    var passiveHome:Bool {
        EnergyPolicy.passiveHome(visibleHome:settingsExposed && page == .home,
                                 active:NSApp?.isActive ?? true,quick:mac.quickVisible,expanded:expanded && running)
    }
    func invalidateMeterDeadline() {
        nextSample=0
        work.invalidateReadoutDeadlines()
    }

    @ObservationIgnored var onSettingsChanged: (() -> Void)?
    @ObservationIgnored var onExpand: ((Bool) -> Void)?
    @ObservationIgnored var onFinish: (() -> Void)?
    let overview=OverviewStore()
    @ObservationIgnored var onOverview:(()->Void)?
    @ObservationIgnored var onOpen: (() -> Void)?
    @ObservationIgnored var onQuit: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var meters = MacMeters()
    @ObservationIgnored private let clock = ClockSource()
    @ObservationIgnored private var nextSample = 0.0

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        mark=defaults?.string(forKey:Self.markKey).flatMap(StudioMark.init(rawValue:)) ?? .fold
        presenting=defaults?.bool(forKey:Self.coverKey) == true
        rememberTimer=defaults?.object(forKey:Self.rememberKey) as? Bool ?? true
        profiles=WorkProfiles(defaults:defaults)
        mac=MacDesk(defaults:defaults)
        ai = AIHub(defaults:defaults)
        let previous = defaults?.data(forKey:Self.previousKey) ?? defaults?.data(forKey:Self.legacyKey)
        let legacy = defaults?.data(forKey:Self.v4Key) ?? defaults?.data(forKey:Self.v3Key) ?? previous
        let stored = defaults?.data(forKey:Self.preferencesKey) ?? legacy
        let decoded = Preferences.decode(stored)
        if stored != nil, decoded == nil { edgeLog.warning("Rejected invalid preferences") }
        let preferences = decoded ?? Preferences()
        projects = ProjectStore(language: preferences.language, persistent: defaults === UserDefaults.standard)
        prefs = preferences
        baseTheme = preferences.resolved(on: Date())
        offerWelcome = defaults != nil && stored==nil && !projects.hadSavedBook &&
            !projects.storageUnavailable && defaults?.bool(forKey:Self.welcomeKey) != true
        ai.language=preferences.language
        mac.projects=projects
        timer.reset(minutes: preferences.focusMinutes)
        if let saved=defaults?.data(forKey:Self.restoreKey) {
            if rememberTimer,timer.recover(saved,minutes:preferences.focusMinutes) {
                creditedTime=Int(timer.elapsed(0))
            } else {defaults?.removeObject(forKey:Self.restoreKey)}
        }
        looks = SavedLook.decode(defaults?.data(forKey:Self.looksKey) ?? defaults?.data(forKey:Self.v4LooksKey) ?? defaults?.data(forKey:Self.oldLooksKey))
        profiles.changed={ [weak self] in self?.onSettingsChanged?() }
        ai.allowChanges = { [weak self] in
            guard let self else {return false}
            return self.running && !self.prefs.hideIslandContent
        }
    }

    private func persist() {
        let stable = tryOn?.restored(prefs) ?? prefs
        if let data = try? JSONEncoder().encode(stable) { defaults?.set(data, forKey: Self.preferencesKey) }
        else { edgeLog.error("Could not encode preferences") }
    }

    func tryScene(edges:PerimeterOptions?=nil) {
        guard tryOn == nil, running else { return }
        seconds = clock.now
        let plan = TryOn(prefs: prefs, now: seconds,edges:edges)
        tryOn = plan
        prefs = plan.proposed
    }

    func endTrial(keep: Bool) {
        guard let plan = tryOn else { return }
        tryOn = nil
        if let route=background.previewOnEdge {
            if keep,prefs.design.perimeter.style == .progress,prefs.design.perimeter.source == .pinned,
               gauge(for:route) != nil {background.order=route}
            background.previewOnEdge=nil
        }
        if keep { persist() } else { prefs = plan.restored(prefs) }
    }

    func changeIslandPage(by offset: Int) {
        let page = (islandPage + offset % 8 + 8) % 8
        showIslandPage(page, direction: offset)
    }

    func showIslandPage(_ page: Int, direction: Int? = nil) {
        guard (0..<8).contains(page), page != islandPage else { return }
        islandDirection = (direction ?? (page - islandPage)) > 0 ? 1 : -1
        islandPage = page
        monthOffset = 0
        turn(islandDirection)
    }

    func turn(_ direction: Int, vertical: Bool = false) {
        let edge=prefs.design.perimeter
        guard animating, prefs.design.turn != .off || (edge.enabled && edge.pulse) else { return }
        onTurn?(direction < 0 ? -1 : 1, vertical)
    }

    var timerQuiet: Bool { prefs.silenceMotion && timer.phase == .running }
    var motion: Bool { workProfile?.quiet != true && !reducedLoad && !systemReduced && !prefs.reduceMotion && !(lowPower && prefs.conserveEnergy) && !timerQuiet }
    var running: Bool { !paused && canUsePersonalUI }
    var animating: Bool { motion && running && !mac.cleaning.active }
    var text: String { SessionTimer.format(timer.seconds(seconds)) }
    var timeOfDay: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    var awakeRemaining: String {
        if awakeIssue == .stopFailed { return l("Ошибка", "Error") }
        switch sleepControl.mode {
        case .indefinite: return "∞"
        case .until(let date):
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            return l("до ", "until ") + String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        case .minutes:
            guard let end = sleepControl.end else { return "" }
            return SessionTimer.format(Int(max(0, end - seconds).rounded(.up)))
        case nil: return ""
        }
    }
    var isAwake: Bool { sleepControl.mode != nil }
    var awakeMode: StayAwakeSession.Mode? { sleepControl.mode }
    var awakeIssue: StayAwakeSession.Issue? { sleepControl.issue }
    var awakeFailed: Bool { awakeIssue != nil }
    var awakeBatteryWarning: Bool { sleepControl.batteryWarning }

    func l(_ russian: String, _ english: String) -> String {
        prefs.language == .ru ? russian : english
    }

    func beat(force: Bool = false) {
        economy.tick()
        if let until=heatPolicy.resumeAt,ContinuousClock.now>=until {
            readThermal(ProcessInfo.processInfo.thermalState)
            onSettingsChanged?()
        }
        if let request=finderRequest,!request.valid() || prefs.hideIslandContent {finderRequest=nil}
        let now = clock.now
        if timer.phase == .running || sleepControl.end != nil || force || tryOn != nil { seconds = now }
        if tryOn != nil && (trialSeconds == 0 || suspended) { endTrial(keep: false) }
        if timer.tick(now) {
            creditFocus()
            checkpointTimer()
            if prefs.silenceMotion { onSettingsChanged?() }
            if prefs.chime && canUsePersonalUI { NSSound(named: "Glass")?.play() }
            if canUsePersonalUI { post(.focus,l("Время вышло","Time is up"));onFinish?() }
        }
        if timer.phase == .running && Int(timer.elapsed(now)) >= creditedTime + 30 {
            creditFocus()
            checkpointTimer()
        }
        let wallTime = Date()
        checkAwake(at: now, wallTime: wallTime)
        if force || !Calendar.current.isDate(date, equalTo: wallTime, toGranularity: .minute) {
            date = wallTime
            ai.expireChanges(wallTime)
            let activeTheme = prefs.resolved(on: date)
            if baseTheme != activeTheme { baseTheme = activeTheme; onSettingsChanged?() }
        }
        guard !suspended else { return }
        guard force || now >= nextSample else { return }
        let widget = prefs.compactWidget ?? .charge
        let visibleMeter = running && prefs.island && (expanded || (widget != .eyes && widget != .logo))
        let foreground = (settingsExposed && (page == .monitor || page == .home)) || mac.showingStats || (expanded && running)
        if prefs.metrics, let rate = EnergyPolicy.meterInterval(overview:foreground,
            menu:mac.needsMeter,island:visibleMeter || settingsExposed,reduced:reducedLoad,lowPower:lowPower,passive:passiveHome) {
            let reading = meters.sample()
            meter = reading
            if history.count >= 60 { history.removeFirst() }
            history.append(reading)
            nextSample=now+rate
        } else {
            if !history.isEmpty { history = []; meter = MeterReading(); meters = MacMeters() }
            nextSample = now + 5
        }
    }

    #if EDGE_PREVIEWS
    var previewTime: Double?
    // Public documentation uses illustrative values independent of the test Mac.
    func fixtureForScreenshots() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 18, minute: 24)) ?? date
        baseTheme = prefs.resolved(on: date)
        let pages=MemoryPages(active:530_000,wired:220_000,compressed:130_000,pageSize:16384,total:34_359_738_368)
        meter = MeterReading(cpu: 12, memory: 42, battery: 86, pluggedIn: false, freeGB: 162.8,pages:pages)
        history = (0..<60).map { index in
            var point = meter
            let i = Double(index)
            point.cpu = index == 59 ? 12 : 20 + 10 * sin(i * 0.6) + 8 * sin(i * 0.27)
            point.memory = index == 59 ? 42 : 40 + 3 * cos(i * 0.24)
            return point
        }
    }
    #endif

    func choose(_ theme: Theme) { profiles.clearCurrent();prefs.select(theme) }

    func applyStarter(_ starter: Starter) {
        endTrial(keep: false)
        undoScene = prefs
        var next = prefs
        starter.apply(to: &next)
        currentStarter = starter
        prefs = next
    }

    func undoLook() {
        guard let original = undoScene else { return }
        endTrial(keep: false)
        var next = prefs
        SavedLook(original, active: original.selected).apply(&next)
        next.design = original.design
        next.calendar = original.calendar
        next.island = original.island
        prefs = next
        undoScene = nil
    }

    func saveLook(_ slot: Int, remove: Bool = false) {
        guard looks.indices.contains(slot) else { return }
        let title = looks[slot]?.title
        looks[slot] = remove ? nil : SavedLook(prefs, active: baseTheme)
        looks[slot]?.title = title
        persistLooks()
    }

    func rename(_ slot:Int, as title:String) {
        guard looks.indices.contains(slot), looks[slot] != nil else { return }
        looks[slot]?.title = SavedLook.safeTitle(title)
        persistLooks()
    }

    private func persistLooks() {
        if let data = try? JSONEncoder().encode(looks), data.count <= 24_576 {
            defaults?.set(data, forKey: Self.looksKey)
        }
    }

    func recall(_ slot: Int) {
        guard looks.indices.contains(slot), let saved = looks[slot] else { return }
        endTrial(keep: false)
        undoScene = prefs
        currentSlot = slot
        saved.apply(&prefs)
    }

    func risingSnow(toggle: Bool = false) {
        endTrial(keep: false)
        var next = prefs
        let up = next.design.wind == .up && next.design.particle == .snow && next.weather
        next.weather = !(toggle && up)
        next.design.particle = .snow
        next.design.wind = .up
        next.design.drift = 0.06
        prefs = next
    }

    func handle(_ step: GestureStep, haptic: Bool = true) {
        guard prefs.gestures.enabled, canUsePersonalUI else { return }
        let action = prefs.gestures[step.kind]
        lastGesture = step
        lastAction = action
        gestureCount &+= 1
        let delta = step.direction >= 0 ? 1 : -1
        let change = Double(delta) * 0.10
        switch action {
        case .projects:
            cycleProject(delta)
            showIslandPage(4, direction: delta)
            setExpanded(true)
        case .search: openDesk(.palette)
        case .shelf:
            showIslandPage(5)
            setExpanded(true)
        case .transit: follow(.transit)
        case .agenda: follow(.agenda)
        case .clipboard: follow(.clipboard)
        case .nextTrack: work.music.step(delta)
        case .transport: work.music.toggle()
        case .catalog: openMac(.catalog)
        case .mirror: follow(.mirror)
        case .feed: follow(.feed)
        case .batch: follow(.batch)
        case .hideContent: prefs.hideIslandContent=true
        case .memo: onPad?()
        case .wheel: onWheel?()
        case .sample: sampleColor()
        case .focus: startTimer()
        case .pages:
            changeIslandPage(by: delta)
            setExpanded(true)
        case .expand: setExpanded(step.kind.single ? !expanded : delta > 0)
        case .scale:
            let position = Scale.allCases.firstIndex(of: prefs.scale) ?? 1
            prefs.scale = Scale.allCases[min(Scale.allCases.count - 1, max(0, position + delta))]
        case .theme: choose(theme.moving(delta))
        case .accent: prefs.design.accent = prefs.design.accent.shifted(delta)
        case .direction: prefs.design.wind = prefs.design.wind.shifted(delta)
        case .density: prefs.density = (prefs.density + change).limited(0.1...1, fallback: 0.5)
        case .trail: prefs.pointer = prefs.pointer.shifted(delta)
        case .size: prefs.design.size = (prefs.design.size + change).limited(0.1...1, fallback: 0.5)
        case .palette:
            if !theme.custom { choose(.mist) }
            let colors = prefs.design.palette
            let current = PaletteSet.allCases.first { $0.custom.first == colors.first && $0.custom.second == colors.second }
            prefs.design.palette.recolor((current ?? .deep).shifted(delta))
        case .angle:
            if !theme.custom { choose(.contour) }
            let next = prefs.design.palette.angle + Double(delta) / 24
            prefs.design.palette.angle = (next+1).truncatingRemainder(dividingBy:1)
        case .transition: prefs.design.transition = prefs.design.transition.shifted(delta)
        case .scene:
            let first: Starter = delta > 0 ? .office : .bloom
            applyStarter(currentStarter?.shifted(delta) ?? first)
        case .stored:
            let slots = looks.indices.filter { looks[$0] != nil }
            guard !slots.isEmpty else { return }
            let start = currentSlot.flatMap { slots.firstIndex(of:$0) } ?? (delta > 0 ? -1 : 0)
            recall(slots[(start + delta + slots.count) % slots.count])
        case .spotlight: prefs.design.spotlight.toggle()
        case .particles: prefs.weather.toggle()
        case .background: prefs.desktop.toggle()
        case .toggleSnow: risingSnow(toggle: true)
        case .pin:
            guard prefs.island, running else { return }
            setExpanded(true)
            pinned.toggle()
        case .pauseEffects: togglePause()
        case .tools: workIsland()
        case .mix: openTool(.audio)
        case .media: openTool(.media)
        case .outputs: openTool(.watch)
        case .switchApps: openTool(.windows)
        case .settings:
            page = .island
            onOpen?()
        case .none: return
        }
        if prefs.gestures.haptic && haptic {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func setExpanded(_ value: Bool) {
        guard prefs.island, running else { return }
        if !value { pinned = false; monthOffset = 0 }
        guard value != expanded else { return }
        expanded = value
        if value {invalidateMeterDeadline()}
        onExpand?(value)
    }

    func togglePause() {
        endTrial(keep: false)
        paused.toggle()
        if paused {work.shade.clear();work.live.stop();background.closePanel?();ai.dismissAlerts()}
        onSettingsChanged?()
    }

    func creditFocus() {
        guard let id = activeTimerProject else { return }
        let passed = Int(timer.elapsed(clock.now))
        let total = timer.mode == .countdown ? min(passed,timer.length) : passed
        let delta = max(0, total - creditedTime)
        if delta > 0 {
            projects.edit(id) { $0.focusSeconds = min(315_360_000, $0.focusSeconds + delta) }
            creditedTime = total
        }
    }

    func checkpointTimer() {
        guard let defaults else {return}
        if rememberTimer,let data=timer.checkpoint(at:clock.now) {
            defaults.set(data,forKey:Self.restoreKey)
        } else if defaults.object(forKey:Self.restoreKey) != nil {
            defaults.removeObject(forKey:Self.restoreKey)
        }
    }

    func startTimer() {
        seconds = clock.now
        if timer.phase == .running { creditFocus() }
        else { activeTimerProject = project.id; creditedTime = timer.phase == .finished ? 0 : Int(timer.elapsed(seconds)) }
        timer.toggle(seconds)
        checkpointTimer()
        if prefs.silenceMotion { onSettingsChanged?() }
    }

    func resetTimer(_ minutes: Int? = nil, mode: SessionTimer.Mode? = nil) {
        creditFocus()
        activeTimerProject = nil
        creditedTime = 0
        if let minutes { prefs.focusMinutes = min(180, max(1, minutes)) }
        timer.reset(minutes: prefs.focusMinutes, mode: mode ?? timer.mode)
        checkpointTimer()
        if prefs.silenceMotion { onSettingsChanged?() }
        seconds = clock.now
    }

    func setAwake(minutes: Int) {
        setAwake(.minutes(minutes))
    }

    func setAwake(_ mode: StayAwakeSession.Mode) {
        seconds = clock.now
        let wallTime = Date()
        sleepControl.start(mode, at: seconds, wallTime: wallTime)
        checkAwake(at: seconds, wallTime: wallTime)
    }

    private func checkAwake(at now: TimeInterval, wallTime: Date) {
        if sleepControl.tick(at: now, wallTime: wallTime) {
            post(.focus, l("Mac на батарее. Режим «Не давать Mac уснуть» включён без ограничения времени.",
                           "On battery. Keep Mac awake is on indefinitely."))
        }
    }

    func stopAwake() {
        sleepControl.stop(at: clock.now)
    }

    func reset() {
        overview.reset()
        economy.end()
        profiles.clear()
        mark = .fold
        ReadingStyle.shared.reset()
        work.frameKey.disable();work.inputKey.disable();work.keys.disable()
        background.clear()
        mac.restoreDefaults()
        readThermal(thermal)
        endTrial(keep: false)
        stopAwake()
        work.live.stop();work.shade.clear()
        paused = false
        pinned = false
        expanded = false
        islandPage = 0
        prefs = Preferences()
        persist()
        lastGesture = nil
        gestureCount = 0
        currentSlot = nil
        currentStarter = nil
        undoScene = nil
        resetTimer(mode: .countdown)
        rememberTimer=true
        page = .home
        invalidateMeterDeadline()
        onSettingsChanged?()
    }
}
