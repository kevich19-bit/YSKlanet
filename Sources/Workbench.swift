import AppKit
import Observation
import UniformTypeIdentifiers
import Carbon.HIToolbox

enum WorkTool:String,CaseIterable,Identifiable {
    case windows,media,watch,audio,player,devices,files
    var id:String {rawValue}
    var symbol:String {
        switch self {
        case .windows:"macwindow.on.rectangle"
        case .media:"film"
        case .watch:"arrow.down.circle"
        case .audio:"speaker.wave.2"
        case .player:"play.circle"
        case .devices:"cable.connector"
        case .files:"doc.on.clipboard"
        }
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .windows:ru ? "Окна":"Windows"
        case .media:ru ? "Медиа":"Media"
        case .watch:ru ? "Экспорт":"Exports"
        case .audio:ru ? "Звук":"Sound"
        case .player:ru ? "Плеер":"Player"
        case .devices:ru ? "Устройства":"Devices"
        case .files:ru ? "Файлы":"Files"
        }
    }
    var keywords:String {
        switch self {
        case .windows:"окна приложение переключить разложить раскладка switch layout desktop hide скрыть"
        case .media:"видео кадр частота снимок текст распознать OCR capture frame video image screenshot просмотр запись окна live record"
        case .watch:"отслеживать загрузка рендер render download export watch"
        case .audio:"громкость выход наушники микрофон headphones microphone priority volume"
        case .player:"музыка очередь субтитры lyrics captions player"
        case .devices:"заряд мышь клавиатура аксессуары GPU сеть монитор яркость затемнение dim display brightness traffic monitor battery"
        case .files:"файл перенос переименовать буфер обмена очистить форматирование clipboard rename move text"
        }
    }
}

