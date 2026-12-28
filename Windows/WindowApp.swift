import SwiftUI
import AppKit

#if !CONTROL_TESTS
@main
struct YSKWindowApp: App {
    var body: some Scene {
        Window("YSKlanet Windows",id:"arrange") {
            ControlDesk().frame(minWidth:780,minHeight:554)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width:906,height:688)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands { CommandGroup(replacing:.newItem) {} }
    }
}
#endif

extension Color {
    static let ember=Color(red:0.984,green:0.631,blue:0.404)
    static let steel=Color(red:0.667,green:0.733,blue:0.816)
    static let controlRail=Color(red:0.035,green:0.075,blue:0.122)
    static let controlBase=Color(red:0.059,green:0.110,blue:0.173)
    static let controlRow=Color(red:0.090,green:0.161,blue:0.247)
    static var copper:LinearGradient {
        LinearGradient(colors:[Color(red:0.965,green:0.627,blue:0.392),
             Color(red:1,green:0.741,blue:0.545),Color(red:0.976,green:0.620,blue:0.369),
             Color(red:0.925,green:0.518,blue:0.302)],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
}

struct DeskAction:ButtonStyle {
    var main=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.planet(12.5,675)).lineLimit(1)
            .padding(.horizontal,13).frame(height:31)
            .modifier(EnabledAppearance(primary:main))
            .opacity(configuration.isPressed ? 0.70:1).contentShape(Rectangle())
    }
    private struct EnabledAppearance:ViewModifier {
        let primary:Bool
        @Environment(\.isEnabled) var enabled
        func body(content:Content)->some View {
            content.foregroundStyle(enabled ? (primary ? Color.controlRail:Color.white):Color.steel)
                .background {
                    let shape=RoundedRectangle(cornerRadius:7,style:.continuous)
                    if enabled && primary {shape.fill(Color.copper)}
                    else {shape.fill(Color.white.opacity(enabled ? 0.095:0.045))}
                    shape.strokeBorder(Color.white.opacity(enabled ? 0.075:0.035),lineWidth:0.7)
                }
        }
    }
}

struct LayoutButton:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.opacity(configuration.isPressed ? 0.72:1)
    }
}

