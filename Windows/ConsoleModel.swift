import SwiftUI
import AppKit
import Observation

enum ConsolePage:String,CaseIterable,Identifiable {
    case arrange,groups,mouse,hover,system,mixer,cooling,inspection,rules
    var id:String { rawValue }
    func name(_ ru:Bool)->String {
        switch self {
        case .arrange:ru ? "Раскладка":"Layouts"
        case .groups:ru ? "Наборы окон":"Window sets"
        case .mouse:ru ? "Мышь":"Mouse"
        case .hover:ru ? "Dock и фокус":"Dock & focus"
        case .system:ru ? "Поведение":"Behaviour"
        case .mixer:ru ? "Микшер":"App mixer"
        case .cooling:ru ? "Охлаждение":"Cooling"
        case .inspection:ru ? "Процессы":"Processes"
        case .rules:ru ? "Правила выхода":"Quit rules"
        }
    }
    var symbol:String {
        switch self {
        case .arrange:"rectangle.split.2x1"
        case .groups:"macwindow.on.rectangle"
        case .mouse:"computermouse"
        case .hover:"dock.rectangle"
        case .system:"switch.2"
        case .mixer:"slider.vertical.3"
        case .cooling:"fan"
        case .inspection:"waveform.path.ecg"
        case .rules:"power"
        }
    }
}

