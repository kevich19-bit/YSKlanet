import SwiftUI
import AppKit

struct IslandView: View {
    let model: EdgeModel
    var preview = false
    @State private var dropping = false
    var opened: Bool { preview || model.expanded }
    var floating: Bool { preview || model.floating }
    var header: CGFloat { preview ? 34 : model.panelHeader }
    var tone: Color { model.tone }

    var body: some View {
        let style = model.prefs.design
        let r: Double = style.shape == .sharp ? 7 : (style.shape == .pill ? (opened ? 36 : 24) : (opened ? 23 : 16))
        let corners = UnevenRoundedRectangle(topLeadingRadius: floating ? r : 0,
                                              bottomLeadingRadius: r, bottomTrailingRadius: r,
                                              topTrailingRadius: floating ? r : 0)
        VStack(spacing: 0) {
            headerView
            if opened {
                VStack(spacing: 8) {
                    ZStack {
                        pageContent
                            .id(model.islandPage)
                            .transition(.asymmetric(insertion: .offset(x: CGFloat(model.islandDirection)*54).combined(with:.opacity),
                                                     removal: .offset(x: CGFloat(model.islandDirection)*(-54)).combined(with:.opacity)))
                    }.frame(height:104).clipped()
                    controls
                }
                .animation(model.animating && style.islandMotion != .none ? .easeOut(duration:0.19) : nil, value:model.islandPage)
                .frame(height: 154)
                .padding(.horizontal, 12).padding(.bottom, 12).padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            switch style.skin {
            case .black, .contour: Color.black
            case .graphite:
                LinearGradient(colors:[Color(hex:0x1e2025),Color(hex:0x07080b)],startPoint:.topLeading,endPoint:.bottomTrailing)
            case .accent:
                Color.black
                LinearGradient(colors:[tone.opacity(0.29),tone.opacity(0.065)],startPoint:.topLeading,endPoint:.bottomTrailing)
            case .glass:
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.55)
            }
            if !floating {
                VStack(spacing:0) { Color.black.frame(height:header); Spacer(minLength:0) }
            }
        }
        .overlay(alignment:.bottom) {
            if style.progressLine && !opened, let job = model.islandAI, !job.inactive(model.date), let p = job.progress {
                AIMeter(value:p, color:job.state.color).padding(.horizontal,18)
            } else if style.progressLine && !opened && model.timer.phase != .ready && model.timer.mode == .countdown {
                GeometryReader { proxy in
                    Capsule().fill(tone).frame(width:proxy.size.width * model.timer.progress(model.seconds),height:2)
                }.frame(height:2).padding(.horizontal,18)
            }
        }
        .clipShape(corners)
        .overlay {
            if style.skin == .contour { corners.strokeBorder(tone.opacity(0.8),lineWidth:1.35) }
            else if floating { corners.strokeBorder(.white.opacity(0.15),lineWidth:1) }
        }
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .tint(tone)
        .overlay {
            if dropping { corners.strokeBorder(Color.solar,lineWidth:2).allowsHitTesting(false) }
            else if opened && (model.islandPage == 4 || model.islandPage == 5), let notice = model.notice {
                Text(notice).font(.caption).lineLimit(2).padding(8)
                    .background(Color.canvas,in:RoundedRectangle(cornerRadius:7)).allowsHitTesting(false)
            }
        }
        .dropDestination(for:URL.self) { urls, _ in
            guard !preview, !model.prefs.hideIslandContent else { return false }
            model.showIslandPage(5)
            model.setExpanded(true)
            return model.addFiles(urls, to:model.project.id)
        } isTargeted: { hovering in
            if !preview && !model.prefs.hideIslandContent { dropping = hovering }
        }
    }

    private var leftSymbol: String {
        if model.isAwake { return "cup.and.saucer.fill" }
        guard model.prefs.metrics else { return model.theme.icon }
        switch model.prefs.compactWidget ?? .charge {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .charge: return model.meter.pluggedIn ? "bolt.fill" : model.theme.icon
        case .logo, .eyes: return "globe"
        }
    }

    private var leftText: String {
        guard model.prefs.metrics else { return "YSK" }
        switch model.prefs.compactWidget ?? .charge {
        case .cpu: return MeterReading.percent(model.meter.cpu)
        case .memory: return MeterReading.percent(model.meter.memory)
        case .charge: return model.meter.batteryText
        case .logo, .eyes: return "YSK"
        }
    }

