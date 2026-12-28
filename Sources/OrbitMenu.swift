import SwiftUI
import AppKit

extension OrbitAction: NamedChoice {
    var names: (String,String) {
        switch self {
        case .transit: ("Временная полка","Temporary shelf")
        case .agenda: ("План проектов","Schedule")
        case .clipboard: ("История буфера","Clipboard history")
        case .nextTrack: ("Следующий трек","Next track")
        case .transport: ("Плеер · пуск и пауза","Play or pause audio")
        case .catalog: ("Каталог","Tool browser")
        case .mirror: ("Зеркало","Mirror")
        case .feed: ("События","Activity")
        case .batch: ("Серия файлов","Batch files")
        case .hideContent: ("Скрыть данные","Hide content")
        case .cleaner: ("Очистка","Clean up")
        case .apps: ("Программы","Apps")
        case .display: ("Экраны","Displays")
        case .brew: ("Homebrew","Homebrew")
        case .desk: ("Проект","Project")
        case .focus: ("Таймер","Timer")
        case .shelf: ("Полка","Shelf")
        case .nextProject: ("Следующий проект","Next project")
        case .previousProject: ("Предыдущий проект","Previous project")
        case .memo: ("Заметка","Note")
        case .search: ("Поиск","Search")
        case .sample: ("Пипетка","Eyedropper")
        case .style: ("Темы","Themes")
        case .pointer: ("Курсор","Pointer")
        case .gestures: ("Трекпад","Trackpad")
        case .monitor: ("Показатели","Stats")
        case .clips: ("Фрагмент","Snippet")
        case .rose: ("Снег вверх","Rising snow")
        case .newProject: ("Новый проект","New project")
        case .tools: ("Инструменты","Tools")
        case .mix: ("Звук","Sound")
        case .media: ("Медиа и текст","Media and OCR")
        case .outputs: ("Экспорт","Exports")
        case .switchApps: ("Окна","Windows")
        case .devices: ("Устройства","Devices")
        case .player: ("Плеер","Player")
        case .files: ("Файлы","Files")
        }
    }

    var symbol: String {
        switch self {
        case .transit: StationLink.transit.symbol
        case .agenda: StationLink.agenda.symbol
        case .clipboard: StationLink.clipboard.symbol
        case .nextTrack: "forward.end"
        case .transport: "playpause"
        case .catalog: "square.grid.2x2"
        case .mirror: StationLink.mirror.symbol
        case .feed: StationLink.feed.symbol
        case .batch: StationLink.batch.symbol
        case .hideContent: "eye.slash"
        case .cleaner: StationLink.cleaner.symbol
        case .apps: StationLink.apps.symbol
        case .display: StationLink.display.symbol
        case .brew: StationLink.brew.symbol
        case .desk: "checklist"
        case .focus: "timer"
        case .shelf: "tray"
        case .nextProject: "arrow.right"
        case .previousProject: "arrow.left"
        case .memo: "square.and.pencil"
        case .search: "magnifyingglass"
        case .sample: "eyedropper"
        case .style: "paintbrush"
        case .pointer: "cursorarrow.rays"
        case .gestures: "hand.draw"
        case .monitor: "waveform.path.ecg"
        case .clips: "text.quote"
        case .rose: "snowflake"
        case .newProject: "plus"
        case .tools: "switch.2"
        case .mix: WorkTool.audio.symbol
        case .media: WorkTool.media.symbol
        case .outputs: WorkTool.watch.symbol
        case .switchApps: WorkTool.windows.symbol
        case .devices: WorkTool.devices.symbol
        case .player: WorkTool.player.symbol
        case .files: WorkTool.files.symbol
        }
    }
}