@Observable @MainActor
final class ConsoleModel {
    var page=ConsolePage.arrange
    var summaryShown=false
    let drive=DriveHealth()
    var pausedReadings=false
    var requestingFocus=false
    var needsActivation=false
    @ObservationIgnored private var startTask:Task<Void,Never>?
    @ObservationIgnored private var startID=UUID()
    enum Instrument {case network, fans, fanOnce, drive}
    // Called only by an explicit button press. A focus change never re-starts a reader.
    func request(_ kind:Instrument) {
        guard !requestingFocus else {return}
        pausedReadings=false;needsActivation=false
        if NSApp.isActive {start(kind);return}
        requestingFocus=true
        let token=UUID()
        startID=token
        NSApp.activate()
        startTask=Task { [weak self] in
            for _ in 0..<8 {
                guard !Task.isCancelled,self?.startID == token else {return}
                if NSApp.isActive {break}
                do {try await Task.sleep(for:.milliseconds(50))} catch {return}
            }
            guard let self,!Task.isCancelled,self.startID == token else {return}
            requestingFocus=false;startTask=nil
            guard NSApp.isActive else {needsActivation=true;return}
            start(kind)
        }
    }
    private func start(_ kind:Instrument) {
        guard NSApp.isActive else {pausedReadings=true;return}
        now=ProcessInfo.processInfo.systemUptime
        switch kind {
        case .network:traffic.show()
        case .fans:cooling.measure(repeating:true)
        case .fanOnce:cooling.measure(repeating:false)
        case .drive:if summaryShown {drive.read()}
        }
    }
    func cancelStart() {
        startID=UUID()
        startTask?.cancel(); startTask=nil
        requestingFocus=false;needsActivation=false
    }
    var readingHint:String? {
        if requestingFocus {return l("Жду активации окна…","Waiting for the window to become active…")}
        if needsActivation {
            return l("Выберите окно YSKlanet Windows и нажмите кнопку ещё раз. Замер не начался.",
                     "Activate YSKlanet Windows and select the reading again. Sampling did not start.")
        }
        if pausedReadings {
            return l("Замеры остановлены, когда окно потеряло фокус. Список приложений очищен. Для нового замера нажмите нужную кнопку.",
                     "Readings stopped when the window lost focus. The app list was cleared. Select a reading to start again.")
        }
        return nil
    }
    var onlySensors:Bool {
        !ordering.active && !headset.live && !tracking.active && !mixer.active && !wheel.running &&
            !hover.running && rules.idle==nil && rules.musicDeadline<=0 && inspector.selection==nil && !hover.gallery.shown
    }
    static let localeKey="YSKlanet.Windows.locale.v7"
    static func usesRussian(_ defaults:UserDefaults?,locales:[String])->Bool {
        if let value=defaults?.string(forKey:localeKey),["ru","en"].contains(value){return value=="ru"}
        return locales.first?.hasPrefix("ru") ?? true
    }
    #if CONTROL_TESTS
    var ru=usesRussian(nil,locales:Locale.preferredLanguages)
    #else
    var ru=usesRussian(.standard,locales:Locale.preferredLanguages) {
        didSet {if ru != oldValue {UserDefaults.standard.set(ru ? "ru":"en",forKey:Self.localeKey)}}
    }
    #endif
    var trusted=false
    var apps=[LocalApplication]()
    var screens=[NSScreen]()
    var chosen:LocalApplication?
    var displayID:UInt32=0
    var entries:[WindowIndex.Entry]=[]
    var index=0
    var gap=8
    var extended=false
    var canUndo=false
    var message=""
    var mouseMinutes=30
    var hoverMinutes=30
    var now:TimeInterval=ProcessInfo.processInfo.systemUptime
    var photoAccess=false
    var photoRequested=false
    var photoEnabled=false
    var capturingSelection:NSRunningApplication?
    var busy:Bool { traffic.live || cooling.live || ordering.active || headset.live || tracking.active || mixer.active || wheel.running || hover.running || rules.idle != nil || rules.musicDeadline>0 }
    var polling:Bool { busy || inspector.selection != nil || hover.gallery.shown }
    var count:Int {
        [traffic.live,cooling.live,ordering.active,wheel.running,hover.running,rules.idle != nil,rules.musicDeadline>0,tracking.active,headset.live].filter{$0}.count+mixer.strips.count
    }
    let mover=WindowMover()
    let sets=Arrangement()
    let wheel=WheelEngine()
    let hover=HoverDesk()
    let headset=HeadsetRule()
    let cooling=CoolingDesk()
    let ordering=SystemToggle(.ordering)
    let tracking=SystemToggle(.tracking)
    let mixer=Mixer()
    let inspector=AppInspector()
    let traffic=TrafficMonitor()
    var roster=QuitRoster<LocalApplication>()
    let rules=ExitRules()
    private var lastTick=0.0
    var screen:NSScreen? { screens.first(where:{DisplayMap.id($0)==displayID}) }
    var entry:WindowIndex.Entry? { entries.indices.contains(index) ? entries[index]:nil }
    func l(_ r:String,_ e:String)->String {ru ? r:e}
    func refresh(readWindows:Bool=false) {
        #if CONTROL_PREVIEWS
        screens=NSScreen.screens
        displayID=screens.first.map(DisplayMap.id) ?? 0
        #else
        trusted=mover.trusted
        apps=LocalApplication.choices()
        screens=NSScreen.screens
        if screen==nil {displayID=screens.first.map(DisplayMap.id) ?? 0}
        if let chosen,!apps.contains(chosen) {self.chosen=nil;entries=[];index=0}
        if photoRequested {photoAccess=CGPreflightScreenCaptureAccess()}
        if readWindows || !trusted {updateEntries()}
        if !trusted && (wheel.running || hover.running || rules.idle != nil) {wheel.stop();hover.stop();rules.stopIdle()}
        #endif
    }
    func updateEntries() {
        index=0;message=""
        if trusted,let app=chosen?.owner, !app.isTerminated {entries=WindowIndex.list(app,limit:24)}
        else {entries=[]}
    }
    func begin() {
        wheel.onButton={ [weak self] action,app in self?.button(action,app) }
        refresh()
    }
    func requestAX() {
        mover.showPermissionPrompt()
        refresh(readWindows:true)
    }
    func askForPreviews() {
        photoRequested=true
        photoAccess=CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        if photoAccess {photoEnabled=true}
    }
    func clear(preserveHeadset:Bool=false) {
        summaryShown=false
        stopAll(preserveHeadset:preserveHeadset)
        sets.clear();entries=[];chosen=nil;wheel.scope=nil;wheel.exceptions=WheelExceptions()
        inspector.select(nil);roster.clear();message=""
        capturingSelection=nil;photoEnabled=false
    }
    func stopAll(preserveHeadset:Bool=false) {
        cancelStart();drive.clear();pausedReadings=false
        traffic.stop()
        cooling.stop()
        if !preserveHeadset {headset.clear()}
        wheel.stop();hover.stop();rules.stop();mixer.stop();tracking.stop();ordering.stop()
        NSApp.dockTile.badgeLabel=nil
    }
    func tick() {
        let t=ProcessInfo.processInfo.systemUptime
        hover.tick(t)
        if t>=lastTick+0.5 {
            lastTick=t
            wheel.monitor(t)
            rules.tick(t);inspector.update(t);mixer.tick(t);tracking.tick(t);ordering.tick(t);headset.tick()
            now=t
            let label=busy ? "\(count)":nil
            if NSApp.dockTile.badgeLabel != label {NSApp.dockTile.badgeLabel=label}
            if busy && trusted && !AXIsProcessTrusted() {
                wheel.stop();hover.stop();rules.stopIdle();trusted=false
            }
        }
    }
    func remaining(_ deadline:TimeInterval)->String {
        let seconds=max(0,Int(ceil(deadline-max(0,now))))
        return String(format:"%02d:%02d",seconds/60,seconds%60)
    }
    func button(_ action:WheelButtonAction,_ app:NSRunningApplication) {
        guard app.isActive,app != .current,!app.isTerminated,mover.trusted else {return}
        switch action {
        case .standard:break
        case .back,.forward:wheel.blockedHistory = !HistoryMenu.perform(app,back:action == .back)
        case .previousApp: _=wheel.previous(app)?.activate()
        case .cycle: _=WindowIndex.cycle(app)
        case .overview: hover.ru=ru;hover.overview(app)
        case .minimizeApp: _=app.hide()
        case .left,.right,.maximize:
            guard let before=try? mover.capture(app),
                  let rect=try? DisplayMap.flip(before.original),let display=DisplayMap.best(rect) else {return}
            do {
                _=try mover.move(app,destination:display,
                    layout:action == .left ? .left:action == .right ? .right:.full,gap:CGFloat(gap))
            } catch { warn(error) }
            canUndo=mover.canUndo
        }
    }
    func place(_ layout:WindowLayout) {
        guard let entry,let target=screen,let app=chosen,entry.app==app.owner else {return}
        do {
            let exact = try mover.move(entry.app,destination:target,layout:layout,gap:CGFloat(gap),specific:entry.element)
            message = exact ? l("Готово. Перемещение можно отменить.","Done. You can undo the move.") :
                l("Программа уточнила размер окна.","The app adjusted the frame.")
        } catch {warn(error)}
        canUndo=mover.canUndo
    }
    func undo() {
        do {try mover.undo();message=l("Исходное положение запрошено.","Original frame requested.")}
        catch {warn(error)}
        canUndo=mover.canUndo
    }
    func warn(_ error:Error) {
        message=switch error {
        case WindowMover.Failure.noPermission:l("Разрешите управление окнами в macOS.","Allow Accessibility in macOS.")
        case WindowMover.Failure.fixed:l("Это окно нельзя изменить. Выберите обычное окно.","Choose a resizable standard window.")
        case WindowMover.Failure.lost:l("Окно или экран больше недоступны.","Window or display no longer available.")
        default:l("Окно не ответило. Обновите список.","Window did not respond. Refresh the list.")
        }
    }
}