    private var headerView: some View {
        Button {
            if !preview {
                if !opened && model.awakeBatteryWarning {model.onOverview?();return}
                if !opened && model.islandAI != nil { model.showIslandPage(6) }
                else if !opened && !model.prefs.hideIslandContent && (model.work.exports.live || model.work.music.playing || model.work.devices.event != nil) {model.showIslandPage(7)}
                model.setExpanded(!model.expanded)
            }
        } label: {
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    if !opened && model.awakeBatteryWarning {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(tone)
                        Text("∞").foregroundStyle(tone)
                    } else if let job = model.islandAI {
                        Image(systemName: job.inactive(model.date) ? "clock" : "sparkles").foregroundStyle(job.state.color)
                        Text(job.inactive(model.date) ? "AI" : job.progress.map { "\($0)%" } ?? "AI")
                            .foregroundStyle(job.state.color)
                    } else if !opened && !model.prefs.hideIslandContent,let export=model.work.exports.featured {
                        Image(systemName:export.signal.phase == .quiet ? "pause.circle" : "arrow.down.circle").foregroundStyle(tone)
                        Text(export.signal.share.map{String(Int($0*100))+"%"} ?? "EX").monospacedDigit()
                    } else if !opened && !model.prefs.hideIslandContent && model.work.music.playing {
                        if model.animating && model.work.music.showLevels {
                            PlaybackMeter(deck:model.work.music,tint:tone,compact:true).frame(width:32,height:16)
                        } else {Image(systemName:"waveform").foregroundStyle(tone)}
                    } else if model.prefs.compactWidget == .eyes {
                        IslandEyes(model:model)
                    } else {
                        Image(systemName: leftSymbol)
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(tone)
                        Text(leftText).foregroundStyle(.white.opacity(0.94))
                    }
                }
                Spacer(minLength: 3)
                if floating && !opened {
                    Capsule().fill(tone.opacity(0.35)).frame(width: 19, height: 3)
                    Spacer(minLength: 3)
                }
                HStack(spacing: 5) {
                    if model.timer.phase == .running || model.timer.phase == .paused {
                        Image(systemName: model.timer.phase == .paused ? "pause.fill" : "timer")
                            .font(.system(size: 11)).foregroundStyle(tone)
                        Text(model.text).font(.system(size: model.text.count > 5 ? 10 : 12, weight: .semibold))
                    } else if model.timer.phase == .finished {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(tone)
                        Text("00:00")
                    } else {
                        Text(model.timeOfDay)
                        if floating {
                            Image(systemName: opened ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(Color.muted)
                        }
                    }
                }
            }
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .padding(.horizontal, 15).frame(maxWidth: .infinity)
            .frame(height: header).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(opened ? model.l("Свернуть островок", "Collapse island") : model.l("Открыть островок", "Expand island"))
        .accessibilityValue(islandStatus)
    }

    private var islandStatus: String {
        if !opened && model.awakeBatteryWarning {return model.l("На батарее. Открыть управление режимом без сна","On battery. Open keep-awake controls")}
        guard let job = model.islandAI else { return "" }
        if job.inactive(model.date) { return model.l("Нет обновлений","No updates") }
        return job.agent + ", " + job.title + ", " + job.state.label(model.prefs.language) + (job.progress.map { ", \($0)%" } ?? "")
    }

