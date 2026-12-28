import AppKit
import SwiftUI
import OSLog

@MainActor
final class EdgeController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSPopoverDelegate {
    let model: EdgeModel
    let island: IslandController
    let decorations = ScreenDecorations()
    let turns = TurnFeedback()
    let wheel = OrbitMenuController()
    let tray = TransitController()
    let activityPanel = BackgroundPanel()
    private let selectionService=SelectionService()
    private var item: NSStatusItem?
    private var window: NSWindow?
    private var compactPanel:NSPopover?
    private let regularMenu=NSMenu(title:"YSKlanet")
    private var pad: NSPanel?
    private var heartbeat: Timer?
    private var refresh: Task<Void, Never>?
    private var sessionAway = false
    private var screenSleeping = false
    private var systemSleeping = false
    private var stopping = false
    private var menuLanguage:Language?
    private var previousMetrics: Bool?
    private var showsRecording=false
    private var lastMark:StudioMark?
    private var lastMic:SoundDesk.MicFeedback?
    private var displayedFields:[StatusReadout]=[]
    private var displayedWakeWarning=false
    private lazy var barFont:NSFont = {
        guard let font=PlanetType.data.face(11,weight:575) else {return .monospacedDigitSystemFont(ofSize:11.5,weight:.medium)}
        return font as NSFont
    }()
    private var awaitingCaptureEnd=false
    private var confirmingClose=false