struct DeskSection<Content:View>:View {
    var title:String
    @ViewBuilder let content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            if !title.isEmpty {Text(title).font(.planet(14.5,725)).lineLimit(2)}
            VStack(alignment:.leading,spacing:0) {
                content
            }.padding(.horizontal,15).padding(.vertical,4)
                .background(Color.controlRow,in:RoundedRectangle(cornerRadius:13,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:13,style:.continuous).stroke(.white.opacity(0.045)))
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct DeskRow<Right:View>:View {
    let title:String
    var subtitle:String=""
    @ViewBuilder let right:Right
    var body:some View {
        HStack(spacing:16) {
            VStack(alignment:.leading,spacing:3) {
                Text(title).font(.planet(13.5,625)).fixedSize(horizontal:false,vertical:true)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.planet(12)).foregroundStyle(Color.steel)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            Spacer(minLength:4)
            right
        }.frame(minHeight:33).padding(.vertical,9)
    }
}

struct DeskFootnote:View {
    let value:String
    var warn=false
    var body:some View {
        Text(value).font(.planet(12.5,500)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            .foregroundStyle(warn ? Color.ember:Color.steel)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct DeskDivider:View {
    var body:some View { Rectangle().fill(.white.opacity(0.09)).frame(height:1) }
}

@MainActor
enum ControlBrand {
    // Read the bundled artwork. Launch Services can keep a thumbnail from an older app at this URL.
    static let icon:NSImage = Bundle.main.url(forResource:"Planet",withExtension:"icns")
        .flatMap{NSImage(contentsOf:$0)} ?? NSApp.applicationIconImage
}

struct ControlDesk:View {
    @State var desk=ConsoleModel()
    private var workspace:NotificationCenter { NSWorkspace.shared.notificationCenter }
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        HStack(spacing:0) {
            rail
            Rectangle().fill(.white.opacity(0.08)).frame(width:1)
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:10) {
                    Text(desk.summaryShown ? l("Сводка","Summary"):desk.page.name(desk.ru)).font(.planet(25,750)).lineLimit(1).minimumScaleFactor(0.82)
                    Spacer()
                    if desk.busy {
                        Button(l("Остановить все","Stop all")) {desk.stopAll()}
                            .buttonStyle(DeskAction(main:true)).keyboardShortcut(".",modifiers:[.command])
                    }
                    Button {desk.cancelStart();desk.summaryShown.toggle()} label:{
                        ViewThatFits(in:.horizontal) {
                            Label(desk.summaryShown ? l("Назад","Back"):l("Сводка","Summary"),
                                  systemImage:desk.summaryShown ? "chevron.left":"gauge.with.dots.needle.67percent").fixedSize()
                            Image(systemName:desk.summaryShown ? "chevron.left":"gauge.with.dots.needle.67percent")
                        }
                    }.buttonStyle(DeskAction()).accessibilityLabel(desk.summaryShown ? l("Назад","Back"):l("Сводка","Summary"))
                        .help(desk.summaryShown ? desk.page.name(desk.ru):l("Вентиляторы, SSD и сеть по приложениям","Fans, SSD and network by app"))
                    Menu {
                        Picker(l("Язык","Language"),selection:$desk.ru) {
                            Text("Русский").tag(true)
                            Text("English").tag(false)
                        }
                        Divider()
                        Picker(l("Шрифт","Typeface"),selection:Binding(
                            get:{ReadingStyle.shared.chosen},set:{ReadingStyle.shared.use($0)})) {
                            ForEach(InterfaceFace.allCases){face in Text(face.family).tag(face)}
                        }
                    } label:{Text("Aa").font(.planet(15,625))}
                        .fixedSize().menuStyle(.borderlessButton).accessibilityLabel(l("Шрифт и язык","Type and language"))
                        .help(l("Шрифт и язык","Type and language"))
                    Button {desk.refresh(readWindows:true)} label:{Image(systemName:"arrow.clockwise")}
                        .buttonStyle(DeskAction()).help(l("Обновить список","Refresh list"))
                        .keyboardShortcut("r",modifiers:[.command])
                }.padding(.horizontal,25).padding(.top,30).padding(.bottom,19)
                DeskDivider()
                if let hint=desk.readingHint,desk.summaryShown || desk.page == .inspection || desk.page == .cooling {
                    DeskFootnote(value:hint,warn:true).padding(.horizontal,25).padding(.top,12)
                }
                ZStack(alignment:.topLeading) {
                ScrollView {
                    VStack(alignment:.leading,spacing:18) {
                        if desk.page != .system && (desk.ordering.awaitingRecovery || desk.tracking.awaitingRecovery) {
                            recovery
                        }
                        if !desk.trusted && desk.page != .inspection && desk.page != .rules && desk.page != .mixer && desk.page != .system && desk.page != .cooling {permission}
                        switch desk.page {
                        case .arrange: LayoutPanel(desk:desk)
                        case .groups: GroupPanel(desk:desk)
                        case .mouse: MousePanel(desk:desk)
                        case .hover: HoverPanel(desk:desk)
                        case .system: BehaviourPanel(desk:desk)
                        case .mixer: AppMixPanel(desk:desk)
                        case .cooling: CoolingPanel(desk:desk)
                        case .inspection: InspectionPanel(desk:desk)
                        case .rules: QuitPanel(desk:desk)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(25)
                }.id(desk.page).scrollBounceBehavior(.basedOnSize)
                    .disabled(desk.summaryShown).accessibilityHidden(desk.summaryShown)
                    .allowsHitTesting(!desk.summaryShown).opacity(desk.summaryShown ? 0:1)
                if desk.summaryShown {
                    ScrollView {DeskSummary(desk:desk).padding(25)}.scrollBounceBehavior(.basedOnSize)
                }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.controlBase)
        }.background(Color.controlRail).tint(.ember)
            .environment(\.locale,Locale(identifier:desk.ru ? "ru_RU":"en_US"))
            .font(.planet(13,550)).toggleStyle(.switch).controlSize(.small)
            .onAppear {
                NSApp.applicationIconImage=ControlBrand.icon
                desk.begin()
            }
            .onDisappear {desk.clear()}
            .onChange(of:desk.busy) {_,active in
                #if !CONTROL_TESTS
                NSApp.dockTile.badgeLabel=active ? "\(desk.count)":nil
                #endif
            }
            .onChange(of:desk.page) {_,p in
                desk.cancelStart();desk.summaryShown=false;desk.pausedReadings=false
                desk.message=""
                if p == .arrange || p == .groups {desk.updateEntries()}
                if p != .cooling {desk.cooling.stop()}
                if p != .inspection {desk.traffic.stop()}
                #if CONTROL_PREVIEWS
                if p == .cooling {desk.cooling.preview()}
                #endif
            }
            .onChange(of:desk.ru) {_,v in desk.message="";desk.hover.ru=v;desk.rules.ru=v }
            .task(id:desk.polling) {
                #if !CONTROL_TESTS
                while desk.polling && !Task.isCancelled {
                    desk.tick()
                    let ms=desk.hover.running || desk.hover.gallery.shown ? 95:(desk.onlySensors ? 1000:450)
                    do {try await Task.sleep(for:.milliseconds(ms))} catch {break}
                }
                #endif
            }
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) {_ in endForegroundReads()}
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didMiniaturizeNotification)) {_ in endForegroundReads()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didHideNotification)) {_ in endForegroundReads()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) {_ in desk.refresh()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didChangeScreenParametersNotification)) {_ in
                desk.hover.gallery.clear();desk.refresh(readWindows:true)
            }
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) {_ in desk.clear()}
            .onReceive(DistributedNotificationCenter.default().publisher(for:Notification.Name("com.apple.screenIsLocked")).receive(on:DispatchQueue.main)) {_ in desk.clear(preserveHeadset:true)}
            .onReceive(workspace.publisher(for:NSWorkspace.willSleepNotification).receive(on:DispatchQueue.main)) {_ in desk.headset.sleep();desk.clear(preserveHeadset:true)}
            .onReceive(workspace.publisher(for:NSWorkspace.didWakeNotification).receive(on:DispatchQueue.main)) {_ in desk.headset.wake()}
            .onReceive(workspace.publisher(for:NSWorkspace.screensDidSleepNotification).receive(on:DispatchQueue.main)) {_ in desk.clear(preserveHeadset:true)}
            .onReceive(workspace.publisher(for:NSWorkspace.sessionDidResignActiveNotification).receive(on:DispatchQueue.main)) {_ in desk.clear()}
            .onReceive(workspace.publisher(for:NSWorkspace.activeSpaceDidChangeNotification).receive(on:DispatchQueue.main)) {_ in desk.hover.gallery.clear()}
            .onReceive(workspace.publisher(for:NSWorkspace.didLaunchApplicationNotification).receive(on:DispatchQueue.main)) {note in
                guard desk.rules.musicDeadline>0,
                      let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {return}
                desk.rules.newApplication(app)
            }
    }
    private func endForegroundReads() {
        if desk.cooling.live || desk.cooling.reading || desk.traffic.live || desk.requestingFocus || desk.drive.busy || desk.drive.value != nil {
            desk.pausedReadings=true
        }
        desk.cancelStart()
        desk.drive.clear()
        desk.cooling.stop(clear:false)
        desk.traffic.stop()
    }
    private var recovery:some View {
        let options=[desk.ordering.awaitingRecovery ? "Spaces":nil,
                     desk.tracking.awaitingRecovery ? l("мышь","mouse"):nil].compactMap{$0}.joined(separator:" · ")
        return HStack(spacing:12) {
            Image(systemName:"arrow.uturn.backward.circle").foregroundStyle(Color.ember).font(.system(size:20))
            VStack(alignment:.leading,spacing:4) {
                Text(l("Проверьте прежний режим","Review previous settings")).font(.planet(14,700))
                Text(l("Не подтверждён возврат после остановки","Restoration was not verified")+" · "+options)
                    .font(.planet(12)).foregroundStyle(Color.steel).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            Button(l("Проверить","Review")) {desk.page = .system}.buttonStyle(DeskAction())
        }.padding(14).background(Color.controlRow,in:RoundedRectangle(cornerRadius:10))
    }
    private var rail:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                Image(nsImage:ControlBrand.icon).resizable().frame(width:36,height:36).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:0) {
                    Text("YSKlanet").font(.wordmark(19,675)).tracking(-0.4)
                    Text("Windows").font(.planet(12,600)).foregroundStyle(Color.steel)
                }
            }.padding(.leading,7).padding(.top,30).padding(.bottom,20)
            ForEach(ConsolePage.allCases) {p in
                if p == .mouse || p == .inspection {DeskDivider().padding(.vertical,12).padding(.horizontal,6)}
                Button {desk.cancelStart();desk.summaryShown=false;desk.page=p} label:{
                    HStack(spacing:10) {
                        Image(systemName:p.symbol).font(.system(size:14,weight:.medium))
                            .foregroundStyle(desk.page==p ? Color.ember:Color.steel).frame(width:17)
                        Text(p.name(desk.ru)).font(.planet(13,desk.page==p ? 725:550)).lineLimit(1)
                        Spacer(minLength:0)
                        if (p == .mouse && desk.wheel.running) || (p == .hover && desk.hover.running)
                            || (p == .mixer && desk.mixer.active) || (p == .cooling && desk.cooling.live)
                            || (p == .inspection && desk.traffic.live)
                            || (p == .system && (desk.ordering.active || desk.ordering.awaitingRecovery || desk.tracking.undo != nil || desk.headset.live)) || (p == .rules && (desk.rules.musicDeadline>0 || desk.rules.idle != nil)) {
                            Circle().fill(Color.ember).frame(width:6,height:6)
                        }
                    }.padding(.horizontal,10).frame(height:33)
                        .background(desk.page==p ? Color.white.opacity(0.065):.clear)
                        .overlay(alignment:.leading){if desk.page==p {Color.ember.frame(width:2,height:19)}}
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(desk.page==p ? .isSelected:[])
            }
            Spacer(minLength:18)
            VStack(alignment:.leading,spacing:12) {
                if desk.busy {
                    Label(l("Сеансы","Sessions")+"  \(desk.count)",systemImage:"waveform")
                        .foregroundStyle(Color.ember)
                }
                HStack {
                    Label(l("Доступ к окнам","Window access"),systemImage:desk.trusted ? "checkmark.shield":"shield.slash")
                        .foregroundStyle(Color.steel).lineLimit(1)
                        .accessibilityValue(desk.trusted ? l("Разрешён","Granted"):l("Закрыт","Off"))
                        .help(l("Универсальный доступ нужен для управления окнами и вводом. Для датчиков он не требуется.",
                                "Accessibility controls windows and input. Sensors work without it."))
                    Spacer()
                    Button(desk.ru ? "EN":"RU") {desk.ru.toggle()}.buttonStyle(.plain)
                        .help(l("Switch to English","Перейти на русский"))
                }
            }.font(.planet(12,600)).padding(.horizontal,8).padding(.bottom,19)
        }.padding(.horizontal,11).frame(width:196).frame(maxHeight:.infinity)
    }
    private var permission:some View {
        HStack(spacing:12) {
            Image(systemName:"hand.raised").font(.system(size:18)).foregroundStyle(Color.ember)
            DeskFootnote(value:l("Для этой функции нужен Универсальный доступ только у YSKlanet Windows. После выдачи обновите список.",
                                 "Grant Accessibility to YSKlanet Windows for these controls, then refresh."))
            Button(l("Доступ…","Allow…")) {desk.requestAX()}.buttonStyle(DeskAction())
        }.padding(13).background(.white.opacity(0.048),in:RoundedRectangle(cornerRadius:11))
    }
}
