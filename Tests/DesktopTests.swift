import AppKit
import SwiftUI

@main @MainActor
struct DesktopTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = Suite()
        app.delegate = suite
        withExtendedLifetime(suite) { app.run() }
    }
}

@MainActor
private final class Suite: NSObject, NSApplicationDelegate {
    private var count = 0
    private var failures = 0
    private let model = EdgeModel(defaults: nil)
    private lazy var controller = EdgeController(model: model)
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await run() }
    }

    private func check(_ condition: Bool, _ label: String) {
        count += 1
        if condition { print("  OK  \(label)") }
        else { failures += 1; print("  FAIL  \(label)") }
    }

    private func wait(_ milliseconds: Int = 110) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func run() async {
        guard let screen = NSScreen.screens.first else { print("No GUI session"); exit(2) }
        print("Desktop session: \(Int(screen.frame.width)) × \(Int(screen.frame.height)) pt, safe top \(screen.safeAreaInsets.top), gap \(screen.geometry.cameraGap)")
        let prefs = Preferences()
        model.prefs = prefs
        model.settingsVisible = true
        model.beat(force: true)
        let win = controller.makeWindow()
        window = win
        win.setFrameOrigin(NSPoint(x: screen.frame.maxX + 5000, y: 0))
        win.orderFrontRegardless()
        await wait(300)
        check(win.contentView != nil && win.isVisible, "Studio hosts a native window")
        check(Images.image("Planet").size.width > 500, "Bundled planet artwork")
        for t in Theme.allCases where t.needsImage {
            check(Images.image(t.rawValue).size.width > 1200, t.rawValue + " artwork")
        }
        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        check(menu.items.count > 10 && menu.items.contains { $0.submenu?.items.count == Theme.allCases.count }, "Menu and theme submenu")
        model.beat(force: true)
        check(model.meter.cpu != nil, "CPU sample")
        check(model.meter.memory != nil, "Memory sample")
        check(model.meter.pages?.capacity==Double(ProcessInfo.processInfo.physicalMemory) && model.meter.pages?.share==model.meter.memory,"VM counters reconcile with current sample")
        print("  Power: \(model.meter.battery == nil ? "AC or unavailable" : "internal battery")")
        print("  Display reduced motion: \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
        #if EDGE_PREVIEWS
        await previews(win)
        #else
        await checkDrift(screen)
        await exercise(screen)
        await checkAI()
        await systemNotifications()
        await ConsoleTests.run { self.check($0,$1) }
        await MediaTests.run { self.check($0,$1) }
        await StudioTests.run { self.check($0,$1) }
        await BackgroundTests.run { self.check($0,$1) }
        await SevenTests.run { self.check($0,$1) }
        await WorkspaceTests.run(screen:screen) { self.check($0,$1) }
        #endif
        controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        win.orderOut(nil)
        print("\(failures == 0 ? "PASS" : "FAIL") Desktop: \(count) checks; \(failures) failed")
        fflush(nil)
        exit(failures == 0 ? 0 : 1)
    }

    // Exercise the real ObjC selectors on a background posting thread.
    // These are private centers. Nothing is posted to another app or to macOS.
    private func systemNotifications() async {
        let local=NotificationCenter()
        let space=NotificationCenter()
        let sample=EdgeModel(defaults:nil)
        sample.prefs.island=false
        sample.prefs.metrics=false
        let target=EdgeController(model:sample)
        target.observeEnvironment(local)
        target.observeWorkspace(space)
        defer {local.removeObserver(target);space.removeObserver(target)}
        let state=ProcessInfo.thermalStateDidChangeNotification
        let power=Notification.Name.NSProcessInfoPowerStateDidChange
        let display=NSApplication.didChangeScreenParametersNotification
        let contrast=NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
        func drain() async {
            await withCheckedContinuation { (token:CheckedContinuation<Void,Never>) in
                DispatchQueue.main.async {token.resume()}
            }
        }
        let outside=await withCheckedContinuation { (token:CheckedContinuation<Bool,Never>) in
            DispatchQueue.global(qos:.userInteractive).async {
                for _ in 0..<64 {
                    local.post(name:state,object:nil)
                    local.post(name:power,object:nil)
                    local.post(name:display,object:nil)
                    space.post(name:contrast,object:nil)
                }
                token.resume(returning:!Thread.isMainThread)
            }
        }
        await drain()
        check(outside,"System event regression runs off the main thread")
        check(target.postedEnvironmentEvents==256,"256 worker notifications reached the main actor")
        local.post(name:state,object:nil)
        check(target.postedEnvironmentEvents==257,"Synchronous main-thread state change retained")
        let steps:[(Notification.Name,Bool)]=[
            (NSWorkspace.screensDidSleepNotification,true),(NSWorkspace.willSleepNotification,true),
            (NSWorkspace.screensDidWakeNotification,true),(NSWorkspace.didWakeNotification,false),
            (NSWorkspace.sessionDidResignActiveNotification,true),(NSWorkspace.sessionDidBecomeActiveNotification,false)]
        for (i,pair) in steps.enumerated() {
            let name=pair.0
            await Task.detached {space.post(name:name,object:nil)}.value
            await drain()
            check(sample.suspended==pair.1,"Worker workspace transition \(i+1) preserves ordered suspension")
        }
        let launch=NSWorkspace.didLaunchApplicationNotification
        let exit=NSWorkspace.didTerminateApplicationNotification
        await Task.detached {
            space.post(name:launch,object:nil)
            space.post(name:exit,object:nil)
        }.value
        await drain()
        check(!sample.suspended,"Application notifications stay on main actor")
        await wait(70)
        check(!sample.displayName.isEmpty,"Coalesced display refresh completed")
        target.applicationWillTerminate(Notification(name:NSApplication.willTerminateNotification))
        await Task.detached {local.post(name:state,object:nil)}.value
        await drain()
        check(target.postedEnvironmentEvents==257,"Late thermal notification ignored after stop")
    }

    private final class DriftWindow:NSWindow {
        var exposed=true
        override var occlusionState:NSWindow.OcclusionState {exposed ? [.visible] : []}
        func visibility(_ state:Bool) {
            exposed=state
            NotificationCenter.default.post(name:NSWindow.didChangeOcclusionStateNotification,object:self)
        }
    }

    /// The window stays offscreen. Simulate occlusion changes without touching the user's preferences.
    private func checkDrift(_ screen:NSScreen) async {
        let win=DriftWindow(contentRect:NSRect(x:screen.frame.maxX+5100,y:0,width:420,height:260),
                            styleMask:[.borderless],backing:.buffered,defer:false)
        let view=NSHostingView(rootView:KineticArt(theme:.tide,moving:true,speed:0.5))
        view.sizingOptions=[]
        win.contentView=view
        win.orderFrontRegardless()
        defer {win.orderOut(nil)}
        func animations(_ node:NSView)->[CABasicAnimation] {
            var result=node.subviews.flatMap{animations($0)}
            if let drift=node.layer?.animation(forKey:"studio.ysk.drift") as? CABasicAnimation {
                result.append(drift)
            }
            return result
        }
        await wait(180)
        view.layoutSubtreeIfNeeded()
        let visible=animations(view)
        check(visible.count==3 && visible.allSatisfy{$0.autoreverses && $0.duration>0 && $0.keyPath=="transform"},
              "Three Core Animation drift layers when visible")
        win.visibility(false)
        check(animations(view).isEmpty,"No animations on a covered desktop")
        win.visibility(true)
        win.visibility(false)
        win.visibility(true)
        check(animations(view).count==3,"Repeated visibility changes do not multiply animations")
        view.rootView=KineticArt(theme:.plasma,moving:true,speed:0.85)
        await wait(140)
        view.layoutSubtreeIfNeeded()
        let switched=animations(view)
        check(switched.count==3 && switched.map(\.duration).sorted() != visible.map(\.duration).sorted(),
              "A speed change replaces the current animations")
        view.rootView=KineticArt(theme:.plasma,moving:false,speed:0.85)
        await wait(140)
        check(animations(view).isEmpty,"Static fallback removes all background transforms")
    }

    private func exercise(_ screen: NSScreen) async {
        model.prefs.position = .right
        model.prefs.hover = false
        model.prefs.island = true
        controller.apply()
        await wait()
        let panel = controller.island.testPanel
        check(panel.isVisible && !panel.canBecomeKey && !panel.ignoresMouseEvents, "Nonactivating island accepts clicks")
        let small = panel.frame
        check(small.maxY < screen.visibleFrame.maxY, "Floating position below menu")
        if model.motion {
            check(controller.decorations.visiblePanels.isEmpty,"No always-on cursor overlay for island-only bursts")
            controller.decorations.flyout(at:CGPoint(x:screen.frame.midX,y:screen.frame.maxY-96))
            check(controller.decorations.visiblePanels.count == 1 && !controller.decorations.samplesCursor,
                  "Island burst uses a temporary panel without coordinate polling")
            await wait(1060)
            check(controller.decorations.visiblePanels.isEmpty,"Burst panel is released after flight")
        }
        model.setExpanded(true)
        await wait(380)
        check(panel.frame.height > small.height && panel.frame.maxY == small.maxY, "Animated panel keeps top edge")
        model.pinned = true
        controller.island.hover(false)
        await wait(600)
        check(model.expanded, "Pinned island survives pointer exit")
        model.setExpanded(false)
        await wait(260)
        check(panel.frame == small && !model.pinned, "Collapse resets pin")
        model.prefs.island = false
        controller.apply()
        check(!panel.isVisible, "Island disables")
        model.prefs.metrics = false
        controller.apply()
        check(model.history.isEmpty && model.meter.cpu == nil, "Disabled monitor discards samples")
        model.startTimer()
        await wait(1100)
        model.beat()
        check(model.timer.seconds(model.seconds) < 1500, "Timer counts down")
        model.startTimer()
        check(model.timer.phase == .paused, "Timer pause")
        model.resetTimer(5, mode: .stopwatch)
        check(model.text == "00:00", "Stopwatch reset")
        model.setAwake(minutes: 1)
        check(model.isAwake && !model.awakeFailed, "Acquire idle sleep assertion")
        model.stopAwake()
        check(!model.isAwake, "End idle sleep session")
        model.prefs.desktop = true
        model.prefs.weather = true
        model.prefs.pointer = .sparkles
        controller.apply()
        await wait()
        let layers = controller.decorations.visiblePanels
        check(layers.count == (model.motion ? 3 : 1), "Decorative panels match motion settings")
        check(layers.allSatisfy { $0.ignoresMouseEvents && $0.isVisible }, "Decorations pass clicks through")
        let base = Int(CGWindowLevelForKey(.desktopWindow))
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        let background = layers.first?.level.rawValue ?? 0
        print("  Desktop levels: wallpaper \(base), Edge \(background), icons \(icons)")
        check(background == base + 1 && background < icons, "Backdrop below desktop icons")
        check(controller.decorations.samplesCursor == model.motion, "Mouse sampling is opt-in")
        if model.motion { await designLayers(screen) }
        model.prefs.reduceMotion = true
        controller.apply()
        check(!controller.decorations.samplesCursor && controller.decorations.visiblePanels.count == 1, "Reduced motion removes animated layers")
        model.togglePause()
        controller.apply()
        check(controller.decorations.visiblePanels.isEmpty && !panel.isVisible, "Hide all removes overlays")
        model.reset()
        controller.apply()
        check(model.prefs == Preferences() && !model.paused && model.timer.phase == .ready, "Safe reset")
        model.suspended = true
        controller.apply()
        check(!panel.isVisible && !controller.decorations.samplesCursor, "Suspend on session transition")
        model.suspended = false
        model.prefs.island = false
        model.prefs.language = .en
        controller.apply()
        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        check(menu.items.first?.title == "Open YSKlanet…", "English menu")
        check(menu.items.first(where:{$0.title=="Projects"})?.submenu != nil,"Project menu available by default")
        model.prefs.hideIslandContent=true
        controller.menuNeedsUpdate(menu)
        check(menu.items.first(where:{$0.title=="Projects"})?.submenu == nil,"Secondary menu hides private project titles")
        model.prefs.hideIslandContent=false
        let store = UserDefaults.standard
        store.removeObject(forKey: EdgeModel.preferencesKey)
        store.removeObject(forKey: EdgeModel.v4Key)
        store.removeObject(forKey: EdgeModel.v4LooksKey)
        store.removeObject(forKey: EdgeModel.previousKey)
        store.removeObject(forKey: EdgeModel.v3Key)
        store.removeObject(forKey: EdgeModel.oldLooksKey)
        store.removeObject(forKey: EdgeModel.looksKey)
        var legacy = Preferences()
        legacy.selected = .aurora
        legacy.pointer = .ring
        let legacyBlob = try? JSONEncoder().encode(legacy)
        store.set(legacyBlob,forKey:EdgeModel.legacyKey)
        let migrated = EdgeModel(defaults:store)
        check(migrated.theme == .aurora && migrated.prefs.pointer == .ring,"Carry 1.0 settings into 5.0")
        var second = legacy
        second.selected = .titanium
        second.gestures.secondary = .settings
        let v2 = try? JSONEncoder().encode(second)
        store.set(v2,forKey:EdgeModel.previousKey)
        let config = EdgeModel(defaults:store)
        check(config.theme == .titanium && config.prefs.gestures.secondary == .settings,"Carry explicit v2 mappings into 5.0")
        var third=second
        third.selected = .jade
        let v3=try? JSONEncoder().encode(third)
        store.set(v3,forKey:EdgeModel.v3Key)
        let imported=EdgeModel(defaults:store)
        check(imported.theme == .jade && imported.prefs.gestures[.previousButton] == .pages,"Read prior v3 preferences and supply side button defaults")
        imported.prefs.gestures[.previousButton] = .switchApps
        check(store.data(forKey:EdgeModel.v3Key)==v3 && EdgeModel(defaults:store).prefs.gestures[.previousButton] == .switchApps,"Keep v3 preference bytes intact for rollback")
        store.removeObject(forKey:EdgeModel.v3Key)
        config.page = .desk
        config.reset()
        check(config.page == .home && config.islandPage == 0,"Reset returns to Home instead of the current project")
        check(store.data(forKey:EdgeModel.legacyKey) == legacyBlob,"Preserve old settings on reset")
        check(EdgeModel(defaults:store).prefs == Preferences(),"New-format storage takes precedence")
        check(store.data(forKey:EdgeModel.previousKey) == v2, "Preserve v2 key after reset")
        store.removeObject(forKey:EdgeModel.previousKey)
        store.removeObject(forKey:EdgeModel.legacyKey)
        config.choose(.sakura)
        config.prefs.focusMinutes = 88
        let again = EdgeModel(defaults: store)
        check(again.theme == .sakura && again.prefs.focusMinutes == 88, "Preferences round-trip within test sandbox")
        config.tryScene()
        check(config.tryOn != nil && config.prefs.desktop && config.prefs.weather, "Preview applies immediately")
        let stable = EdgeModel(defaults: store)
        check(!stable.prefs.desktop && !stable.prefs.weather && stable.prefs.pointer == .off, "Try-on does not persist temporary visual settings")
        config.endTrial(keep: false)
        check(!config.prefs.desktop && config.tryOn == nil, "Preview undo")
        config.tryScene()
        config.endTrial(keep: true)
        let saved = EdgeModel(defaults: store)
        check(saved.prefs.desktop && saved.prefs.weather && saved.prefs.pointer == .sparkles, "Explicit keep persists preview")
        check(config.islandPage == 0 && config.page == .home, "Start at home, separate from a project")
        config.showIslandPage(4)
        config.changeIslandPage(by: -1)
        check(config.islandPage == 3, "Cycle back to design")
        config.changeIslandPage(by: 1)
        check(config.islandPage == 4, "Design leads to the project")
        config.changeIslandPage(by: 1)
        check(config.islandPage == 5, "Project leads to the shelf")
        config.changeIslandPage(by: 1)
        check(config.islandPage == 6, "Shelf leads to AI")
        config.changeIslandPage(by: 1)
        check(config.islandPage == 7, "AI leads to tools")
        config.changeIslandPage(by: 1)
        check(config.islandPage == 0, "Tools wrap to home or active timer")
        designActions(config,store:store)
        config.reset()
        config.tryScene()
        await wait(20_150)
        config.beat()
        check(config.tryOn == nil && config.prefs == Preferences(), "Actual 20-second automatic rollback")
        store.removeObject(forKey: EdgeModel.preferencesKey)
        store.removeObject(forKey: EdgeModel.v4Key)
        store.removeObject(forKey: EdgeModel.v4LooksKey)
        store.removeObject(forKey: EdgeModel.previousKey)
        store.removeObject(forKey: EdgeModel.v3Key)
        store.removeObject(forKey: EdgeModel.oldLooksKey)
        store.removeObject(forKey: EdgeModel.looksKey)
    }

    private func designLayers(_ screen:NSScreen) async {
        let decorations = controller.decorations
        model.prefs.acrossFullScreen = true
        controller.apply()
        check(decorations.visiblePanels.dropFirst().allSatisfy{ $0.collectionBehavior.contains(.fullScreenAuxiliary) },
              "Optional full-screen policy applied")
        model.prefs.acrossFullScreen = false
        model.prefs.silenceMotion = true
        model.resetTimer(5)
        model.startTimer()
        controller.apply()
        check(model.timerQuiet && !decorations.samplesCursor && decorations.visiblePanels.count == 1,"Quiet timer stops animated overlays")
        model.startTimer()
        controller.apply()
        check(!model.timerQuiet && decorations.samplesCursor && decorations.visiblePanels.count == 3,"Pause restores overlays")
        model.resetTimer()
        model.prefs.silenceMotion = false
        let first = decorations.visiblePanels.first
        model.risingSnow()
        model.prefs.design.plane = .behind
        model.prefs.design.transition = .iris
        model.choose(.tide)
        controller.apply()
        let panels = decorations.visiblePanels
        check(first === panels.first,"Same desktop window for animated transitions")
        if panels.count == 3, let field = panels[1].contentView as? ParticleField, let weather = field.emitter {
            check(panels[1].level.rawValue == Int(CGWindowLevelForKey(.desktopWindow))+2,"Behind-window particles")
            check(!field.isFlipped && weather.emitterPosition.y < 0 && weather.emitterShape == .line,"Snow starts below unflipped window")
            let cells = weather.emitterCells ?? []
            check(cells.count == 3 && cells.allSatisfy{ sin($0.emissionLongitude)*$0.velocity > 0 && $0.contents != nil },"All three snow layers move up")
            check(field.hitTest(.zero) == nil,"Emitter view cannot capture clicks")
        } else { check(false,"Expected three panels and an emitter") }
        model.prefs.weather = false
        model.prefs.pointer = .off
        controller.apply()
        check(!decorations.samplesCursor,"No tracking after trail off")
        model.prefs.design.parallax = true
        controller.apply()
        check(decorations.samplesCursor && decorations.visiblePanels.count == 1,"Parallax without a pointer overlay")
        model.prefs.design.parallax = false
        model.prefs.design.wind = .cursor
        model.prefs.weather = true
        controller.apply()
        check(decorations.samplesCursor,"Emitter follows mouse while enabled")
        if let field = decorations.visiblePanels.last?.contentView as? ParticleField {
            field.followWeather(.init(x:174,y:280))
            check(field.emitter?.emitterPosition == CGPoint(x:174,y:280),"Point-source position follows local input")
            field.followWeather(.init(x:-10,y:15))
            check(field.emitter?.birthRate == 0,"Emitter stops outside chosen display")
        }
        model.prefs.weather = false
        model.prefs.compactWidget = .eyes
        model.prefs.island = true
        controller.apply()
        check(decorations.samplesCursor,"Island eyes sample movement")
        model.prefs.island = false
        controller.apply()
        check(!decorations.samplesCursor && model.gaze == CGPoint(x:0.5,y:0.5),"Invisible eyes stop sampling and clear gaze")
        model.prefs.compactWidget = nil
        model.prefs.design.clickPulse = true
        controller.apply()
        check(decorations.samplesCursor && decorations.visiblePanels.last?.ignoresMouseEvents == true,"Click pulse passes all events")
        model.prefs.design.clickPulse = false
        model.prefs.design.spotlight = true
        controller.apply()
        check(decorations.samplesCursor && decorations.visiblePanels.last?.ignoresMouseEvents == true,"Spotlight never captures input")
        model.prefs.design.spotlight = false
        controller.apply()
        check(!decorations.samplesCursor,"Presentation tools stop sampling")
        let small = ParticleField(frame:.init(x:0,y:0,width:420,height:280))
        var p = Preferences()
        for item in ParticleKind.allCases {
            p.design.particle = item
            let recipe = WeatherRecipe(p,.onyx)
            let sprites = (0...2).compactMap { recipe.sprite(depth:$0,angle:0) }
            check(sprites.count == 3 && sprites.allSatisfy { $0.width == 64 && $0.height == 64 },"Sprite \(item.rawValue)")
        }
        let start = CACurrentMediaTime()
        for (i,pointer) in Pointer.allCases.enumerated() {
            small.clearPointer()
            p.pointer = pointer
            p.design.halo = Halo.allCases[i % Halo.allCases.count]
            p.design.flight = CursorFlight.allCases[i % CursorFlight.allCases.count]
            p.design.spotlight = true
            for n in 0..<90 {
                small.trail(point:.init(x:123+n%2*34,y:112+n%29),prefs:p,theme:.jade,time:start+Double(90*i+n)*0.04)
            }
            if pointer != .off {
                check((1...168).contains(small.pooledLayers),"Bounded cursor layers \(pointer.rawValue)")
            }
            small.burst(point:.init(x:135,y:119),theme:.jade,prefs:p)
            small.trail(point:.init(x:-1,y:-1),prefs:p,theme:.jade,time:start+100)
            small.clearPointer()
            check(small.pooledLayers == 0 && (small.layer?.sublayers ?? []).isEmpty,"Clear \(pointer.rawValue)")
        }
        for shape in ClickShape.allCases {
            let trial=ParticleField(frame:small.frame)
            p.design.clickShape=shape
            trial.pulse(point:.init(x:154,y:125),prefs:p,theme:.jade)
            check((1...8).contains(trial.pooledLayers),"Bounded click response \(shape.rawValue)")
            for _ in 0..<90 {trial.pulse(point:.init(x:154,y:123),prefs:p,theme:.jade)}
            check(trial.pooledLayers<=168,"Reuse layers on repeated clicks \(shape.rawValue)")
        }
        for kind in CursorFlight.allCases {
            let trial = ParticleField(frame:small.frame)
            p.design.flight = kind
            trial.burst(point:.init(x:123,y:152),theme:.jade,prefs:p)
            check(trial.pooledLayers >= 2 && trial.pooledLayers <= 24,"Burst \(kind.rawValue)")
        }
        model.prefs.pointer = .comet
        model.prefs.weather = true
        controller.apply()
        await wait(120)
    }

    private func designActions(_ config:EdgeModel, store:UserDefaults) {
        config.reset()
        config.prefs.gestures.haptic = false
        config.prefs.language = .en
        config.prefs.schedule = .daylight
        config.prefs.design.dayStart = 7
        config.prefs.screen = .builtIn
        config.prefs.metrics = false
        let original = config.prefs
        config.applyStarter(.rise)
        check(config.prefs.design.wind == .up && config.prefs.weather,"Apply upward snow preset")
        config.saveLook(2)
        config.rename(2,as:"Полярная ночь")
        config.undoLook()
        check(original == config.prefs,"Undo restores previous schedule and style")
        let reloaded = EdgeModel(defaults:store)
        check(reloaded.looks[2]?.theme == .newyear && reloaded.looks[2]?.design.wind == .up,"Restore saved scene")
        check(reloaded.looks[2]?.title == "Полярная ночь","Slot name persists")
        reloaded.recall(2)
        check(reloaded.prefs.design.wind == .up && !reloaded.prefs.metrics && reloaded.prefs.language == .en,"Recall retains nonvisual preferences")
        reloaded.saveLook(2,remove:true)
        check(EdgeModel(defaults:store).looks == SavedLook.empty,"Delete slot")
        reloaded.saveLook(-1)
        reloaded.recall(Int.max)
        check(reloaded.looks.count == 6,"Invalid slot is ignored")
        config.reset()
        let input = LocalGestures()
        if let cg = CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:2,wheel1:0,wheel2:-4,wheel3:0),
           let event = NSEvent(cgEvent:cg) {
            let accepted = input.receive(event,model:config)
            check(accepted && config.islandPage == 1 && config.expanded,"Real NSEvent routed locally without posting to macOS")
            config.prefs.gestures.enabled = false
            check(!input.receive(event,model:config) && config.islandPage == 1,"Disabled local input ignored")
            config.prefs.gestures.enabled = true
        } else { check(false,"Could not construct local scroll event") }
        var wheel = false
        config.onWheel = { wheel = true }
        config.handle(GestureStep(kind:.secondary,direction:1))
        check(wheel, "Secondary click defaults to orbit menu")
        config.prefs.gestures.secondary = .settings
        var settingsRequested = false
        config.onOpen = { settingsRequested = true }
        if let right = NSEvent.mouseEvent(with:.rightMouseDown,location:.init(x:65,y:30),modifierFlags:[],
                                          timestamp:0,windowNumber:0,context:nil,eventNumber:1,clickCount:1,pressure:1) {
            input.receive(right,model:config)
            check(settingsRequested && config.page == .island,"Secondary click opens island controls")
        } else { check(false,"Could not create local secondary click") }
        config.prefs.gestures.pinch = .scale
        config.handle(GestureStep(kind:.pinch,direction:1),haptic:false)
        config.handle(GestureStep(kind:.pinch,direction:1),haptic:false)
        check(config.prefs.scale == .large,"Pinch clamps at largest width")
        for a in GestureAction.allCases {
            if a == .sample { continue } // Only the user may start the macOS color sampler.
            config.prefs.gestures.rotate = a
            let before = config.gestureCount
            config.handle(GestureStep(kind:.rotate,direction:-1),haptic:false)
            config.handle(GestureStep(kind:.rotate,direction:1),haptic:false)
            check(config.gestureCount == before + 2,"Gesture dispatch \(a.rawValue)")
        }
        config.prefs.gestures.pinch = .theme
        config.prefs.design.dim = 0.4
        let loaded = EdgeModel(defaults:store)
        check(loaded.prefs.gestures.pinch == .theme && loaded.prefs.design.dim == 0.4,"Gesture and finish persistence")
        let keys = JSONEncoder()
        let safe = (try? keys.encode(config.prefs)).flatMap { String(data:$0,encoding:.utf8) } ?? ""
        check(!safe.contains("mouseLocation") && !safe.contains("gaze") && !safe.contains("timestamp"),"No coordinates or event timing in persisted preferences")
    }

    #if EDGE_PREVIEWS
    private func previews(_ win: NSWindow) async {
        model.onSettingsChanged = nil
        model.prefs.reduceMotion = false
        model.fixtureForScreenshots()
        model.systemReduced = false
        model.prefs.position = .right
        model.displayName = "MacBook"
        if ProcessInfo.processInfo.environment["YSK_SEVEN_PREVIEW"] == "1" {
            await previewSeven(win)
            return
        }
        if ProcessInfo.processInfo.environment["YSK_INPUT_PREVIEW"] == "1" {
            model.openMac(.input)
            model.mac.sideKey = .shift
            model.mac.sideTap = .mini
            model.mac.sideFavorites=true
            model.mac.choices.debounce=40
            model.mac.choices.group = .custom
            model.mac.choices.bounceKeys=[0,5,49]
            model.mac.choices.threeTap=true
            await wait(450)
            save(win,name:"input-grid")
            win.setContentSize(NSSize(width:862,height:632))
            await wait(450)
            save(win,name:"input-grid-small")
            model.prefs.language = .en
            await wait(400)
            save(win,name:"input-grid-en")
            return
        }
        if ProcessInfo.processInfo.environment["YSK_EDGE_PREVIEW"] == "1" {
            await edgePreview(win)
            return
        }
        if ProcessInfo.processInfo.environment["YSK_AI_PREVIEW"] == "1" {
            await previewAI(win)
            return
        }
        model.page = .desk
        await wait(300)
        save(win,name:"first-launch")
        model.projects.update { book in
            book.list[0].title = "Монтаж выпуска"
            book.list[0].use(.video, .ru)
            book.list[0].steps[0].done = true
            book.list[0].steps[1].done = true
            let today=PlanDay(model.date)
            for i in book.list[0].steps.indices where i>=2 {book.list[0].steps[i].due=today.plus(i-2)}
            book.list[0].memo = "Начать с крупного плана трекпада.\nНа свайпе показать смену проекта и короткий след у курсора."
            book.list[0].focusSeconds = 2840
            book.list[0].colors = [0xff8b46,0xffdb9f,0x346ed7,0x153b80,0x071325]
            book.list[0].shelf = [
                Material(kind:.web,title:"Референсы",content:"https://developer.apple.com/design/",pinned:true),
                Material(kind:.snippet,title:"Описание выпуска",content:"{project} · {date}"),
                Material(kind:.web,title:"Материалы для монтажа",content:"https://www.apple.com/final-cut-pro/")]
            let initial = book.active
            book.create("YSKlanet",color:.ice,kind:.development)
            book.create("Айдентика канала",color:.teal,kind:.design)
            book.active = initial
        }
        model.projects.edit(model.projects.book.projects[1].id) {item in
            if !item.steps.isEmpty {item.steps[0].due=PlanDay(model.date)}
        }
        await panelPreview(ProjectTransfer(model:model),size:NSSize(width:530,height:456),name:"project-template")
        await panelPreview(ProjectTransfer(model:model,recovery:true),size:NSSize(width:530,height:354),name:"project-copy")
        let demoCounters=AgentUsageView(model:model,jobs:AICenter.examples(model),example:true){_ in}
        await panelPreview(demoCounters,size:NSSize(width:706,height:464),name:"agent-usage")
        let emptyCounters=AgentUsageView(model:model,jobs:[],example:false){_ in}
        await panelPreview(emptyCounters,size:NSSize(width:618,height:350),name:"agent-usage-empty")
        let updateRows=[
            UpdateRow(title:"Studio",bundle:"example.studio",team:"STUDIO0001",current:"3.6 (204)",offered:"3.7 (211)",verdict:.newer),
            UpdateRow(title:"Preview Lab",bundle:"example.preview",team:"EXAMPLE002",current:"2.4 (92)",offered:"2.4 (92)",verdict:.same),
            UpdateRow(title:"Recorder",bundle:"example.record",team:"DEMO000003",current:"1.2 (10)",offered:"1.3 (14)",verdict:.untrusted)]
        await panelPreview(UpdateTable(model:model,rows:updateRows),size:NSSize(width:605,height:386),name:"update-table")
        let healthDetail=VStack(spacing:8) {Block {EconomyRow(model:self.model);Rule();MemoryPanel(model:self.model,expanded:true)}}
        let framed=healthDetail.padding(16).frame(width:605,height:284).background(model.skin.background)
        await panelPreview(framed,size:NSSize(width:605,height:284),name:"quiet-memory")
        let demoFolder="file:///Users/demo/Movies/Studio"
        if let create=FinderRequest.parse([demoFolder+"/"],mode:.newFile,user:"demo"),
           let move=FinderRequest.parse(["Cut%201.mov","Cut%202.mov","Intro.mov"].map{demoFolder+"/"+$0},mode:.move,user:"demo") {
            await panelPreview(FinderReview(model:model,request:create),size:NSSize(width:605,height:316),name:"finder-create")
            await panelPreview(FinderReview(model:model,request:move),size:NSSize(width:620,height:386),name:"finder-move")
        }
        let agenda=Agenda(model:model,selected:nil)
        await panelPreview(agenda,size:NSSize(width:600,height:523),name:"agenda")
        model.work.apps.illustrate()
        model.work.audio.illustrate()
        model.work.devices.illustrate()
        if let frame=Images.image("aurora").cgImage(forProposedRect:nil,context:nil,hints:nil) {
            model.work.media.illustrate(frame)
            let marks=[FrameMark(kind:.crop,zone:ImageZone(a:.init(x:0.1,y:0.12),b:.init(x:0.86,y:0.9))),
                       FrameMark(kind:.mask,zone:ImageZone(a:.init(x:0.25,y:0.16),b:.init(x:0.48,y:0.24))),
                       FrameMark(kind:.arrow,zone:ImageZone(a:.init(x:0.35,y:0.48),b:.init(x:0.57,y:0.62))),
                       FrameMark(kind:.outline,zone:ImageZone(a:.init(x:0.58,y:0.57),b:.init(x:0.77,y:0.76)))]
            let editor=FrameEditor(model:model,frame:frame,marks:marks)
            await panelPreview(editor,size:NSSize(width:742,height:545),name:"frame-editor")
            let region=RegionControls(model:model,frame:frame,selected:marks[0].zone)
            await panelPreview(region,size:NSSize(width:670,height:502),name:"window-region")
        }
        let folder=FileManager.default.temporaryDirectory
        let stub=folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
        if (try? FileManager.default.createDirectory(at:stub,withIntermediateDirectories:false)) != nil {
            let documents=["План монтажа.md","Субтитры выпуска.srt","Три варианта подписи.txt","Описание для команды.txt"]
                .map{stub.appendingPathComponent($0)}
            for file in documents {try? Data(String(repeating:file.lastPathComponent,count:40).utf8).write(to:file)}
            _=model.work.transit.collect(documents,ru:true)
            if let last=model.work.transit.rows.last {model.work.transit.selected.remove(last.id)}
            await panelPreview(TransitView(model:model),size:NSSize(width:378,height:352),name:"temporary-shelf")
            model.work.transit.clear()
            await panelPreview(TransitView(model:model),size:NSSize(width:348,height:288),name:"empty-shelf")
            model.work.music.illustrate(stub)
            try? FileManager.default.removeItem(at:stub)
        }
        if let access=LocalAccess(folder,kind:.folder),model.work.exports.add(access,name:"Монтаж выпуска.mov",owner:model.project.id,now:0),let record=model.work.exports.items.first {
            record.signal.expected=212_000_000
            record.signal.receive(FileStamp(identity:1,size:119_000_000,modified:2),now:2)
            record.signal.receive(FileStamp(identity:1,size:126_000_000,modified:4),now:4)
        }
        model.work.clips.draft="Проверить титры и звук.\n\n00:03  Крупный план трекпада\n00:08  Перелистывание проектов"
        model.page = .workbench
        for tab in WorkTool.allCases {
            model.work.tab=tab
            await wait(330)
            save(win,name:"tool-"+tab.rawValue)
        }
        win.setContentSize(NSSize(width:862,height:632))
        model.prefs.language = .en
        for tab in WorkTool.allCases {
            model.work.tab=tab
            await wait(230)
            save(win,name:"small-"+tab.rawValue)
        }
        model.prefs.language = .ru
        win.setContentSize(NSSize(width:1100,height:764))
        model.work.tab = .media
        model.page = .mac
        model.mac.feed.emit(.movie,"Экспорт завершён · MP4",date:model.date)
        model.mac.feed.emit(.device,"Подключено · Studio Headphones",date:model.date.addingTimeInterval(60))
        model.mac.feed.emit(.focus,"Время вышло",date:model.date.addingTimeInterval(240))
        let savedChoices=model.mac.choices
        for scene in QuickPage.allCases {
            model.mac.quickPage=scene
            let size=QuickPage.size(for:1080)
            await panelPreview(Compact(model:model,size:size,close:{}),size:size,name:"quick-"+scene.id)
        }
        model.mac.choices.skin = .factory
        model.mac.quickPage = .favorites
        model.mac.setFavorites(StarterSet.production.links)
        let short=QuickPage.size(for:640)
        await panelPreview(Compact(model:model,size:short,close:{}),size:short,name:"quick-eight")
        model.mac.quickPage = .project
        model.mac.choices.skin = .graphite
        model.prefs.hideIslandContent=true
        await panelPreview(Compact(model:model,size:short,close:{}),size:short,name:"quick-private")
        model.prefs.hideIslandContent=false
        model.mac.choices=savedChoices
        model.page = .workbench
        model.work.tab = .files
        for n in 1...3 {
            model.work.clips.section=n
            await wait(240)
            save(win,name:"tool-files-"+String(n))
        }
        model.work.clips.section=0
        model.page = .mac
        for small in [false,true] {
            win.setContentSize(small ? NSSize(width:862,height:632):NSSize(width:1100,height:764))
            model.prefs.language = small ? .en:.ru
            for pane in MacPane.allCases {
                model.mac.page=pane
                await wait(265)
                save(win,name:(small ? "mac-en-":"mac-")+pane.rawValue)
            }
        }
        model.prefs.language = .ru
        win.setContentSize(NSSize(width:1100,height:764))
        model.mac.page = .catalog
        model.mac.choices.readouts=["cpu","download"]
        for skin in StudioSkin.allCases {
            model.mac.choices.skin=skin
            await wait(265)
            save(win,name:"skin-"+skin.rawValue)
            for page in [Page.settings,.desk,.style,.monitor] {
                model.page=page
                await wait(265)
                save(win,name:"skin-"+skin.rawValue+"-"+String(describing:page))
            }
            model.page = .mac
        }
        model.mac.choices.skin = .planet
        model.mac.choices.readouts=nil
        model.page = .workbench
        if ProcessInfo.processInfo.environment["YSK_TOOLS_PREVIEW"] == "1" {
            await workIslandPreview()
            return
        }
        for page in Page.allCases {
            model.page = page
            await wait(360)
            save(win, name: String(describing: page))
        }
        model.page = .desk
        let circle = controller.wheel.makePanel(model)
        circle.setFrameOrigin(NSPoint(x:7000,y:0))
        circle.orderFrontRegardless()
        await wait(240)
        save(circle,name:"wheel")
        circle.orderOut(nil)
        let exampleSheet = NSWindow(contentRect:.init(x:6750,y:0,width:555,height:406),styleMask:[.borderless],backing:.buffered,defer:false)
        exampleSheet.isReleasedWhenClosed = false
        exampleSheet.contentView = NSHostingView(rootView: DeskDialog(model:model,mode:.palette).preferredColorScheme(.dark))
        exampleSheet.orderFrontRegardless()
        await wait(180)
        save(exampleSheet,name:"commands")
        exampleSheet.setContentSize(NSSize(width:472,height:262))
        exampleSheet.contentView = NSHostingView(rootView:DeskDialog(model:model,mode:.newProject).preferredColorScheme(.dark))
        await wait(180)
        save(exampleSheet,name:"create")
        exampleSheet.setContentSize(NSSize(width:358,height:228))
        exampleSheet.contentView = NSHostingView(rootView:FloatingMemo(model:model))
        await wait(180)
        save(exampleSheet,name:"note")
        exampleSheet.orderOut(nil)
        do { try EffectsPreview.render(); check(true,"96 native frames for ten directional cursor effects") }
        catch { check(false,"Animation preview failed") }
        win.setContentSize(NSSize(width:862,height:632))
        await wait(300)
        save(win,name:"desk-small")
        win.setContentSize(NSSize(width:1100,height:764))
        model.prefs.design.transition = .instant
        model.saveLook(0)
        model.rename(0,as:"Вечер")
        model.applyStarter(.rise)
        model.saveLook(1)
        model.rename(1,as:"Зима")
        model.page = .scenes
        await wait(260)
        save(win,name:"saved")
        model.page = .weather
        model.previewTime = 0.8
        await wait(320)
        save(win,name:"rise")
        if ProcessInfo.processInfo.environment["EDGE_WEATHER_FRAMES"] == "1" {
            await weatherFrames(win)
        }
        model.previewTime = nil
        model.undoLook()
        model.page = .pointer
        model.prefs.pointer = .prism
        model.prefs.design.halo = .ring
        await wait(280)
        save(win,name:"trails")
        model.prefs.pointer = .off
        model.prefs.design.halo = .off
        for theme in Theme.allCases {
            model.page = .style
            model.choose(theme)
            await wait(380)
            save(win, name: theme.rawValue)
        }
        model.choose(.rosette)
        model.prefs.design.palette.recolor(.sunset)
        await wait(240)
        save(win,name:"creative")
        model.choose(.newyear)
        model.page = .island
        model.companion = true
        model.prefs.position = .automatic
        win.setContentSize(NSSize(width: 862, height: 632))
        await wait(300)
        save(win, name: "compact")
        model.prefs.language = .en
        model.page = .style
        win.setContentSize(NSSize(width: 1020, height: 752))
        await wait(300)
        save(win, name: "english")
        model.prefs.language = .ru
        let island = controller.island
        if let screen = NSScreen.screens.first {
            island.apply(screen: screen)
            await wait(160)
            save(island.testPanel, name: "capsule")
            model.prefs.compactWidget = .eyes
            await wait()
            save(island.testPanel,name:"eyes")
            model.prefs.compactWidget = nil
            model.setExpanded(true)
            await wait(370)
            save(island.testPanel, name: "expanded")
            model.prefs.hideIslandContent = true
            await wait(240)
            save(island.testPanel,name:"private-island")
            model.prefs.hideIslandContent = false
            model.islandPage = 5
            await wait(315)
            save(island.testPanel,name:"shelf")
            model.islandPage = 0
            await wait(315)
            save(island.testPanel,name:"timer")
            model.islandPage = 1
            await wait(315)
            save(island.testPanel, name: "tools")
            model.islandPage = 2
            await wait(315)
            save(island.testPanel, name: "calendar")
            model.islandPage = 3
            model.prefs.design.skin = .contour
            await wait(320)
            save(island.testPanel, name:"design-island")
            model.islandPage = 0
            model.prefs.position = .notch
            model.prefs.scale = .small
            model.setExpanded(false)
            island.apply(screen: screen)
            await wait(320)
            save(island.testPanel, name: "notch")
            island.hide()
            await workIslandPreview()
        }
    }

    private func workIslandPreview() async {
        guard let screen=NSScreen.screens.first else {return}
        let island=controller.island
        model.prefs.position = .right
        model.prefs.island=true
        model.setExpanded(true);model.showIslandPage(7)
        for size in Scale.allCases {
            model.prefs.scale=size
            island.apply(screen:screen)
            await wait(450)
            save(island.testPanel,name:"tool-island-"+size.rawValue)
        }
        model.prefs.hideIslandContent=true
        await wait(250)
        save(island.testPanel,name:"tool-private")
        island.hide()
    }

    // Crops the particle playground of our own in-memory view. Never reads the screen.
    private func weatherFrames(_ window:NSWindow) async {
        guard let view = window.contentView else { check(false,"Weather preview unavailable"); return }
        let folder = URL(fileURLWithPath:".build/WeatherFrames",isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for i in 0..<72 {
                model.previewTime = Double(i)/24
                await wait(24)
                try autoreleasepool {
                    view.layoutSubtreeIfNeeded()
                    view.displayIfNeeded()
                    guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { throw CocoaError(.coderInvalidValue) }
                    view.cacheDisplay(in:view.bounds,to:rep)
                    let scale = Double(rep.pixelsWide)/view.bounds.width
                    let rect = CGRect(x:241*scale,y:151*scale,width:830*scale,height:170*scale)
                    guard let cg = rep.cgImage?.cropping(to:rect),
                          let bytes = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
                    else { throw CocoaError(.coderInvalidValue) }
                    try bytes.write(to:folder.appendingPathComponent(String(format:"%03d.png",i)),options:.atomic)
                }
            }
            check(true,"72 deterministic frames from the native weather preview")
        } catch { check(false,"Weather preview export failed") }
    }

    private func previewSeven(_ win:NSWindow) async {
        model.page = .desk
        for language in Language.allCases {
            model.prefs.language=language
            let ru=language == .ru
            let suffix=language.rawValue
            await panelPreview(DeskDialog(model:model,mode:.welcome).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:696,height:486),name:"welcome-"+suffix)
            model.projects.update {book in
                book=ProjectBook(language)
                book.list[0].title=ru ? "Монтаж выпуска":"Episode edit"
                book.list[0].use(.video,language)
                let first=book.list[0].steps[0].id,second=book.list[0].steps[1].id
                book.list[0].toggle(first);book.list[0].toggle(second)
                book.list[0].steps[2].due=PlanDay(model.date)
                book.list[0].steps[3].due=PlanDay(model.date).plus(2)
                book.list[0].memo=ru ? "Начать с крупного плана трекпада.\nПоказать смену проекта на свайпе.":"Start with a close-up of the trackpad.\nSwitch projects with a swipe."
                book.list[0].handoff=ru ? "Сверить монтаж с раскадровкой":"Check the cut against the storyboard"
                book.list[0].shelf=[
                    Material(kind:.folder,title:ru ? "Материалы выпуска":"Episode assets",bookmark:Data([31]),pinned:true),
                    Material(kind:.web,title:ru ? "Референсы":"References",content:"https://developer.apple.com/design/",pinned:true),
                    Material(kind:.snippet,title:ru ? "Описание выпуска":"Video description",content:"{project} · {date}")]
                let initial=book.active
                book.create(ru ? "Сайт студии":"Studio site",color:.teal,kind:.design,lang:language)
                book.create(ru ? "Исследование":"Research",color:.ice,kind:.research,lang:language)
                book.active=initial
                if let template=PlanTemplate(book.current,as:ru ? "Выпуск канала":"Channel episode") {book.saveTemplate(template)}
            }
            await panelPreview(DeskDialog(model:model,mode:.resume).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:714,height:483),name:"resume-"+suffix)
            await panelPreview(DeskDialog(model:model,mode:.library).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:724,height:504),name:"library-"+suffix)
            await panelPreview(DeskDialog(model:model,mode:.profiles).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:680,height:496),name:"profiles-"+suffix)
            await panelPreview(DeskDialog(model:model,mode:.editors).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:532,height:468),name:"editors-"+suffix)
            if let folder=try? SevenTests.exampleFolder() {
                let demo=folder.deletingLastPathComponent().appendingPathComponent("Preview-"+UUID().uuidString)
                defer {try? FileManager.default.removeItem(at:demo)}
                let clean=demo.appendingPathComponent("YSK Activity",isDirectory:true)
                try? FileManager.default.createDirectory(at:demo,withIntermediateDirectories:false)
                try? FileManager.default.moveItem(at:folder,to:clean)
                model.beat(force:true)
                if model.ai.attach(clean,remember:false) {
                    for kind in SignalKind.allCases {model.ai.setSignal(kind,enabled:true)}
                    await wait(340)
                    await panelPreview(ProcessDesk(model:model){_ in}.environment(\.studioSkin,model.skin)
                        .background(model.skin.background).foregroundStyle(.white).tint(model.skin.accent),
                        size:NSSize(width:654,height:644),name:"sources-"+suffix)
                    check(model.ai.jobs.count==5 && model.ai.jobs.allSatisfy{!$0.inactive(model.date)},"Receipts rendered in source preview")
                    model.ai.stop()
                } else {check(false,"Could not link source preview")}
                try? FileManager.default.removeItem(at:folder)
                model.fixtureForScreenshots()
            } else {check(false,"Missing source preview")}
            for width in [1100,862] {
                win.setContentSize(NSSize(width:width,height:width==862 ? 632:764))
                await wait(410)
                save(win,name:"home-\(width)-"+suffix)
            }
            await panelPreview(DeskDialog(model:model,mode:.identity).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:736,height:523),name:"type-"+suffix)
            if ProcessInfo.processInfo.environment["YSK_SEVEN_FAST"]=="1" {continue}
            let marks:[StudioMark]=[.fold,.orbit,.layers,.quiet,.knot,.layers]
            for (i,font) in InterfaceFace.allCases.enumerated() {
                ReadingStyle.shared.use(font)
                model.mark=marks[i]
                await wait(265)
                save(win,name:"font-"+font.id+"-"+suffix)
                if ProcessInfo.processInfo.environment["YSK_SEVEN_COMPARE"]=="1" {
                    // Same window and content for every option. No production branding change.
                    for mark in StudioMark.allCases {
                        model.mark=mark
                        await wait(355)
                        save(win,name:"try-"+font.id+"-"+mark.id+"-"+suffix)
                    }
                    model.mark=marks[i]
                }
                if ProcessInfo.processInfo.environment["YSK_SEVEN_METRICS"]=="1" {
                    model.page = .style
                    await wait(265)
                    save(win,name:"head-"+font.id+"-"+suffix)
                    model.page = .desk
                }
            }
            ReadingStyle.shared.use(.native)
            model.mark = .layers
            model.page = .mac
            model.mac.page = .catalog
            await wait(355)
            save(win,name:"browse-"+suffix)
            model.page = .ai
            model.ai.showingExample=true
            await wait(355)
            save(win,name:"summary-"+suffix)
            model.ai.showingExample=false
            model.page = .settings
            await wait(355)
            save(win,name:"settings-"+suffix)
            model.page = .style
            await wait(355)
            save(win,name:"design-"+suffix)
            model.page = .desk
            model.mark = .fold
            let size=NSSize(width:372,height:610)
            model.mac.quickPage = .favorites
            await panelPreview(Compact(model:model,size:size,close:{}),size:size,name:"quick-start-"+suffix)
            await panelPreview(DeskDialog(model:model,mode:.palette).environment(\.studioSkin,model.skin)
                .font(.planet(13,525)),size:NSSize(width:555,height:406),name:"palette-"+suffix)
        }
    }

    private func panelPreview<V:View>(_ view:V,size:NSSize,name:String) async {
        let view=NSHostingView(rootView:view.preferredColorScheme(.dark))
        view.sizingOptions=[]
        let bounds=NSRect(x:(NSScreen.main?.frame.maxX ?? 1600)+6000,y:0,width:size.width,height:size.height)
        let panel=NSWindow(contentRect:bounds,styleMask:.borderless,backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false
        panel.contentView=view
        panel.orderFrontRegardless()
        await wait(325)
        save(panel,name:name)
        panel.orderOut(nil)
    }

    private func save(_ window: NSWindow, name: String) {
        guard let view = window.contentView else { check(false, "View missing"); return }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            check(false, "Bitmap missing"); return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { check(false, "PNG"); return }
        let url = URL(fileURLWithPath: ".build/Previews/\(name).png")
        do { try data.write(to: url, options: .atomic); check(data.count > 500, "Snapshot \(name)") }
        catch { check(false, "Write failed \(error.localizedDescription)") }
    }
    #endif
}