    init(model: EdgeModel = EdgeModel()) {
        self.model = model
        self.island = IslandController(model: model)
        super.init()
        model.background.showPanel = { [weak self] in
            guard let self else {return}
            self.closeCompact()
            self.activityPanel.show(self.model)
        }
        model.background.closePanel = { [weak self] in self?.activityPanel.close() }
        model.background.presentReminder = { [weak self] in
            guard let self,!self.stopping,!self.confirmingClose,self.model.mayFloatActivity else {return}
            self.activityPanel.show(self.model)
        }
        model.mac.cleaning.changed = { [weak self] started in
            guard let self,!self.stopping else {return}
            if started {
                self.closeCompact()
                self.wheel.hide()
                self.tray.close()
                self.pad?.orderOut(nil)
                self.model.mac.mirror.stop()
                self.apply()
            } else {
                // A lock or display change can also end a session. Let the
                // privacy handler finish before considering any visible panel.
                self.queueUpdate()
            }
        }
        model.onConceal={ [weak self] in self?.concealForSharing() }
        model.onSettingsChanged = { [weak self] in self?.queueUpdate() }
        model.economy.changed = { [weak self] in self?.queueUpdate() }
        model.onOpen = { [weak self] in self?.showWindow() }
        model.onOverview = { [weak self] in
            guard let self,let button=self.item?.button,self.model.canUsePersonalUI else {return}
            self.closeCompact()
            if !self.model.pinned {self.model.setExpanded(false)}
            self.presentPanel(button)
        }
        model.onQuit = { [weak self] in self?.quit() }
        model.work.live.statusChanged = { [weak self] in
            guard let self else {return}
            self.syncStatus()
            if self.awaitingCaptureEnd && !self.model.work.live.busy {
                self.awaitingCaptureEnd=false
                DispatchQueue.main.async { [weak self] in
                    guard let self else {NSApp.reply(toApplicationShouldTerminate:false);return}
                    self.model.prepareExit()
                    let safe = !self.model.mustFinishWrite && !self.model.work.live.busy && !self.model.projects.saveError
                    NSApp.reply(toApplicationShouldTerminate:safe)
                }
            }
        }
        model.work.keys.show = { [weak model] in
            guard let model,!model.mac.cleaning.active,model.canUsePersonalUI else {return}
            model.openTool(.windows)
        }
        model.work.inputKey.show = { [weak self] in
            guard let self,!self.stopping,!self.model.suspended,!self.model.mac.cleaning.active else {return}
            self.model.work.audio.quietInput()
            self.syncStatus()
        }
        model.work.frameKey.show = { [weak self] in
            guard let self,!self.stopping,!self.confirmingClose,self.window?.attachedSheet==nil,
                  self.model.readyForSnapshot else {return}
            self.model.openTool(.media)
            guard self.model.settingsVisible,self.model.readyForSnapshot else {return}
            let lab=self.model.work.media
            if lab.hasUnexportedWork {
                self.model.flash(self.model.l("Сохраните и очистите текущий кадр.","Save and clear the current frame."))
            } else {lab.capture(ru:self.model.ru)}
        }
        model.work.alert = { [weak model, weak island] in
            guard let model, model.running, !model.mac.cleaning.active, model.prefs.island, !model.expanded, !model.pinned,
                  !model.prefs.hideIslandContent, model.ai.finished==nil, model.ai.attention==nil else {return}
            model.showIslandPage(7)
            model.setExpanded(true)
            island?.scheduleClose(after:6)
        }
        model.onTransit = { [weak self] in
            guard let self else {return}
            self.closeCompact()
            self.tray.show(self.model)
        }
        model.onPad = { [weak self] in self?.showPad() }
        model.onWheel = { [weak self] in self?.orbit() }
        model.onTurn = { [weak self] direction, vertical in
            guard let self else {return}
            if self.model.prefs.design.turn == .off {
                self.decorations.perimeter.turn(direction,vertical:vertical,at:nil)
            } else {self.turns.play(direction,vertical:vertical)}
        }
        turns.onPulse = { [weak self] direction,vertical,location in
            self?.decorations.perimeter.turn(direction,vertical:vertical,at:location)
        }
        island.flyout = { [weak self] point in self?.decorations.flyout(at: point) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = planetTemplate(model.mark)
        status.button?.toolTip = "YSKlanet"
        regularMenu.delegate=self
        status.button?.target=self
        status.button?.action=#selector(showStatus(_:))
        status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        status.button?.setAccessibilityLabel("YSKlanet")
        self.item = status
        model.ai.onAttention = { [weak model,weak island] job in
            guard let model,model.running,!model.prefs.hideIslandContent,model.mac.choices.showTaskRequests==true else {return false}
            model.post(.assistant,model.l("Центр задач","Task center")+" · "+job.state.label(model.prefs.language))
            guard model.prefs.island,!model.mac.cleaning.active,!model.expanded,!model.pinned else {return false}
            model.showIslandPage(6)
            model.setExpanded(true)
            island?.scheduleClose(after:6)
            return true
        }
        model.ai.onCompletion = { [weak model, weak island] in
            guard let model, model.canUsePersonalUI, !model.prefs.hideIslandContent else { return }
            model.post(.assistant,model.l("Задача завершена","Task finished"))
            if model.prefs.chime { NSSound(named:"Glass")?.play() }
            if model.prefs.island && model.running && !model.mac.cleaning.active && !model.expanded && !model.pinned {
                model.showIslandPage(6)
                model.setExpanded(true)
                island?.scheduleClose(after:5)
            }
        }
        model.ai.restore()
        installMainMenu()
        observeSystemEvents()
        model.profiles.setReady(!model.presenting)
        detectCompanion()
        apply()
        if model.presenting {syncStatus()}
        else if CommandLine.arguments.contains("--ai-center") { model.openAI() }
        else if model.prefs.showWindow {
            showWindow()
        }
        model.beat(force: true)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.model.beat()
                self.model.work.tick(self.model)
                self.model.mac.tick(self.model)
                self.model.background.tick(self.model)
                self.decorations.perimeter.tick(self.model)
                self.syncStatus()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
        selectionService.reviewFinder={ [weak self] request in
            guard let self,self.model.canUsePersonalUI,!self.stopping,!self.confirmingClose,self.window?.attachedSheet==nil else {return false}
            return self.model.receiveFinder(request)
        }
        if !model.presenting {NSApp.servicesProvider=selectionService}
        edgeLog.info("Session started")
    }

    static func usesMenu(compact:Bool,type:NSEvent.EventType?,flags:NSEvent.ModifierFlags)->Bool {
        !compact || type == .rightMouseUp || flags.contains(.control) || flags.contains(.option)
    }

    @objc private func showStatus(_ button:NSStatusBarButton) {
        guard !stopping,!model.suspended,!awaitingCaptureEnd else {return}
        let current=NSApp.currentEvent
        let alternate=Self.usesMenu(compact:true,type:current?.type,flags:current?.modifierFlags ?? [])
        if model.presenting && !alternate {
            requestReveal()
            return
        }
        let regular=model.presenting || !model.mac.choices.compact || alternate
        if compactPanel?.isShown==true {
            closeCompact()
            if !regular {return}
        }
        if regular {
            regularMenu.popUp(positioning:nil,at:NSPoint(x:button.bounds.minX,y:button.bounds.maxY+2),in:button)
            return
        }
        presentPanel(button)
    }
    private func presentPanel(_ button:NSStatusBarButton) {
        guard !stopping,model.canUsePersonalUI,!awaitingCaptureEnd else {return}
        model.mac.quickPage = .overview
        let size=QuickPage.size(for:button.window?.screen?.visibleFrame.height ?? 720)
        let panel=NSPopover()
        let root=Compact(model:model,size:size,close:{[weak self] in self?.closeCompact()})
        let controller=NSHostingController(rootView:root)
        controller.sizingOptions=[]
        panel.contentViewController=controller
        panel.contentSize=size
        panel.behavior = .transient
        panel.animates=model.animating
        panel.appearance=NSAppearance(named:.darkAqua)
        panel.delegate=self
        compactPanel=panel
        model.mac.quickVisible=true
        model.invalidateMeterDeadline()
        if model.mac.showingStats {model.beat(force:true)}
        if model.mac.showingSound {model.work.audio.refresh()}
        panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        if panel.isShown {panel.contentViewController?.view.window?.makeKey()}
        else {closeCompact()}
    }
    func popoverDidClose(_ notification:Notification) {
        guard let old=notification.object as? NSPopover,old === compactPanel else {return}
        compactPanel=nil
        model.mac.quickVisible=false
    }
    private func closeCompact() {
        let old=compactPanel
        compactPanel=nil
        model.mac.quickVisible=false
        old?.close()
    }

    private func observeSystemEvents() {
        let center = NotificationCenter.default
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(locked),
            name:Notification.Name("com.apple.screenIsLocked"),object:nil,suspensionBehavior:.deliverImmediately)
        observeEnvironment(center)
        observeWorkspace(NSWorkspace.shared.notificationCenter)
    }
    func observeEnvironment(_ center:NotificationCenter) {
        center.addObserver(self, selector: #selector(environmentChanged),
                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(environmentChanged),
                           name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(environmentChanged),
                           name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
    }
    func observeWorkspace(_ workspace:NotificationCenter) {
        workspace.addObserver(self, selector: #selector(environmentChanged),
                              name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(companionChanged), name: event, object: nil)
        }
        for event in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: #selector(sessionChanged), name: event, object: nil)
        }
    }

    private func detectCompanion() {
        model.companion = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.vorssaint.utils").isEmpty
    }

    // A selector executes on the posting thread, including ProcessInfo's
    // background notification queue. Only pass sendable values to the UI.
    private nonisolated func onUI(_ action:@escaping @MainActor @Sendable (EdgeController)->Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {if !stopping {action(self)}}
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self,!self.stopping else {return}
                action(self)
            }
        }
    }

    @objc private nonisolated func companionChanged(_ event:Notification) {
        onUI { owner in
            let previous=owner.model.companion
            owner.detectCompanion()
            if owner.model.companion != previous {owner.queueUpdate()}
        }
    }

    #if EDGE_TESTS
    private(set) var postedEnvironmentEvents=0
    #endif
    @objc private nonisolated func environmentChanged(_ event: Notification) {
        let displaysChanged=event.name==NSApplication.didChangeScreenParametersNotification
        onUI { owner in
            if displaysChanged {owner.model.mac.cleaning.stop()}
            #if EDGE_TESTS
            owner.postedEnvironmentEvents+=1
            #endif
            owner.queueUpdate()
        }
    }
    @objc private nonisolated func locked(_ event:Notification) {onUI { $0.endPrivateSession() }}
    private func endPrivateSession() {
        beforePresentation=nil
        closeCompact()
        tray.close()
        wheel.hide()
        pad?.orderOut(nil)
        model.profiles.setReady(false)
        model.endPrivateSession()
    }
    @objc private nonisolated func sessionChanged(_ event: Notification) {
        let name=event.name
        onUI { $0.handleSession(name) }
    }
    private func handleSession(_ name:Notification.Name) {
        switch name {
        case NSWorkspace.sessionDidResignActiveNotification: sessionAway = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionAway = false
        case NSWorkspace.screensDidSleepNotification: screenSleeping = true
        case NSWorkspace.screensDidWakeNotification: screenSleeping = false
        case NSWorkspace.willSleepNotification: systemSleeping = true
        case NSWorkspace.didWakeNotification: systemSleeping = false
        default: break
        }
        let suspend=sessionAway || systemSleeping || screenSleeping
        if suspend {endPrivateSession()}
        model.suspended=suspend
        model.profiles.setReady(!suspend && !model.presenting)
        apply()
        model.beat(force: true)
    }

    private func queueUpdate() {
        refresh?.cancel()
        refresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(32))
            if !Task.isCancelled { self?.apply() }
        }
    }

    func apply() {
        guard !stopping else { return }
        if menuLanguage != model.prefs.language {
            installMainMenu()
            pad?.title=model.l("Заметка YSKlanet","YSKlanet note")
            tray.updateLanguage(model)
            activityPanel.updateLanguage(model)
        }
        activityPanel.layoutIfNeeded()
        model.systemReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        model.readThermal(ProcessInfo.processInfo.thermalState)
        model.economy.observe(model.prefs.metrics && !model.suspended)
        if previousMetrics != model.prefs.metrics {
            previousMetrics = model.prefs.metrics
            model.beat(force: true)
        }
        if model.presenting {
            island.hide();turns.stop();decorations.stop();syncStatus()
            return
        }
        guard !model.mac.cleaning.active,let screen = NSScreen.chosen(model.prefs.screen) else {
            island.hide()
            turns.stop()
            decorations.stop()
            return
        }
        model.displayName = screen.localizedName
        island.apply(screen: screen)
        decorations.apply(model, screen: screen)
        turns.apply(model, screen: screen)
        syncStatus()
    }

    enum ReturnFocus:Equatable {
        case main, memo, shelf, none
        static func target(main:Bool,memo:Bool,shelf:Bool,memoKey:Bool,shelfKey:Bool)->Self {
            if memo && memoKey {return .memo}
            if shelf && shelfKey {return .shelf}
            if main {return .main}
            if memo {return .memo}
            if shelf {return .shelf}
            return .none
        }
    }
    private struct Visibility {
        let main:Bool
        let pad:Bool
        let tray:Bool
        let focus:ReturnFocus
        let pinned:Bool
        let expanded:Bool
        let islandPage:Int
        let month:Int
    }
    private var beforePresentation:Visibility?
    private var showsShield=false
    private var protectedWindow:NSWindow? {window ?? model.work.mainWindow}

    @objc private func concealForSharing() {
        guard model.canUsePersonalUI else {return}
        if beginPresentation() {return}
        let alert=NSAlert()
        alert.messageText=model.l("Окна пока видны","Windows are still visible")
        alert.informativeText=model.l(
            "Сначала закройте диалог, завершите выбор, просмотр или запись окна. Затем включите режим ещё раз. Он скрывает только YSKlanet.",
            "Close open dialogs and finish any window picker, preview or recording first. Then try again. Only YSKlanet is hidden.")
        alert.addButton(withTitle:"OK")
        alert.runModal()
    }

    @discardableResult
    func beginPresentation()->Bool {
        guard !stopping,!awaitingCaptureEnd,!confirmingClose,NSApp.modalWindow==nil,
              protectedWindow?.attachedSheet==nil,pad?.attachedSheet==nil,
              !NSApp.windows.contains(where:{$0.isVisible && $0 is NSSavePanel}) else {return false}
        let mainVisible=protectedWindow?.isVisible==true && protectedWindow?.isMiniaturized==false
        let memoVisible=pad?.isVisible==true && pad?.isMiniaturized==false
        let focus=ReturnFocus.target(main:mainVisible,memo:memoVisible,shelf:tray.visible,
                                     memoKey:pad?.isKeyWindow==true,shelfKey:tray.key)
        let snapshot=Visibility(main:mainVisible,pad:memoVisible,tray:tray.visible,focus:focus,
                                pinned:model.pinned,expanded:model.expanded,
                                islandPage:model.islandPage,month:model.monthOffset)
        guard model.concealPersonalUI() else {return false}
        beforePresentation=snapshot
        LightPrivacy.endPreviews()
        closeCompact()
        wheel.hide()
        protectedWindow?.contentView?.isHidden=true
        protectedWindow?.orderOut(nil)
        pad?.orderOut(nil)
        tray.conceal()
        model.settingsVisible=false
        activityPanel.layoutIfNeeded()
        NSApp.servicesProvider=nil
        island.hide()
        decorations.stop()
        turns.stop()
        installMainMenu()
        syncStatus()
        return true
    }

    @objc private func requestReveal() {
        guard model.presenting,!model.suspended,!stopping,NSApp.modalWindow==nil else {return}
        let alert=NSAlert()
        alert.messageText=model.l("Показать данные YSKlanet?","Show YSKlanet again?")
        alert.informativeText=model.l(
            "Сначала остановите показ экрана в программе звонка. После возврата могут появиться заметки, имена файлов и задачи.",
            "Stop sharing in the call first. Notes, filenames and tasks may be visible after you restore the workspace.")
        alert.addButton(withTitle:model.l("Оставить скрытым","Keep hidden"))
        alert.addButton(withTitle:model.l("Показать","Show"))
        let epoch=model.fileSession
        guard alert.runModal() == .alertSecondButtonReturn,epoch==model.fileSession else {return}
        // Explicit consent is the only path that can raise an inactive app.
        if let snapshot=beforePresentation,snapshot.focus != .none,!NSApp.isActive {NSApp.activate()}
        restoreAfterPresentation()
    }

    func restoreAfterPresentation() {
        guard model.presenting,!model.suspended,!stopping else {return}
        let snapshot=beforePresentation
        beforePresentation=nil
        model.leavePresentation()
        installMainMenu()
        NSApp.servicesProvider=selectionService
        protectedWindow?.contentView?.isHidden=false
        if let snapshot {
            // Ordering a window forward alone can leave keyboard focus in the
            // dismissed alert. Make exactly one previously visible surface key.
            if snapshot.main {
                model.settingsVisible=true
                if snapshot.focus != .main {protectedWindow?.orderFrontRegardless()}
            }
            if snapshot.pad && snapshot.focus != .memo {pad?.orderFrontRegardless()}
            if snapshot.tray && snapshot.focus != .shelf {tray.restore()}
            switch snapshot.focus {
            case .main:protectedWindow?.makeKeyAndOrderFront(nil)
            case .memo:pad?.makeKeyAndOrderFront(nil)
            case .shelf:tray.restore(key:true)
            case .none:break
            }
            if model.running && model.prefs.island {
                model.islandPage=snapshot.islandPage
                model.monthOffset=snapshot.month
                model.pinned=snapshot.pinned
                // Hover expansions and camera/screen previews are never replayed.
                model.expanded=snapshot.expanded && snapshot.pinned
            }
        }
        apply()
        syncStatus()
    }

    private func protectStatus(_ button:NSStatusBarButton) {
        let label=model.l("YSKlanet скрыт. Щёлкните для возврата.","YSKlanet is hidden. Click to restore.")
        item?.length=NSStatusItem.squareLength
        button.imagePosition = .imageOnly
        button.title=""
        button.toolTip=label
        button.setAccessibilityLabel(label)
        button.contentTintColor = .systemOrange
        button.appearsDisabled=false
        if !showsShield {
            button.image=NSImage(systemSymbolName:"lock.shield.fill",accessibilityDescription:label)
            showsShield=true
        }
        displayedFields=[]
    }

    private func syncStatus() {
        guard let button = item?.button else { return }
        if model.presenting {protectStatus(button);return}
        if showsShield {
            showsShield=false;showsRecording=false;lastMic=nil;displayedWakeWarning=false
            button.image=planetTemplate(model.mark);button.contentTintColor=nil;button.setAccessibilityLabel("YSKlanet")
        }
        let info = model.timer.phase == .ready ? "YSKlanet" : "YSKlanet · " + model.timerTitle + " " + model.text
        let recording=model.work.live.isRecording
        let mic=recording || model.suspended ? nil:model.work.audio.feedback()
        let wakeWarning=model.awakeBatteryWarning && model.canUsePersonalUI
        if showsRecording != recording || mic != lastMic || lastMark != model.mark || displayedWakeWarning != wakeWarning {
            displayedWakeWarning=wakeWarning
            lastMark=model.mark
            showsRecording=recording;lastMic=mic
            if recording {
                button.image=NSImage(systemSymbolName:"record.circle.fill",accessibilityDescription:model.l("Запись окна","Recording window"))
                button.contentTintColor = .systemRed
            } else if let mic {
                button.image=NSImage(systemSymbolName:mic.icon,accessibilityDescription:mic.label(model.ru))
                button.contentTintColor = mic == .failed ? .systemYellow:.systemOrange
            } else if wakeWarning {
                button.image=NSImage(systemSymbolName:"exclamationmark.triangle.fill",accessibilityDescription:model.l("Бессрочный режим на батарее","Indefinite mode on battery"))
                button.contentTintColor = .systemOrange
            } else {button.image=planetTemplate(model.mark);button.contentTintColor=nil}
        }
        let fields=StatusReadout.visible(model)
        if fields != displayedFields {
            displayedFields=fields
            button.imagePosition=fields.isEmpty ? .imageOnly:.imageLeading
            button.font=barFont
            // Reserve enough digits that percentage changes do not move adjoining items.
            let cells=fields.map {field in field == .upload || field == .download || field == .storage ? 10:8}.reduce(0,+)
            let space:CGFloat=fields.count>1 ? 2:0
            let glyph=("0" as NSString).size(withAttributes:[.font:barFont]).width
            self.item?.length=fields.isEmpty ? NSStatusItem.squareLength:ceil(33+(CGFloat(cells)+space)*glyph)
        }
        let readout=StatusReadout.title(model)
        if button.title != readout {button.title=readout}
        let title=recording ? model.l("YSKlanet · Запись окна. В меню есть кнопка остановки.","YSKlanet · Recording a window. Open the menu to stop."):(mic?.label(model.ru) ?? (wakeWarning ? model.l("YSKlanet · Mac на батарее. Режим без сна действует до отмены или выхода.","YSKlanet · On battery. Keep awake until stopped or app quits."):info))
        if button.toolTip != title {button.toolTip=title}
        if button.appearsDisabled != model.paused { button.appearsDisabled = model.paused }
    }

    func makeWindow() -> NSWindow {
        let frame = NSRect(x: 0, y: 0, width: 1100, height: 764)
        let win = StudioWindow(contentRect: frame,
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        model.work.mainWindow=win
        win.feedback = turns
        win.controls = model.mac
        win.edge = model
        win.title = "YSKlanet"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.isReleasedWhenClosed = false
        win.isRestorable = false
        win.isMovableByWindowBackground = true
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(Color.canvas)
        win.minSize = NSSize(width: 862, height: 632)
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
        let view = NSHostingView(rootView: Studio(model: model))
        view.sizingOptions = []
        win.contentView = view
        win.delegate = self
        win.center()
        return win
    }

    @objc private func showPad() {
        guard model.canUsePersonalUI,model.deskSheet == nil, !model.projects.storageUnavailable else { return }
        if pad == nil {
            let frame = NSRect(x:0,y:0,width:354,height:248)
            let panel = MemoPanel(contentRect: frame,
                                styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
            panel.controls=model.mac
            panel.title = model.l("Заметка YSKlanet","YSKlanet note")
            panel.minSize = NSSize(width:268,height:150)
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.appearance = NSAppearance(named:.darkAqua)
            panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
            panel.titlebarAppearsTransparent = true
            panel.backgroundColor = NSColor(Color.canvas)
            let root = NSHostingView(rootView:FloatingMemo(model:model))
            root.sizingOptions = []
            panel.contentView = root
            if let screen = NSScreen.main {
                let area = screen.visibleFrame
                panel.setFrameTopLeftPoint(NSPoint(x:area.maxX - frame.width - 35,y:area.maxY - 55))
            }
            pad = panel
        }
        if pad?.isKeyWindow == true { pad?.orderOut(nil); model.projects.flush(); return }
        NSApp.activate(ignoringOtherApps:true)
        pad?.makeKeyAndOrderFront(nil)
    }

    @objc func showWindow() {
        guard model.canUsePersonalUI else {return}
        closeCompact()
        if window == nil { window = makeWindow() }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        model.settingsVisible = true
        window?.makeKeyAndOrderFront(nil)
        model.settingsOccluded = window?.occlusionState.contains(.visible) != true
        model.beat(force: true)
    }

    func windowShouldClose(_ sender:NSWindow)->Bool {
        guard sender === window,model.warnBeforeClose else {return true}
        guard !confirmingClose else {return false}
        confirmingClose=true
        defer {confirmingClose=false}
        let alert=NSAlert()
        alert.messageText=model.work.live.isRecording ?
            model.l("Остановить запись и закрыть окно?","Stop recording and close the window?"):
            model.l("Остановить просмотр и закрыть окно?","Stop the preview and close the window?")
        alert.informativeText=model.l("Чтобы продолжить работу, оставьте окно открытым.","Keep the window open to continue.")
        alert.addButton(withTitle:model.l("Оставить открытым","Keep open"))
        alert.addButton(withTitle:model.l("Остановить и закрыть","Stop and close"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func windowWillClose(_ notification: Notification) {
        model.work.live.stop()
        if model.work.media.state == .capture {model.work.media.cancelCapture()}
        model.mac.mirror.stop()
        model.mac.cleaning.stop()
        model.settingsVisible=false
        model.projects.flush()
        if mayAutoQuit {
            DispatchQueue.main.async { [weak self] in
                guard let self,!self.model.settingsVisible,self.mayAutoQuit else {return}
                self.quit()
            }
        }
    }
    private var mayAutoQuit:Bool {
        model.work.autoQuit && !model.isAwake && !model.mustFinishWrite && !model.work.hasWork && model.timer.phase == .ready &&
        !model.background.visible && model.quitNotes.isEmpty && pad?.isVisible != true && !tray.visible &&
        !model.projects.saveError && model.canUsePersonalUI
    }
    func windowDidChangeOcclusionState(_ notification:Notification) {
        guard let changed=notification.object as? NSWindow,changed === window else {return}
        let hidden = !changed.occlusionState.contains(.visible)
        guard hidden != model.settingsOccluded else {return}
        model.settingsOccluded=hidden
        if !hidden {model.invalidateMeterDeadline()}
    }
    func windowDidMiniaturize(_ notification: Notification) { model.work.live.stop();model.mac.mirror.stop();model.settingsVisible = false }
    func applicationDidBecomeActive(_ notification:Notification) {
        if !stopping && model.canUsePersonalUI {
            if model.settingsVisible && model.page == .home {model.invalidateMeterDeadline()}
            model.profiles.setReady(true)
        }
    }
    func applicationDidResignActive(_ notification:Notification) {model.mac.mirror.stop();model.mac.cleaning.stop()}
    func windowDidDeminiaturize(_ notification: Notification) {
        if model.presenting {protectedWindow?.orderOut(nil);return}
        model.settingsVisible=true
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if model.presenting {
            requestReveal()
            return false
        }
        showWindow()
        return true
    }

    private func installMainMenu() {
        menuLanguage=model.prefs.language
        let menu = NSMenu()
        let app = NSMenu(title: "YSKlanet")
        let top = menu.addItem(withTitle: "YSKlanet", action: nil, keyEquivalent: "")
        top.submenu = app
        if model.presenting {
            app.addItem(withTitle:model.l("Вернуть YSKlanet…","Restore YSKlanet…"),action:#selector(requestReveal),keyEquivalent:"D").target=self
            app.addItem(withTitle:model.l("Завершить YSKlanet","Quit YSKlanet"),action:#selector(quit),keyEquivalent:"q").target=self
            NSApp.mainMenu=menu
            return
        }
        app.addItem(withTitle:model.l("Скрыть при показе экрана","Hide for screen sharing"),action:#selector(concealForSharing),keyEquivalent:"D").target=self
        app.addItem(withTitle: "YSKlanet…", action: #selector(showWindow), keyEquivalent: ",").target = self
        app.addItem(withTitle: model.l("Закрыть","Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: model.l("Завершить YSKlanet","Quit YSKlanet"), action: #selector(quit), keyEquivalent: "q").target = self
        let projects = NSMenu(title:model.l("Проект","Project"))
        menu.addItem(withTitle:projects.title,action:nil,keyEquivalent:"").submenu = projects
        let shortcuts: [(String,Selector,String)] = [
            (model.title(.workbench), #selector(openTools), "u"),
            (model.title(.mac), #selector(openMac), "b"),
            (model.title(.ai), #selector(openCenter), "i"),
            (model.l("Панель задач","Task panel"), #selector(toggleActivity), "g"),
            (model.l("Продолжить работу…","Resume work…"), #selector(resumeWork), "r"),
            (model.l("Шаблоны…","Templates…"), #selector(openLibrary), "t"),
            (model.l("Новый проект…","New project…"), #selector(newProject), "n"),
            (model.l("Поиск и команды…","Search and commands…"), #selector(search), "k"),
            (model.l("Быстрая заметка","Quick note"), #selector(showPad), "j"),
            (model.l("Временная полка","Temporary shelf"), #selector(transitShelf), "y"),
            (model.l("Круговое меню","Orbit menu"), #selector(orbit), "l"),
            (model.l("Предыдущий проект","Previous project"), #selector(previousProject), "["),
            (model.l("Следующий проект","Next project"), #selector(nextProject), "]")]
        for (title,action,key) in shortcuts {
            projects.addItem(withTitle:title,action:action,keyEquivalent:key).target = self
        }
        let edit = NSMenu(title:model.l("Правка","Edit"))
        menu.addItem(withTitle:edit.title,action:nil,keyEquivalent:"").submenu = edit
        edit.addItem(withTitle:model.l("Отменить","Undo"),action:Selector(("undo:")),keyEquivalent:"z")
        edit.addItem(withTitle:model.l("Повторить","Redo"),action:Selector(("redo:")),keyEquivalent:"Z")
        edit.addItem(.separator())
        edit.addItem(withTitle:model.l("Вырезать","Cut"),action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:model.l("Скопировать","Copy"),action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:model.l("Вставить","Paste"),action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:model.l("Выбрать всё","Select All"),action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        NSApp.mainMenu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ name: String, _ symbol: String, _ selector: Selector, key: String = "") {
            let item = menu.addItem(withTitle: name, action: selector, keyEquivalent: key)
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.target = self
        }
        if model.presenting {
            add(model.l("Вернуть YSKlanet…","Restore YSKlanet…"),"lock.open",#selector(requestReveal),key:"D")
            add(model.l("Завершить YSKlanet","Quit YSKlanet"),"power",#selector(quit),key:"q")
            return
        }
        if model.work.live.busy {
            add(model.l("Остановить показ или запись окна","Stop preview or recording"),"stop.fill",#selector(stopCapture))
            menu.addItem(.separator())
        }
        add(model.l("Открыть YSKlanet…", "Open YSKlanet…"), "globe", #selector(showWindow), key: ",")
        add(model.l("Скрыть при показе экрана","Hide for screen sharing"),"rectangle.slash",#selector(concealForSharing),key:"D")
        add(model.title(.mac), Page.mac.icon, #selector(openMac),key:"b")
        let instruments=NSMenu()
        for (index,tool) in WorkTool.allCases.enumerated() {
            let item=instruments.addItem(withTitle:tool.name(model.ru),action:#selector(toolSelected(_:)),keyEquivalent:"")
            item.target=self;item.tag=index;item.image=NSImage(systemSymbolName:tool.symbol,accessibilityDescription:nil)
        }
        let entry=menu.addItem(withTitle:model.title(.workbench),action:nil,keyEquivalent:"")
        entry.image=NSImage(systemSymbolName:"switch.2",accessibilityDescription:nil)
        entry.submenu=instruments
        add(model.title(.ai), Page.ai.icon, #selector(openCenter),key:"i")
        if model.mayFloatActivity {
            let title=model.background.visible ? model.l("Закрыть панель задач","Close task panel"):model.l("Панель задач","Task panel")
            add(title, "rectangle.on.rectangle", #selector(toggleActivity),key:"g")
        }
        add(model.l("Продолжить работу…","Resume work…"),"arrow.uturn.right",#selector(resumeWork),key:"r")
        add(model.l("Шаблоны…","Templates…"),"books.vertical",#selector(openLibrary),key:"t")
        add(model.l("Поиск и команды…","Search and commands…"),"magnifyingglass",#selector(search),key:"k")
        add(model.l("Быстрая заметка","Quick note"),"square.and.pencil",#selector(showPad),key:"j")
        add(model.l("Временная полка","Temporary shelf"),"tray.full",#selector(transitShelf),key:"y")
        add(model.l("Круговое меню","Orbit menu"),"circle.hexagongrid",#selector(orbit),key:"l")
        let concealed=model.prefs.hideIslandContent || model.suspended
        if concealed {
            add(model.l("Проекты","Projects"),"square.grid.2x2",#selector(projectDesk))
        } else {
            let list = NSMenu()
            for p in model.projects.book.projects {
                let entry = list.addItem(withTitle:p.title,action:#selector(switchProject(_:)),keyEquivalent:"")
                entry.representedObject = p.id
                entry.target = self
                entry.state = p.id == model.project.id ? .on : .off
            }
            list.addItem(.separator())
            list.addItem(withTitle:model.l("Новый проект…","New project…"),action:#selector(newProject),keyEquivalent:"n").target = self
            menu.addItem(withTitle:model.l("Проекты","Projects"),action:nil,keyEquivalent:"").submenu = list
        }
        menu.addItem(.separator())
        if model.work.shade.end != nil {
            add(model.l("Снять затемнение","Remove shade"),"sun.max",#selector(clearShade))
        }
        add(model.paused ? model.l("Вернуть оформление", "Resume overlays") : model.l("Скрыть всё", "Hide overlays"),
            model.paused ? "eye" : "eye.slash", #selector(pause))
        menu.addItem(.separator())
        add(model.l("Островок", "Island"), "capsule", #selector(switchIsland))
        menu.items.last?.state = model.prefs.island ? .on : .off
        if model.prefs.island && model.running {
            add(model.expanded ? model.l("Свернуть островок", "Collapse island") : model.l("Развернуть островок", "Expand island"),
                "arrow.up.left.and.arrow.down.right", #selector(expand))
        }
        let themes = NSMenu()
        for (index, item) in Theme.allCases.enumerated() {
            let choice = themes.addItem(withTitle: model.name(item), action: #selector(changeTheme), keyEquivalent: "")
            choice.tag = index
            choice.state = item == model.theme ? .on : .off
            choice.target = self
            choice.image = NSImage(systemSymbolName: item.icon, accessibilityDescription: nil)
        }
        menu.addItem(withTitle: model.l("Тема", "Theme"), action: nil, keyEquivalent: "").submenu = themes
        let looks = NSMenu()
        for (index, starter) in Starter.allCases.enumerated() {
            let item = looks.addItem(withTitle:model.label(starter),action:#selector(applyLook),keyEquivalent:"")
            item.tag = index
            item.target = self
            item.image = NSImage(systemSymbolName:starter.icon,accessibilityDescription:nil)
        }
        if model.looks.contains(where: { $0 != nil }) { looks.addItem(.separator()) }
        for (index, saved) in model.looks.enumerated() {
            guard let saved else { continue }
            let item = looks.addItem(withTitle:"\(index+1)  ·  " + (concealed ? model.name(saved.theme):(saved.title ?? model.name(saved.theme))),
                                     action:#selector(savedLook),keyEquivalent:"")
            item.tag = index
            item.target = self
        }
        menu.addItem(withTitle:model.l("Сцены","Scenes"),action:nil,keyEquivalent:"").submenu = looks
        if model.undoScene != nil {
            add(model.l("Отменить смену сцены","Undo scene change"), "arrow.uturn.backward",#selector(undoScene))
        }
        add(model.l("Фон рабочего стола", "Desktop background"), "desktopcomputer", #selector(background))
        menu.items.last?.state = model.prefs.desktop ? .on : .off
        add(model.l("Частицы", "Particles"), "sparkles", #selector(particles))
        menu.items.last?.state = model.prefs.weather ? .on : .off
        add(model.l("Снег вверх","Rising snow"),"snowflake",#selector(snow))
        let d = model.prefs.design
        menu.items.last?.state = model.prefs.weather && d.particle == .snow && d.wind == .up ? .on : .off
        add(model.l("Прожектор","Spotlight"),"scope",#selector(spotlight))
        menu.items.last?.state = d.spotlight ? .on : .off
        let trails = NSMenu()
        for (index, pointer) in Pointer.allCases.enumerated() {
            let item = trails.addItem(withTitle:model.pointerTitle(pointer),action:#selector(trail),keyEquivalent:"")
            item.tag = index
            item.target = self
            item.state = model.prefs.pointer == pointer ? .on : .off
        }
        menu.addItem(withTitle:model.l("След курсора","Pointer trail"),action:nil,keyEquivalent:"").submenu = trails
        menu.addItem(.separator())
        add(model.timer.phase == .ready ? model.playTitle:model.playTitle + " · " + model.text, "timer", #selector(timerAction))
        if model.timer.phase != .ready { add(model.l("Сбросить", "Reset"), "arrow.counterclockwise", #selector(resetTimer)) }
        add(model.isAwake ? model.l("Разрешить сон", "Allow sleep") + " · " + model.awakeRemaining :
                model.l("Не засыпать 30 минут", "Stay awake for 30 minutes"),
            "cup.and.saucer", #selector(awake))
        menu.addItem(.separator())
        add(model.l("Завершить YSKlanet", "Quit YSKlanet"), "power", #selector(quit), key: "q")
    }

    @objc private func projectDesk() {model.openDesk()}
    @objc private func transitShelf() { model.openTransit() }
    @objc private func openMac() { model.openMac(.catalog) }
    @objc private func openCenter() { model.openAI() }
    @objc private func toggleActivity() {
        if model.background.visible {activityPanel.close()}
        else if model.mayFloatActivity {model.background.showPanel?()}
    }
    @objc private func openTools() {model.openTool(model.work.tab)}
    @objc private func toolSelected(_ sender:NSMenuItem) {
        guard WorkTool.allCases.indices.contains(sender.tag) else {return}
        model.openTool(WorkTool.allCases[sender.tag])
    }
    @objc private func orbit() { wheel.show(model) }
    @objc private func resumeWork() {model.resumeWork()}
    @objc private func openLibrary() {model.openLibrary()}
    @objc private func newProject() {
        guard model.deskSheet == nil else { return }
        model.openDesk(.newProject)
    }
    @objc private func search() {
        guard model.deskSheet == nil else { return }
        showWindow()
        model.deskSheet = .palette
    }
    @objc private func previousProject() { model.cycleProject(-1) }
    @objc private func nextProject() { model.cycleProject(1) }
    @objc private func switchProject(_ sender: NSMenuItem) {
        guard model.deskSheet == nil, let id = sender.representedObject as? UUID else { return }
        model.selectProject(id)
        model.openDesk()
    }

    @objc private func stopCapture() {model.work.live.stop()}
    @objc private func clearShade() {model.work.shade.clear()}
    @objc private func pause() { model.togglePause() }
    @objc private func switchIsland() { model.prefs.island.toggle() }
    @objc private func expand() { model.setExpanded(!model.expanded) }
    @objc private func changeTheme(_ sender: NSMenuItem) {
        if Theme.allCases.indices.contains(sender.tag) { model.choose(Theme.allCases[sender.tag]) }
    }
    @objc private func snow() { model.risingSnow(toggle:true) }
    @objc private func spotlight() { model.prefs.design.spotlight.toggle() }
    @objc private func savedLook(_ sender:NSMenuItem) { model.recall(sender.tag) }
    @objc private func undoScene() { model.undoLook() }
    @objc private func applyLook(_ sender:NSMenuItem) {
        if Starter.allCases.indices.contains(sender.tag) { model.applyStarter(Starter.allCases[sender.tag]) }
    }
    @objc private func trail(_ sender:NSMenuItem) {
        if Pointer.allCases.indices.contains(sender.tag) { model.prefs.pointer = Pointer.allCases[sender.tag] }
    }
    @objc private func background() { model.prefs.desktop.toggle() }
    @objc private func particles() { model.prefs.weather.toggle() }
    @objc private func timerAction() { model.startTimer() }
    @objc private func resetTimer() { model.resetTimer() }
    @objc private func awake() { if model.isAwake { model.stopAwake() } else { model.setAwake(minutes: 30) } }
    @objc private func quit() {NSApp.terminate(nil)}

    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard !confirmingClose,!awaitingCaptureEnd else {return .terminateCancel}
        model.prepareExit()
        let plan=model.exitPlan
        if plan != .ready {
            let notices=Set(model.quitNotes)
            confirmingClose=true
            defer {confirmingClose=false}
            let alert=NSAlert()
            switch plan {
            case .waitForFile:
                alert.messageText=model.l("Операция с файлом ещё идёт","File operation in progress")
                alert.informativeText=model.l("Дождитесь завершения операции или отмените экспорт в разделе «Медиа».","Wait for the operation or cancel the export under Media.")
                alert.addButton(withTitle:model.l("Остаться","Stay"))
                alert.runModal()
                return .terminateCancel
            case .unsavedProject:
                alert.messageText=model.l("Не удалось сохранить проекты","Projects could not be saved")
                alert.informativeText=model.l("При выходе последние изменения потеряются. Вернитесь в проект и сохраните копию.","Quitting will discard recent edits. Return to the project and save a copy.")
            case .confirmActivity:
                alert.messageText=model.l("Завершить YSKlanet?","Quit YSKlanet?")
                alert.informativeText=model.quitExplanation
            case .ready:break
            }
            alert.addButton(withTitle:model.l("Остаться","Stay"))
            alert.addButton(withTitle:plan == .unsavedProject ? model.l("Выйти без сохранения","Discard and quit"):model.l("Завершить","Quit"))
            guard alert.runModal() == .alertSecondButtonReturn else {return .terminateCancel}
            model.prepareExit()
            guard model.mayConfirmExit(notices),plan == .unsavedProject || !model.projects.saveError else {return .terminateCancel}
        }
        if !model.work.live.busy {return .terminateNow}
        model.work.live.stop()
        if !model.work.live.busy {return .terminateNow}
        awaitingCaptureEnd=true
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopping = true
        model.profiles.setReady(false)
        NSApp.servicesProvider=nil
        closeCompact()
        refresh?.cancel()
        heartbeat?.invalidate()
        model.background.clear()
        model.ai.stop()
        tray.close()
        model.work.stop()
        model.mac.stop()
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        model.creditFocus()
        model.checkpointTimer()
        model.projects.flush()
        model.clearNotice?.cancel()
        model.restoreExpiry?.cancel()
        model.highlightExpiry?.cancel()
        wheel.hide()
        model.stopAwake()
        decorations.stop()
        turns.stop()
        island.hide()
        if let item { NSStatusBar.system.removeStatusItem(item) }
        edgeLog.info("Session ended")
    }
}

#if !EDGE_TESTS
@main
struct YSKlanet {
    @MainActor static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = EdgeController()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
#endif