// Each opt-in symbolic shortcut has an independent session and collision state.
// Only the matching Carbon ID reaches its callback. No global key event stream.
@Observable @MainActor
final class HotPanel {
    enum Purpose:UInt32,CaseIterable {
        case switcher=4, quietInput=5, chooseWindow=6
        var key:UInt32 {
            switch self {
            case .switcher:UInt32(kVK_Space)
            case .quietInput:UInt32(kVK_ANSI_M)
            case .chooseWindow:UInt32(kVK_ANSI_5)
            }
        }
        var flags:UInt32 {self == .switcher ? UInt32(controlKey | shiftKey):UInt32(controlKey | optionKey)}
        var label:String {
            switch self {case .switcher:"⌃⇧Space";case .quietInput:"⌃⌥M";case .chooseWindow:"⌃⌥5"}
        }
    }
    let purpose:Purpose
    init(_ purpose:Purpose = .switcher) {self.purpose=purpose}
    private(set) var registered=false
    private(set) var unavailable=false
    @ObservationIgnored private var token:EventHotKeyRef?
    @ObservationIgnored private var handler:EventHandlerRef?
    @ObservationIgnored var show:(()->Void)?
    func enable() {
        guard token==nil else {return}
        let hot=EventHotKeyID(signature:0x59534b34,id:purpose.rawValue)
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status=InstallEventHandler(GetApplicationEventTarget(),{_,event,ptr in
            guard let event,let ptr else {return OSStatus(eventNotHandledErr)}
            var received=EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                    nil,MemoryLayout<EventHotKeyID>.size,nil,&received)==noErr,
                  received.signature==0x59534b34 else {return OSStatus(eventNotHandledErr)}
            let code=received.id
            return MainActor.assumeIsolated {
                let controller=Unmanaged<HotPanel>.fromOpaque(ptr).takeUnretainedValue()
                guard controller.registered,controller.purpose.rawValue==code else {return OSStatus(eventNotHandledErr)}
                controller.show?()
                return noErr
            }
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard status==noErr,
              RegisterEventHotKey(purpose.key,purpose.flags,hot,GetApplicationEventTarget(),0,&token)==noErr
        else {disable();unavailable=true;return}
        registered=true;unavailable=false
    }
    func disable() {
        registered=false;unavailable=false
        if let token {UnregisterEventHotKey(token);self.token=nil}
        if let handler {RemoveEventHandler(handler);self.handler=nil}
    }
    isolated deinit {disable()}
}

@MainActor @Observable
final class Workbench {
    var tab:WorkTool = .windows
    let apps=AppSwitcher()
    let audio=SoundDesk()
    let devices=PeripheralDesk()
    let shade=DisplayShade()
    let media=MediaDesk()
    let live=WindowSession()
    let exports=ExportDesk()
    let conversion=LocalExport()
    let clips=ClipDesk()
    let files=FileDesk()
    let batch=BatchDesk()
    let music=ListeningDesk()
    let transit=TransitShelf()
    let keys=HotPanel()
    let inputKey=HotPanel(.quietInput)
    let frameKey=HotPanel(.chooseWindow)
    var search=""
    var perProject=false
    var confirmQuit=true
    var launchError=false
    var autoQuit=false
    @ObservationIgnored weak var mainWindow:NSWindow?
    @ObservationIgnored var alert:(()->Void)?
    @ObservationIgnored private var nextRoutes=0.0
    @ObservationIgnored private var nextDevices=0.0
    @ObservationIgnored private var nextSample=0.0
    @ObservationIgnored private var lastApps=0.0
    @ObservationIgnored private var conversionState=LocalExport.State.idle
    @ObservationIgnored private var suspended=false
    var hasWork:Bool {
        transit.active || live.busy || conversion.active || exports.live || !music.queue.isEmpty ||
        !clips.draft.isEmpty || files.undo != nil || batch.undo != nil || batch.writing ||
        media.busy || media.adjusted || media.summary?.kind == .capture || !media.text.isEmpty
    }
    func inspect(_ grant:LocalAccess) {
        tab = .media
        media.load(grant)
    }
    func invalidateReadoutDeadlines() {
        nextRoutes=0
        nextSample=0
    }
    func tick(_ model:EdgeModel,force:Bool=false) {
        guard !model.suspended else {return}
        #if EDGE_PREVIEWS
        return
        #else
        let now=ProcessInfo.processInfo.systemUptime
        let visible=model.settingsExposed && model.page == .workbench
        let panel=model.prefs.island && model.running && model.expanded && model.islandPage==7 && !model.prefs.hideIslandContent
        var send=false
        music.animate=model.animating
        music.checkTimer()
        transit.tick(now)
        live.tick(now:now)
        conversion.sample()
        if conversion.state != conversionState {
            if conversion.state == .done {model.post(.movie,model.l("Экспорт завершён","Export complete")+" · "+conversion.format.rawValue.uppercased())}
            if conversion.state == .failed {model.post(.movie,model.l("Экспорт прерван","Export failed"))}
            conversionState=conversion.state
        }
        if !model.running && !model.presenting {shade.clear()} else {shade.tick()}
        if !clips.history.isEmpty {clips.expire(Date())}
        if exports.live && exports.tick(now:now) {
            send=true
            if let item=exports.featured {
                model.post(.export,item.title+" · "+item.signal.phase.label(model.ru))
            }
        }
        devices.expire(now:now)
        if (visible && tab == .windows) || panel {
            if force || now>=lastApps {apps.refresh();lastApps=now+3}
        }
        let overview=model.canUsePersonalUI && ((model.settingsExposed && model.page == .home) || model.mac.quickPage == .overview && model.mac.quickVisible)
        let glance=model.canUsePersonalUI && model.prefs.island && model.running && model.expanded && model.islandPage==0 && model.timer.phase == .ready
        let status=overview || glance || visible && (tab == .audio || tab == .devices) || panel || model.mac.showingSound
        if status || audio.onConnect || audio.onLoss || devices.alerts || audio.feedback() != nil {
            if force || now>=nextRoutes || (audio.feedback() != nil && nextRoutes>now+0.7) {
                audio.refresh(allowRoute:!suspended && model.running)
                nextRoutes=now+EnergyPolicy.routeInterval(passive:model.passiveHome,status:status,
                    automatic:audio.onConnect || audio.onLoss || devices.alerts,feedback:audio.feedback() != nil)
            }
        }
        if (visible && tab == .devices) || panel || devices.alerts {
            if force || now>=nextDevices {
                if devices.enumerate(audio.routes,now:now) {
                    send=true
                    if let event=devices.event {
                        let label=switch event {
                        case .joined:model.l("Подключено","Connected")
                        case .left:model.l("Отключено","Disconnected")
                        case .low:model.l("Низкий заряд","Low battery")
                        }
                        model.post(.device,label+" · "+event.item.name)
                    }
                }
                nextDevices=now+(status ? 5:9)
            }
        }
        let readings=overview || glance || (visible && tab == .devices) || (model.settingsExposed && model.page == .monitor) || model.mac.showingStats
        model.overview.update(active:overview && model.prefs.metrics,now:now,privateMode:model.prefs.hideIslandContent)
        if model.prefs.metrics && (readings || model.mac.needsDevice) {
            let interval:Double=readings ? EnergyPolicy.homeInterval(passive:model.passiveHome,
                menu:model.mac.needsDevice,lowPower:model.lowPower) : (model.lowPower ? 10:4)
            if force || now>=nextSample {
                let menu=model.mac.readouts
                devices.sample(now:now,graphicsEnabled:readings || menu.contains(.gpu),
                               networkEnabled:readings || menu.contains(.download) || menu.contains(.upload))
                nextSample=now+(model.reducedLoad ? 15:interval)
            }
        } else if !devices.peaks.isEmpty || !devices.gpuName.isEmpty || devices.hasNetworkBaseline {devices.resetSamples()}
        if send && !suspended && model.running && !model.prefs.hideIslandContent {alert?()}
        suspended=false
        #endif
    }
    func suspend() {
        suspended=true
        live.stop()
        shade.clear()
        music.pause()
        if media.state == .capture {media.cancelCapture()}
        inputKey.disable();frameKey.disable()
        clips.clearHistory()
        transit.clear()
        exports.suspend()
        audio.stop()
        apps.reset()
        devices.suspend()
        nextDevices=0;nextRoutes=0;lastApps=0;nextSample=0
    }
    func stop() {
        suspend()
        conversion.cancel()
        keys.disable();keys.show=nil;inputKey.show=nil;frameKey.show=nil
        music.clear();files.reset();batch.reset();exports.stop();clips.clear();media.clear()
        audio.clearPreferences()
    }
}

extension EdgeModel {
    var ru:Bool { prefs.language == .ru }
    func openTool(_ tool:WorkTool) {
        guard deskSheet==nil,canUsePersonalUI else {return}
        if !pinned {setExpanded(false)}
        page = .workbench
        work.tab=tool
        onOpen?()
    }
    func workIsland() {
        if paused {togglePause()}
        if !prefs.island {prefs.island=true}
        showIslandPage(7)
        setExpanded(true)
        if onOpen != nil {work.tick(self,force:true)}
    }
    func chooseMedia() {
        selectLocal(types:[.image,.movie,.audio]){[weak self] grant in self?.work.inspect(grant)}
    }
    func selectExport() {
        let owner=project.id
        selectLocal { [weak self] grant in self?.work.exports.add(grant,owner:owner) }
    }
    func openArrangement() {
        work.launchError=false
        let epoch=fileSession
        WindowCompanion.open(allow:{[weak self] in self?.fileSession==epoch && self?.suspended==false}){
            [weak self] in self?.work.launchError=true
        }
    }
    func importTracks() {
        guard !suspended else {return}
        let epoch=fileSession
        let picker=filePicker()
        picker.canChooseDirectories=false
        picker.allowedContentTypes=[.audio]
        picker.begin { [weak self] response in
            guard let self,!suspended,fileSession==epoch,response == .OK else {return}
            var failure=picker.urls.count>32
            for url in picker.urls.prefix(32) {
                guard let grant=LocalAccess(url,kind:.file),self.work.music.add(grant) else {failure=true;continue}
            }
            self.work.music.failed=failure
        }
    }
    func useOnWorkbench(_ file:Material,tool:WorkTool) {
        guard project.shelf.contains(file),file.kind == .file,let grant=LocalAccess(file) else {
            flash(l("Выберите исходный файл заново.","Please select the file again."));return
        }
        openTool(tool)
        switch tool {
        case .watch: work.exports.add(grant,owner:project.id)
        case .media: work.inspect(grant)
        case .player: work.music.add(grant)
        default: grant.close()
        }
    }
}