extension Suite {
    private func checkAI() async {
        let local = EdgeModel(defaults:nil)
        let hub = local.ai
        let examples = AICenter.examples(local)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("status.json")
        func encode(_ jobs:[AIJob]) throws -> Data {
            try JSONEncoder().encode(AIFile(version:1,tasks:jobs))
        }
        func settle() async { try? await Task.sleep(for:.milliseconds(350)) }
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            defer { hub.stop(); try? FileManager.default.removeItem(at:dir) }
            let valid = try encode(examples)
            try valid.write(to:url,options:.atomic)
            check(AIFile.decode(valid)?.count == 4,"AI reads example tasks")
            let report=AgentReport(examples+examples)
            check(report.jobs.count==3 && report.unreported==1 && report.reached==1 && report.total==12565 &&
                  report.input==8700 && report.output==3865,"Per-job usage is counted once despite duplicate snapshots")
            check(report.jobs.first?.id=="research" && report.jobs.last?.id=="design","Highest reported totals first")
            let large=TokenSnapshot(input:1_000_000_000,output:1_000_000_000,budget:1)
            check(large.valid && large.total==2_000_000_000 && large.fill==1 && large.reached,"Large counts clamp the visual bar without overflow")
            let invalidTokens=[TokenSnapshot(input:-1,output:2),TokenSnapshot(input:Int.max,output:2),
                               TokenSnapshot(input:12,output:0,budget:0),TokenSnapshot(input:8,output:12,budget:Int.min)]
            for counter in invalidTokens {
                var job=examples[1]
                job.usage=counter
                let payload=try encode([job])
                check(!counter.valid && counter.total==0 && AIFile.decode(payload)==nil,"Invalid account counters rejected before aggregation")
            }
            var invalidThread=examples[0]
            invalidThread.threadKey="not-a-key"
            let invalidThreadData=try encode([invalidThread])
            check(AIFile.decode(invalidThreadData)==nil,"Reject malformed thread keys")
            check(AIFile.bytes(dir,name:"../status.json",limit:16384)==nil,"No relative status path")
            let duplicate = try encode(examples + [examples[0]])
            check(AIFile.decode(duplicate) == nil,"AI rejects duplicate IDs")
            var broken = examples[0]
            broken.progress = 100
            var invalid = try encode([broken])
            check(AIFile.decode(invalid) == nil,"Only finished tasks have 100 percent")
            broken = examples[3]
            broken.result = "../open-me.command"
            invalid = try encode([broken])
            check(AIFile.decode(invalid) == nil,"Unsafe result names rejected")
            check(hub.attach(dir,remember:false),"Folder accepted in app sandbox")
            await settle()
            check(hub.active.count == 3 && hub.history.count == 1 && hub.finished == nil,"Hydration has no completion banner")
            check(local.islandAI?.progress == 64,"Measured progress on compact island")
            hub.selected = "design"
            check(local.islandAI?.state == .review && local.islandAI?.progress == nil,"Manual pin supports unknown progress")
            local.prefs.hideIslandContent = true
            check(local.islandAI == nil, "Privacy hides live progress")
            local.prefs.hideIslandContent = false
            let other = AIJob(id:"design",agent:"Designer",project:"Demo",title:"Cover",detail:"Ready",state:.complete,
                              updated:Date().timeIntervalSince1970,progress:100)
            let end = AIJob(id:"design",agent:examples[2].agent,project:examples[2].project,title:"Cover",detail:"Ready",state:.complete,
                            updated:Date().timeIntervalSince1970,progress:100)
            check(!other.completes(examples[2],at:Date()) && !end.completes(end,at:Date()) &&
                  !end.completes(examples[2],at:Date().addingTimeInterval(301)) && !end.completes(nil,at:Date()) &&
                  end.completes(examples[2],at:Date()), "Only current transitions from the same project and agent raise completion")
            try encode([examples[0],end]).write(to:url,options:.atomic)
            await settle()
            check(hub.active.count == 1 && hub.selected == nil && local.islandAI?.state == .complete,
                  "Atomic replacement, unpin and completion banner")
            try Data("bad".utf8).write(to:url,options:.atomic)
            await settle()
            check(hub.unavailable && local.islandAI == nil,"Broken feed hides stale progress")
            try valid.write(to:url,options:.atomic)
            await settle()
            check(!hub.unavailable && hub.jobs.count == 4,"Watcher recovers on valid file")
            check(hub.current(at:local.date.addingTimeInterval(4000))?.id == "design","Stale tasks yield to review")
            hub.showingExample = true
            check(local.islandAI?.id == "cut" && hub.active.count == 3,"Demo never replaces live feed")
            hub.showingExample = false
            let saved = UserDefaults(suiteName:"ai.test." + UUID().uuidString)!
            let first = AIHub(defaults:saved)
            check(first.attach(dir),"Remember scoped AI folder")
            first.stop()
            let restored = AIHub(defaults:saved)
            restored.restore()
            await settle()
            check(restored.active.count == 3 && !restored.unavailable,"Remembered AI folder after relaunch")
            restored.stop(forget:true)
            let now = Date().timeIntervalSince1970
            let active = CodexChat(id:"codex-0123456789abcdef01234567",title:"A task",project:"Beta",state:.running,started:now-5,updated:now)
            let idle = CodexChat(id:"codex-0123456789abcdef01234568",title:"A reply",project:"Alpha",state:.answered,started:now-10,updated:now-3)
            let live = CodexFeed(version:1, checked:now, live:true, chats:[active,idle])
            let path = dir.appendingPathComponent("codex.json")
            try JSONEncoder().encode(live).write(to:path,options:.atomic)
            await settle()
            check(hub.observing && hub.feed?.chats.count == 2 && hub.jobs.count == 5,"Codex feed merges one active task only")
            check(hub.current(at:Date())?.id == active.id && hub.current(at:Date())?.progress == nil,"Island shows Codex activity without made-up percent")
            check(!hub.jobs.contains(where:{ $0.id == idle.id }),"Answered chats do not get fake task completions")
            var manual = examples[0]
            manual.threadKey = active.id
            try encode([manual]).write(to:url,options:.atomic)
            await settle()
            check(hub.active.count == 1 && hub.current(at:Date())?.progress == 64,"Skill card overrides the live turn")
            check(live.merged(with:[],now:now+95).isEmpty,"Dead observer expires")
            let next = CodexChat(id:active.id,title:"Next request",project:"Beta",state:.running,started:now+10,updated:now+10)
            let newer = CodexFeed(version:1,checked:now+10,live:true,chats:[next])
            check(newer.merged(with:[manual],now:now+10).contains(where:{ $0.id == next.id }),"New turn returns even after a manual update on a previous turn")
            let snapshot = CodexFeed(version:1,checked:now,live:false,chats:[active,idle])
            try JSONEncoder().encode(snapshot).write(to:path,options:.atomic)
            await settle()
            check(!hub.observing && hub.feed?.chats.count == 2 && hub.active == [manual],"One-shot snapshots only populate Codex tab")
            try Data("bad".utf8).write(to:path,options:.atomic)
            let deadline=ContinuousClock.now.advanced(by:.seconds(2))
            while hub.feed != nil,ContinuousClock.now<deadline {try? await Task.sleep(for:.milliseconds(20))}
            check(hub.feed == nil,"A malformed optional feed drops the previous snapshot")
            check(!hub.unavailable && hub.jobs == [manual],"Invalid optional feed cannot affect normal tasks")
            hub.stop(forget:true)
            check(hub.jobs.isEmpty && local.islandAI == nil && hub.folder == nil,"Disconnect clears feed")
            try FileManager.default.moveItem(at:url,to:dir.appendingPathComponent("other"))
            try FileManager.default.createSymbolicLink(at:url,withDestinationURL:dir.appendingPathComponent("other"))
            check(AIFile.read(dir) == nil,"Reader ignores status symlinks")
        } catch { check(false,"AI test error \(error)") }
    }

    #if EDGE_PREVIEWS
    private func edgePreview(_ win:NSWindow) async {
        model.page = .edges
        for style in PerimeterStyle.allCases {
            var options=PerimeterOptions.preset(style)
            options.enabled=false
            model.prefs.design.perimeter=options
            await wait(340)
            save(win,name:"edge-"+style.rawValue)
        }
        win.setContentSize(NSSize(width:862,height:632))
        model.prefs.language = .en
        model.prefs.design.perimeter=PerimeterOptions.preset(.garland)
        await wait(340)
        save(win,name:"edge-small")
        model.prefs.language = .ru
        model.prefs.design.perimeter=PerimeterOptions.preset(.frost)
        model.prefs.design.perimeter.reverse=true
        await wait(340)
        save(win,name:"edge-small-ru")
        let gallery=EdgeProof()
        await panelPreview(gallery,size:NSSize(width:990,height:735),name:"edge-gallery")
        model.prefs.design.perimeter=PerimeterOptions()
    }

    private func previewAI(_ win:NSWindow) async {
        model.page = .ai
        await wait(320)
        save(win,name:"ai-empty")
        model.ai.showingExample = true
        await wait(450)
        save(win,name:"ai-center")
        await wait(750)
        save(win,name:"ai-center-later")
        if ProcessInfo.processInfo.environment["YSK_AI_MOVIE"] == "1" {
            for i in 0..<96 {
                model.previewTime = Double(i)/24
                await wait(52)
                save(win,name:String(format:"ai-frame-%03d",i))
            }
            model.previewTime = nil
        }
        win.setContentSize(NSSize(width:862,height:632))
        await wait(300)
        save(win,name:"ai-small")
        model.ai.showingExample = false
        // Foundation turns even the resolved physical temp directory into
        // /var, a symlink. Exercise the exact no-symlink production policy.
        let dir = URL(fileURLWithPath:".build",isDirectory:true).appendingPathComponent(UUID().uuidString,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            defer { model.ai.stop(); try? FileManager.default.removeItem(at:dir) }
            let items = AICenter.examples(model)
            let url = dir.appendingPathComponent("status.json")
            try JSONEncoder().encode(AIFile(version:1,tasks:items)).write(to:url)
            check(items.allSatisfy(\.valid) && AIFile.read(dir)?.count==items.count,"Read demo feed through the canonical temporary directory")
            check(model.ai.attach(dir,remember:false),"Fixture accepted")
            await wait(340)
            save(win,name:"ai-live")
            controller.activityPanel.show(model)
            await wait(320)
            if let inspector=controller.activityPanel.testPanel {
                save(inspector,name:"background-panel")
                controller.activityPanel.toggle()
                await wait(250)
                save(inspector,name:"background-single")
                let mark=ProcessInfo.processInfo.systemUptime
                model.background.schedule(.job("cut"),minutes:5,model:model,now:mark-300)
                model.background.tick(model,now:mark)
                await wait(300)
                save(inspector,name:"task-check")
                model.background.cancel(.job("cut"))
                controller.activityPanel.close()
            }
            model.prefs.language = .en
            await wait(340)
            save(win,name:"ai-en-small")
            model.prefs.language = .ru
            model.prefs.scale = .small
            controller.apply()
            model.showIslandPage(6)
            model.fixtureForScreenshots()
            await wait(350)
            save(controller.island.testPanel,name:"ai-mini")
            model.setExpanded(true)
            await wait(420)
            save(controller.island.testPanel,name:"ai-island")
            model.prefs.hideIslandContent = true
            await wait(300)
            save(controller.island.testPanel,name:"ai-private")
            model.prefs.hideIslandContent = false
            controller.island.hide()
            try JSONEncoder().encode(AIFile(version:1,tasks:[items[0]])).write(to:url,options:.atomic)
            await wait(500)
            save(win,name:"ai-one")
            model.beat(force:true)
            let base=Date().timeIntervalSince1970-225
            for (step,percent) in [7,12,22,44,55,61,72,89].enumerated() {
                let current=AIJob(id:"session",agent:"Renderer",project:"Короткий фильм",title:"Экспорт «Декабрь»",
                    detail:"Готово \(percent * 12) из 1200 кадров",state:.running,updated:base+Double(step)*31,progress:percent)
                try JSONEncoder().encode(AIFile(version:1,tasks:[current])).write(to:url,options:.atomic)
                await wait(230)
            }
            check(model.ai.changes.count==8,"Native progress trace fixture")
            await panelPreview(AIDetail(model:model,id:"session",example:false),
                               size:NSSize(width:493,height:471),name:"task-detail")
        } catch { check(false,"AI preview error \(error)") }
    }
    #endif
}