extension EdgeModel {
    func performOrbit(_ action: OrbitAction) {
        switch action {
        case .transit: follow(.transit)
        case .agenda: follow(.agenda)
        case .clipboard: follow(.clipboard)
        case .nextTrack: work.music.step(1)
        case .transport: work.music.toggle()
        case .catalog: openMac(.catalog)
        case .mirror: follow(.mirror)
        case .feed: follow(.feed)
        case .batch: follow(.batch)
        case .hideContent: prefs.hideIslandContent=true
        case .cleaner: follow(.cleaner)
        case .apps: follow(.apps)
        case .display: follow(.display)
        case .brew: follow(.brew)
        case .desk: openDesk()
        case .tools: workIsland()
        case .mix: openTool(.audio)
        case .media: openTool(.media)
        case .outputs: openTool(.watch)
        case .switchApps: openTool(.windows)
        case .devices: openTool(.devices)
        case .player: openTool(.player)
        case .files: openTool(.files)
        case .focus: startTimer()
        case .shelf:
            if paused { togglePause() }
            prefs.island = true
            showIslandPage(5)
            setExpanded(true)
            pinned = true
        case .nextProject, .previousProject:
            guard projects.book.projects.count > 1 else { openDesk(.newProject); return }
            cycleProject(action == .nextProject ? 1 : -1)
            if running && prefs.island {
                showIslandPage(4)
                setExpanded(true)
            } else { openDesk() }
        case .memo: onPad?()
        case .search: openDesk(.palette)
        case .sample: sampleColor()
        case .style: page = .style; onOpen?()
        case .pointer: page = .pointer; onOpen?()
        case .gestures: page = .gestures; onOpen?()
        case .monitor: page = .monitor; onOpen?()
        case .clips: if project.shelf.count < 48 { openDesk(.snippet) } else { openDesk() }
        case .rose: risingSnow(toggle:true)
        case .newProject: openDesk(.newProject)
        }
    }
}

struct OrbitWheel: View {
    var model: EdgeModel
    let cancel: () -> Void
    let choose: (OrbitAction) -> Void
    @State private var hovered: Int?
    private var slots: [OrbitAction] { model.prefs.orbitActions }

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors:[Color(hex:0x173b6b), Color(hex:0x091b32),Color.rail],
                                         center:.center,startRadius:10,endRadius:135))
                .overlay(Circle().strokeBorder(Color(hex:0x4c6b92).opacity(0.7),lineWidth:1))
            Circle().stroke(Color.line,style:StrokeStyle(lineWidth:1,dash:[2,4])).frame(width:210,height:210)
            Circle().stroke(Color.line,lineWidth:1).frame(width:145,height:145)
            ForEach(0..<8,id:\.self) { i in
                let action = slots[i]
                let angle = Double(i) * .pi / 4
                Button { choose(action) } label: {
                    Image(systemName:action.symbol).font(.system(size:20,weight:.medium))
                        .foregroundStyle(hovered == i ? Color.canvas : .white)
                        .frame(width:47,height:47)
                        .background(hovered == i ? Color.solar : Color(hex:0x173455),in:Circle())
                        .contentShape(Circle())
                }.buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hovered = i } else if hovered == i { hovered = nil }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(i+1))),modifiers:[])
                    .offset(x:sin(angle)*105,y:-cos(angle)*105)
                    .help(model.label(action)).accessibilityLabel(model.label(action))
            }
            Button(action:cancel) {
                VStack(spacing:4) {
                    if model.mark == .quiet {Image(systemName:"xmark").frame(width:44,height:44)}
                    else {StudioEmblem(mark:model.mark,compact:true).frame(width:44,height:44)}
                    if let hovered {
                        let action = slots[hovered]
                        Text(action == .focus && model.timer.phase != .ready ? model.playTitle + " " + model.text : model.label(action))
                            .font(.system(size:13,weight:.semibold)).foregroundStyle(Color.solar)
                            .lineLimit(2).multilineTextAlignment(.center).frame(width:116,height:33)
                    } else {
                        Text("YSKlanet").font(.system(size:14,weight:.semibold))
                        Text(model.l("Закрыть","Close")).font(.system(size:11)).foregroundStyle(Color.muted)
                    }
                }.frame(width:130,height:130).contentShape(Circle())
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                .accessibilityLabel(model.l("Закрыть меню","Close menu"))
        }.frame(width:282,height:282)
            .foregroundStyle(.white).preferredColorScheme(.dark)
            .animation(model.animating ? .easeOut(duration:0.14) : nil, value:hovered)
    }
}