    private var timerCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Label(model.timerTitle, systemImage: model.timer.mode == .countdown ? "timer" : "stopwatch")
                    .font(.system(size: 12, weight: .medium))
                Text(model.text).monospacedDigit()
                    .font(.system(size: 29, weight: .semibold, design: .rounded))
                if model.prefs.metrics {
                    HStack(spacing: 10) {
                        Text("CPU  \(MeterReading.percent(model.meter.cpu))")
                        Text("RAM  \(MeterReading.percent(model.meter.memory))")
                    }.font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.83))
                }
            }
            Spacer(minLength: 2)
            IconControl(symbol: "arrow.counterclockwise", label: model.l("Сбросить", "Reset")) {
                model.resetTimer()
            }
            IconControl(symbol: model.timer.phase == .running ? "pause.fill" : "play.fill",
                        label: model.playTitle, tint: tone, size: 37) { model.startTimer() }
        }
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity).frame(height: 104)
        .background {
            Landscape(theme: model.theme,palette:model.prefs.design.palette)
            LinearGradient(colors: [.black.opacity(0.77), .black.opacity(0.15), .black.opacity(0.5)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                Capsule().fill(tone).frame(width: proxy.size.width * model.timer.progress(model.seconds), height: 3)
            }.frame(height: 3).padding(.horizontal, 15)
        }
    }

    private var appCard: some View {
        HStack(spacing: 2) {
            ForEach(model.prefs.hideIslandContent ? MacTool.base : model.project.shortcuts, id: \.self) { tool in
                Button {
                    if !model.pinned { model.setExpanded(false) }
                    model.launch(tool)
                } label: {
                    VStack(spacing: 10) {
                        Image(systemName: tool.symbol).font(.system(size: 21, weight: .medium))
                            .foregroundStyle(tone)
                        Text(model.toolName(tool)).font(.system(size: 11, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(maxWidth: .infinity).frame(height: 76)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 104)
        .background(tone.opacity(0.105), in: RoundedRectangle(cornerRadius: 16))
    }

    private var designCard: some View {
        VStack(spacing:10) {
            HStack(spacing:12) {
                IconControl(symbol:"chevron.left",label:model.l("Предыдущая тема","Previous theme"),size:25) {
                    model.choose(model.theme.moving(-1))
                }
                Text(model.name(model.theme)).font(.system(size:15,weight:.semibold)).lineLimit(1)
                    .frame(maxWidth:.infinity)
                IconControl(symbol:"chevron.right",label:model.l("Следующая тема","Next theme"),size:25) {
                    model.choose(model.theme.next)
                }
            }
            HStack(spacing:14) {
                IconControl(symbol:"display",label:model.l("Фон","Background"),tint:model.prefs.desktop ? tone : nil) {
                    model.prefs.desktop.toggle()
                }
                IconControl(symbol:"sparkles",label:model.l("Частицы","Particles"),tint:model.prefs.weather ? tone : nil) {
                    model.prefs.weather.toggle()
                }
                IconControl(symbol:"snowflake",label:model.l("Снег вверх","Rising snow"),
                            tint:model.prefs.weather && model.prefs.design.particle == .snow && model.prefs.design.wind == .up ? tone : nil) {
                    model.risingSnow(toggle:true)
                }
                IconControl(symbol:"cursorarrow.rays",label:model.l("Следующий след","Next trail"),
                            tint:model.prefs.pointer != .off ? tone : nil) {
                    model.prefs.pointer = model.prefs.pointer.shifted(1)
                }
                IconControl(symbol:"scope",label:model.l("Прожектор","Spotlight"),
                            tint:model.prefs.design.spotlight ? tone : nil) { model.prefs.design.spotlight.toggle() }
            }
        }.padding(.horizontal,13)
            .frame(maxWidth:.infinity).frame(height:104)
            .background {
                Landscape(theme:model.theme,palette:model.prefs.design.palette)
                Color.black.opacity(0.59)
            }.clipShape(RoundedRectangle(cornerRadius:16))
    }

    @ViewBuilder private var pageContent: some View {
        switch model.islandPage {
        case 1: appCard
        case 2: IslandCalendar(model: model)
        case 3: designCard
        case 6: AIIsland(model:model)
        case 7: WorkIsland(model:model,preview:preview)
        case 4,5:
            if model.prefs.hideIslandContent {
                Button { model.openDesk() } label: {
                    Label(model.l("Открыть проект в окне", "Open project in window"),systemImage:"eye.slash")
                }.buttonStyle(EdgeButton(large:true)).frame(height:104)
            } else if model.islandPage == 4 { projectCard }
            else { shelfCard }
        default:
            if model.timer.phase == .ready {
                IslandOverview(model:model,preview:preview)
            } else { timerCard }
        }
    }

    private var projectCard: some View {
        let p = model.project
        return VStack(spacing: 7) {
            HStack(spacing:7) {
                Circle().fill(Color(hex:p.color.rawValue)).frame(width:8,height:8)
                Button { model.openDesk() } label: {
                    Text(p.title).font(.system(size:15,weight:.semibold)).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                }.buttonStyle(.plain)
                if model.projects.book.projects.count > 1 {
                    FlatIcon(symbol:"chevron.left",label:model.l("Предыдущий проект","Previous project")) { model.cycleProject(-1) }
                    FlatIcon(symbol:"chevron.right",label:model.l("Следующий проект","Next project")) { model.cycleProject(1) }
                }
                FlatIcon(symbol:"square.and.pencil",label:model.l("Заметка","Note"),color:.solar) { model.onPad?() }
            }
            HStack(spacing:9) {
                if let step = p.next {
                    Button { model.toggleTask(step.id) } label: {
                        Image(systemName:"circle").font(.system(size:18)).foregroundStyle(Color.solar).frame(width: 24,height:28)
                    }.buttonStyle(.plain).accessibilityLabel(model.l("Выполнить","Complete") + " " + step.title)
                    Button { model.openDesk() } label: {
                        Text(step.title).font(.system(size:13)).lineLimit(2).multilineTextAlignment(.leading)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }.buttonStyle(.plain)
                } else {
                    Button(p.steps.isEmpty ? model.l("Добавить первую задачу","Add first task") : model.l("Все задачи выполнены","All tasks complete")) {
                        model.openDesk()
                    }.buttonStyle(.plain).foregroundStyle(Color.muted).frame(maxWidth:.infinity,alignment:.leading)
                }
                IconControl(symbol:model.timer.phase == .running ? "pause.fill":"play.fill",
                            label:model.playTitle,tint:.solar,size:30) { model.startTimer() }
            }.frame(height:36)
            GeometryReader { geo in
                Capsule().fill(Color.line)
                Capsule().fill(Color.solar).frame(width:geo.size.width*Double(p.completed)/Double(max(1,p.steps.count)))
            }.frame(height:2)
        }.padding(.horizontal,15).frame(maxWidth:.infinity).frame(height:104)
            .background(LinearGradient(colors:[Color(hex:0x142c4c),Color(hex:0x0b192c)],startPoint:.topLeading,endPoint:.bottomTrailing),
                        in: RoundedRectangle(cornerRadius:13))
            .id(p.id).transition(.opacity).animation(model.animating ? .easeOut(duration:0.18) : nil, value:p.id)
    }

    private var shelfCard: some View {
        let p = model.project
        let materials = p.pins + p.shelf.filter { !$0.pinned }
        return VStack(alignment:.leading,spacing:4) {
            HStack(spacing: 6) {
                Button { model.openDesk() } label: {
                    Text(p.title).lineLimit(1).font(.system(size:13,weight:.semibold))
                }.buttonStyle(.plain)
                Spacer()
                if !p.pins.isEmpty {
                    Button(model.l("Набор","Open set")) { model.openDesk(.openPins) }.buttonStyle(.plain).foregroundStyle(Color.solar)
                }
                FlatIcon(symbol:"magnifyingglass",label:model.l("Найти","Search")) { model.openDesk(.palette) }
                FlatIcon(symbol:"tray.full",label:model.l("Временная полка","Temporary shelf")) {model.openTransit()}
                FlatIcon(symbol:"plus",label:model.l("Добавить","Add")) { model.openDesk(); model.chooseFiles() }
            }
            if materials.isEmpty {
                Button { model.openDesk(); model.chooseFiles() } label: {
                    Label(model.l("Перетащите файл сюда", "Drop a file here"),systemImage:"tray.and.arrow.down")
                        .foregroundStyle(Color.muted).frame(maxWidth:.infinity).frame(height:42)
                }.buttonStyle(.plain)
            } else {
                HStack(spacing: 4) {
                    ForEach(Array(materials.prefix(4))) { file in
                        Button { model.useMaterial(file) } label: {
                            VStack(spacing:5) {
                                Image(systemName:file.kind.symbol).font(.system(size:16)).foregroundStyle(Color.solar)
                                Text(file.kind == .web ? CleanInput.web(file.content)?.host ?? file.title : file.title)
                                    .lineLimit(1).truncationMode(.middle).font(.system(size:11))
                            }.frame(maxWidth:.infinity).frame(height:48).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(file.kind == .web ? file.content : file.title)
                    }
                }
            }
        }.padding(.horizontal,14).frame(maxWidth:.infinity).frame(height:104)
            .background(Color.tile,in:RoundedRectangle(cornerRadius:13))
    }

    private var controls: some View {
        let symbols = [model.timer.phase == .ready ? "house":"timer","square.grid.2x2","calendar","paintbrush","checklist","tray","sparkles","switch.2"]
        let titles = [model.timer.phase == .ready ? model.title(.home):model.l("Таймер","Timer"),model.l("Приложения","Apps"),
                      model.l("Календарь","Calendar"),model.l("Оформление","Design"),
                      model.l("Проект","Project"),model.l("Полка","Shelf"),model.title(.ai),model.title(.workbench)]
        return HStack(spacing:3) {
            ForEach([0,1,2,3,4,5,6,7],id:\.self) { i in
                Button { model.showIslandPage(i) } label: {
                    Image(systemName:symbols[i]).font(.system(size:15,weight:.medium))
                        .foregroundStyle(model.islandPage == i ? Color.solar : Color.muted)
                        .frame(maxWidth:.infinity).frame(height:31)
                        .background(model.islandPage == i ? Color.solar.opacity(0.13) : Color.clear,
                                    in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                }.buttonStyle(.plain).help(titles[i]).accessibilityLabel(titles[i])
                    .accessibilityAddTraits(model.islandPage == i ? .isSelected : [])
            }
            Color.line.frame(width:1,height:19).padding(.horizontal,4)
            FlatIcon(symbol:"cup.and.saucer",label:model.isAwake ? model.awakeRemaining :
                        model.l("Не засыпать 30 минут","Stay awake for 30 minutes"),color:model.isAwake ? .solar : .muted) {
                if model.isAwake { model.stopAwake() } else { model.setAwake(minutes:30) }
            }
            FlatIcon(symbol:model.pinned ? "pin.fill":"pin",
                     label:model.pinned ? model.l("Открепить","Unpin") : model.l("Закрепить","Pin"),
                     color:model.pinned ? .solar : .muted) { model.pinned.toggle() }
            FlatIcon(symbol:"gearshape",label:model.l("Настройки","Settings")) {
                model.page = .island
                model.onOpen?()
                if !model.pinned { model.setExpanded(false) }
            }
            FlatIcon(symbol:"chevron.up", label:model.l("Свернуть","Collapse")) { model.setExpanded(false) }
        }.frame(height:42).padding(.horizontal,3)
    }
}

private struct IslandEyes: View {
    let model: EdgeModel
    var body: some View {
        let gaze = model.gaze
        HStack(spacing:4) {
            ForEach(0..<2,id:\.self) { _ in
                Capsule().fill(model.tone)
                    .frame(width:12,height:16)
                    .overlay {
                        Circle().fill(Color.canvas).frame(width:6.5,height:6.5)
                            .overlay(alignment:.topTrailing) { Circle().fill(.white).frame(width:2,height:2) }
                            .offset(x:(gaze.x-0.5)*5.1, y:(1-gaze.y)*4.0)
                    }
            }
        }
        .animation(model.animating ? .easeOut(duration:0.10) : nil, value:gaze)
        .accessibilityLabel(model.l("Глазки","Eyes"))
    }
}

@MainActor
private final class IslandHost: NSHostingView<IslandView> {
    var entered: ((Bool) -> Void)?
    let gestures = LocalGestures()
    private let fingers=TouchRelay()
    override func touchesBegan(with event:NSEvent) {fingers.sample(event,in:self,model:rootView.model)}
    override func touchesMoved(with event:NSEvent) {fingers.sample(event,in:self,model:rootView.model)}
    override func touchesEnded(with event:NSEvent) {fingers.sample(event,in:self,model:rootView.model)}
    override func touchesCancelled(with event:NSEvent) {fingers.cancel()}
    private var tracking: NSTrackingArea?


    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { entered?(true) }
    override func mouseExited(with event: NSEvent) { entered?(false) }
    override func otherMouseDown(with event:NSEvent) {
        if !gestures.receive(event,model:rootView.model) {super.otherMouseDown(with:event)}
    }
    override func scrollWheel(with event: NSEvent) {
        if !gestures.receive(event, model: rootView.model) { super.scrollWheel(with: event) }
    }
    override func rightMouseDown(with event:NSEvent) {
        if !gestures.receive(event, model:rootView.model) { super.rightMouseDown(with:event) }
    }
    override func magnify(with event: NSEvent) { gestures.receive(event, model: rootView.model) }
    override func rotate(with event: NSEvent) { gestures.receive(event, model: rootView.model) }
    override func smartMagnify(with event: NSEvent) { gestures.receive(event, model: rootView.model) }
}

@MainActor
final class IslandController {
    private let model: EdgeModel
    private let panel = GlassPanel(level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1),
                                   acceptsInput: true, fullscreen: true)
    private var animation: Timer?
    private var pending: Task<Void, Never>?
    private var screen: NSScreen?
    private var target: CGRect = .zero
    var flyout: ((CGPoint) -> Void)?

    init(model: EdgeModel) {
        self.model = model
        let host = IslandHost(rootView: IslandView(model: model))
        host.sizingOptions = []
        host.allowedTouchTypes = [.indirect]
        host.entered = { [weak self] value in self?.hover(value) }
        panel.contentView = host
        panel.title = "YSKlanet • Dynamic Island"
        model.onExpand = { [weak self] _ in self?.position(animated: true) }
        model.onFinish = { [weak self] in self?.announce() }
    }

    func apply(screen: NSScreen) {
        self.screen = screen
        if !model.running || !model.prefs.island { hide(); return }
        position(animated: false)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        pending?.cancel()
        animation?.invalidate()
        panel.orderOut(nil)
        model.expanded = false
        model.pinned = false
        target = .zero
    }

    func hover(_ inside: Bool) {
        guard panel.isVisible else { return }
        pending?.cancel()
        if inside {
            guard model.prefs.hover, !model.expanded else { return }
            pending = Task { [weak self, delay = model.prefs.hoverDelay] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, self.model.prefs.hover, self.containsPointer else { return }
                if self.model.islandAI != nil { self.model.showIslandPage(6) }
                self.model.setExpanded(true)
            }
        } else {
            if animation?.isValid != true && !containsPointer {
                flyout?(NSEvent.mouseLocation)
            }
            guard model.expanded && !model.pinned else { return }
            scheduleClose(after: 0.55)
        }
    }

    func scheduleClose(after delay: Double) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, !self.model.pinned, !self.containsPointer else { return }
            self.model.setExpanded(false)
        }
    }

    private var containsPointer: Bool { panel.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) }

    private func announce() {
        guard model.running, !model.mac.cleaning.active, model.prefs.island else { return }
        model.islandPage = 0
        model.setExpanded(true)
        scheduleClose(after: 5)
    }

    private func position(animated: Bool) {
        guard let screen else { return }
        let layout = screen.geometry.layout(position: model.prefs.position, scale: model.prefs.scale,
                                            expanded: model.expanded, companion: model.companion)
        model.floating = layout.floating
        model.panelHeader = layout.header
        let end = layout.frame
        guard target != end || !panel.isVisible else { return }
        target = end
        animation?.invalidate()
        let style = model.prefs.design.islandMotion
        guard animated && model.motion && style != .none && panel.isVisible else {
            panel.setFrame(end, display: true)
            return
        }
        let start = panel.frame
        let began = CACurrentMediaTime()
        let duration = style == .quick ? 0.13 : (style == .spring ? 0.39 : (model.expanded ? 0.275 : 0.20))
        let timer = Timer(timeInterval: 1.0/60, repeats: true) { [weak self] timer in
            let finished = MainActor.assumeIsolated {
                guard let self else { return true }
                let t = min(1, (CACurrentMediaTime() - began) / duration)
                let ease: Double
                if style == .spring && self.model.expanded {
                    ease = 1 - exp(-6.6*t)*cos(8.9*t)
                } else {
                    ease = 1 - pow(1 - t, style == .quick ? 2 : 3.4)
                }
                func between(_ a: Double, _ b: Double) -> Double { (a + ease * (b - a)).rounded() }
                let frame = CGRect(x: between(start.minX, end.minX), y: between(start.minY, end.minY),
                                   width: between(start.width, end.width), height: between(start.height, end.height))
                self.panel.setFrame(t < 1 ? frame : end, display: true)
                return t >= 1
            }
            if finished { timer.invalidate() }
        }
        animation = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    #if EDGE_TESTS
    var testPanel: NSPanel { panel }
    #endif
}