@MainActor
final class OrbitMenuController: NSObject, NSWindowDelegate {
    private final class WheelWindow: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    }
    private var panel: NSPanel?
    private var timeout: Task<Void,Never>?

    func makePanel(_ model: EdgeModel) -> NSPanel {
        let win = WheelWindow(contentRect:NSRect(x:0,y:0,width:282,height:282),
                              styleMask:[.borderless],backing:.buffered,defer:false)
        win.isReleasedWhenClosed = false
        win.isRestorable = false
        win.hidesOnDeactivate = true
        win.title = model.l("Круговое меню YSKlanet","YSKlanet orbit menu")
        win.isOpaque = false
        win.hasShadow = true
        win.backgroundColor = .clear
        win.level = .init(rawValue:NSWindow.Level.statusBar.rawValue + 4)
        win.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        win.delegate = self
        let host = NSHostingView(rootView:OrbitWheel(model:model,cancel:{ [weak self] in self?.hide() }) { [weak self,weak model] item in
            self?.hide()
            model?.performOrbit(item)
        })
        host.sizingOptions = []
        win.contentView = host
        return win
    }
    func show(_ model: EdgeModel) {
        guard model.deskSheet == nil,model.canUsePersonalUI else { return }
        if panel?.isVisible == true { hide(); return }
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        let area = screen.visibleFrame.insetBy(dx: 8,dy: 8)
        let win = makePanel(model)
        panel = win
        let x = min(max(area.minX,point.x-141),area.maxX-282)
        let y = min(max(area.minY,point.y-141),area.maxY-282)
        win.setFrameOrigin(NSPoint(x:x,y:y))
        NSApp.activate(ignoringOtherApps:true)
        win.makeKeyAndOrderFront(nil)
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for:.seconds(18))
            if !Task.isCancelled { self?.hide() }
        }
    }
    func windowDidResignKey(_ notification: Notification) { if panel?.isVisible == true { hide() } }
    func hide() {
        timeout?.cancel()
        timeout = nil
        let old = panel
        panel = nil
        old?.orderOut(nil)
    }
}

struct OrbitSettings: View {
    @Bindable var model: EdgeModel
    @State private var showChoices = false
    var body: some View {
        Block {
            SettingRow(icon:"circle.hexagongrid",title:model.l("Круговое меню", "Orbit menu"),
                       detail:model.l("⌘L в YSKlanet. Сектора от 1 до 8 по часовой стрелке, начиная сверху.",
                                      "⌘L in YSKlanet. Slots 1 to 8, clockwise from the top.")) {
                HStack {
                    Button(model.l("Настроить","Customize")) { showChoices.toggle() }.buttonStyle(EdgeButton())
                    Button(model.l("Открыть","Open")) { model.onWheel?() }.buttonStyle(EdgeButton(tint:model.skin.accent))
                }
            }
            if showChoices {
                ForEach(0..<8,id:\.self) { i in
                    Rule()
                    ChoiceRow(model:model,icon:model.prefs.orbitActions[i].symbol,
                              title:model.l("Сектор","Slot") + " \(i+1)",
                              value:Binding(get:{ model.prefs.orbitActions[i] },set:{ model.prefs.orbitActions[i] = $0 }))
                }
                Button(model.l("Сбросить сектора","Reset slots")) { model.prefs.orbitActions = OrbitAction.defaults }
                    .buttonStyle(EdgeButton()).padding(.bottom,12)
            }
        }
    }
}
