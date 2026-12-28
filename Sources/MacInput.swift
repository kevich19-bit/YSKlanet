import AppKit
import SwiftUI
import Carbon.HIToolbox
import Observation

enum ShortcutChord:String,CaseIterable,Identifiable {
    case hyper="⌃⌥⇧⌘",controlCommandShift="⌃⇧⌘",controlOptionShift="⌃⌥⇧",controlOptionCommand="⌃⌥⌘"
    var id:String {rawValue}
    var flags:UInt32 {
        switch self {
        case .hyper:UInt32(controlKey | optionKey | shiftKey | cmdKey)
        case .controlCommandShift:UInt32(controlKey | shiftKey | cmdKey)
        case .controlOptionShift:UInt32(controlKey | optionKey | shiftKey)
        case .controlOptionCommand:UInt32(controlKey | optionKey | cmdKey)
        }
    }
}

enum SideKey:UInt16,CaseIterable,Identifiable {
    case option=61,shift=60,command=54,control=62
    var id:UInt16 {rawValue}
    var keyCap:String {
        switch self {case .option:"⌥";case .shift:"⇧";case .command:"⌘";case .control:"⌃"}
    }
    var flag:NSEvent.ModifierFlags {
        switch self {case .option:.option;case .shift:.shift;case .command:.command;case .control:.control}
    }
    func label(_ ru:Bool)->String {(ru ? "Правая ":"Right ")+keyCap}
}

enum OptionShortcut:String,CaseIterable,Identifiable {
    case none,orbit,note,work,first,summary,mini,search
    var id:String {rawValue}
    func label(_ ru:Bool)->String {
        switch self {
        case .none:ru ? "Выключено":"Off"
        case .orbit:ru ? "Круговое меню":"Radial menu"
        case .note:ru ? "Заметка":"Note"
        case .work:ru ? "Проект":"Project"
        case .first:ru ? "Первое избранное":"First favorite"
        case .summary:ru ? "Центр задач":"Task center"
        case .mini:ru ? "Мини-панель":"Mini panel"
        case .search:ru ? "Быстрый поиск":"Quick search"
        }
    }
    @MainActor func invoke(_ model:EdgeModel) {
        guard model.running,!model.mac.cleaning.active,model.deskSheet==nil else {return}
        switch self {
        case .none:break
        case .orbit:model.onWheel?()
        case .note:model.onPad?()
        case .work:model.follow(.projects)
        case .first:if let first=model.mac.favorites.first {model.follow(first)}
        case .summary:model.revealSummary()
        case .mini:
            if model.background.visible {model.background.closePanel?()}
            else if model.mayFloatActivity {model.background.showPanel?()}
        case .search:model.deskSheet = .palette
        }
    }
}

/// An optional session of up to eight named global shortcuts. Registration is
/// all-or-nothing, with immediate cleanup on a collision. No global key stream.
@MainActor @Observable
final class HyperLinks {
    @ObservationIgnored private var installed=[EventHotKeyRef]()
    @ObservationIgnored private var handler:EventHandlerRef?
    @ObservationIgnored private var route:((Int)->Void)?
    var chord=ShortcutChord.hyper {
        didSet {if oldValue != chord {disable()}}
    }
    private(set) var count=0
    private(set) var failedIndex:Int?
    static let digits=[kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8]
    func enable(_ number:Int,run:@escaping (Int)->Void) {
        disable()
        guard (1...Self.digits.count).contains(number) else {failedIndex=0;return}
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status=InstallEventHandler(GetApplicationEventTarget(),{_,event,ptr in
            guard let event,let ptr else {return OSStatus(eventNotHandledErr)}
            var id=EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                    nil,MemoryLayout<EventHotKeyID>.size,nil,&id)==noErr,id.signature==0x59484b35,
                  (1...8).contains(id.id) else {return OSStatus(eventNotHandledErr)}
            let index=Int(id.id)-1
            MainActor.assumeIsolated {
                let controller=Unmanaged<HyperLinks>.fromOpaque(ptr).takeUnretainedValue()
                if index<controller.count {controller.route?(index)}
            }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard status==noErr else {disable();failedIndex=0;return}
        let flags=chord.flags
        for i in 0..<number {
            var reference:EventHotKeyRef?
            let key=EventHotKeyID(signature:0x59484b35,id:UInt32(i+1))
            guard RegisterEventHotKey(UInt32(Self.digits[i]),flags,key,GetApplicationEventTarget(),0,&reference)==noErr,
                  let reference else {disable();failedIndex=i;return}
            installed.append(reference)
        }
        route=run;count=number
    }
    func disable() {
        count=0;failedIndex=nil;route=nil
        for item in installed {UnregisterEventHotKey(item)}
        installed.removeAll()
        if let handler {RemoveEventHandler(handler);self.handler=nil}
    }
    isolated deinit {disable()}
}

@MainActor
final class TouchRelay {
    private var tap=ThreeFingerTap()
    func sample(_ event:NSEvent,in view:NSView,model:EdgeModel?) {
        guard let model,model.running,model.mac.choices.threeTap,model.prefs.gestures.enabled,
              model.prefs.gestures[.middleButton] != .none else {cancel();return}
        let active=event.touches(matching:.touching,in:view)
        var points=[Int:CGPoint]()
        for t in active where t.type == .indirect && !t.isResting {
            let identity=t.identity.hash
            points[identity]=t.normalizedPosition
        }
        if tap.update(points,at:event.timestamp) {
            model.handle(GestureStep(kind:.middleButton,direction:1))
        }
    }
    func cancel() {tap=ThreeFingerTap()}
}

/// Only the primary panel can receive keyboard focus. Secondary panels
/// provide a safe surface with a visible mouse escape on each display.
@MainActor private final class CleaningPanel:NSPanel {
    weak var owner:CleanSession?
    var primary=false
    override var canBecomeKey:Bool {primary}
    override var canBecomeMain:Bool {false}
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown {
            if event.keyCode==53 {owner?.stop()}
            return
        }
        if event.type == .keyUp || event.type == .flagsChanged {return}
        super.sendEvent(event)
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.keyCode==53 {owner?.stop()}
        return true
    }
    override func resignKey() {
        super.resignKey()
        if primary {owner?.stop()}
    }
    override func cancelOperation(_ sender:Any?) {owner?.stop()}
}

@Observable @MainActor
final class CleanSession {
    private(set) var left=0
    private(set) var seconds=30
    private(set) var ru=true
    private(set) var quiet=false
    private(set) var displayCount=0
    var active:Bool {left>0}
    @ObservationIgnored var changed:((Bool)->Void)?
    #if EDGE_TESTS
    func testBegin() {
        guard !active else {return}
        left=15
        changed?(true)
    }
    #endif
    @ObservationIgnored private var panels=[CleaningPanel]()
    @ObservationIgnored private var timer:Timer?
    @ObservationIgnored private var end:ContinuousClock.Instant = .now
    static let durations=[15,30,45,60]
    static func targets(primary:CGRect,others:[CGRect],all:Bool)->[CGRect] {
        func valid(_ f:CGRect)->Bool {
            f.origin.x.isFinite && f.origin.y.isFinite && f.size.width.isFinite && f.size.height.isFinite &&
            f.size.width>=240 && f.size.height>=130
        }
        guard valid(primary) else {return []}
        var frames=[primary]
        if all {
            for next in others where valid(next) && !frames.contains(next) {frames.append(next)}
        }
        return frames
    }
    static func remaining(_ duration:Duration,limit:Int)->Int {
        guard duration > .zero,durations.contains(limit) else {return 0}
        let parts=duration.components
        return min(limit,Int(min(Int64(limit),parts.seconds))+(parts.attoseconds>0 ? 1:0))
    }
    func start(on screen:NSScreen,seconds:Int,ru:Bool,all:Bool=false,quiet:Bool=false) {
        guard panels.isEmpty,NSApp.isActive,NSScreen.screens.contains(screen) else {return}
        let frames=Self.targets(primary:screen.frame,others:NSScreen.screens.map(\.frame),all:all)
        guard !frames.isEmpty else {return}
        self.seconds=Self.durations.contains(seconds) ? seconds:30
        left=self.seconds;self.ru=ru;self.quiet=quiet;displayCount=frames.count
        for (index,box) in frames.enumerated() {
            let window=CleaningPanel(contentRect:box,styleMask:[.borderless],backing:.buffered,defer:false)
            window.primary=index==0
            window.level = .floating
            window.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary,.transient,.ignoresCycle]
            window.isOpaque=true;window.backgroundColor = .black
            window.isReleasedWhenClosed=false;window.hidesOnDeactivate=true
            window.owner=self;window.title=ru ? "Чистка клавиатуры":"Keyboard cleaning"
            window.contentView=NSHostingView(rootView:CleaningOverlay(session:self,small:quiet || index>0 || box.width<480 || box.height<370)
                .preferredColorScheme(.dark))
            window.setFrame(box,display:false)
            panels.append(window)
        }
        guard let primary=panels.first else {stop();return}
        changed?(true)
        end=ContinuousClock.now.advanced(by:.seconds(left))
        let timer=Timer(timeInterval:0.16,repeats:true){[weak self] _ in
            MainActor.assumeIsolated {
                guard let self else {return}
                let value=Self.remaining(ContinuousClock.now.duration(to:self.end),limit:self.seconds)
                guard value>0,self.panels.first?.isKeyWindow==true,NSApp.isActive else {self.stop();return}
                if self.left != value {self.left=value}
            }
        }
        self.timer=timer;RunLoop.main.add(timer,forMode:.common)
        for window in panels.dropFirst() {window.orderFront(nil)}
        primary.makeKeyAndOrderFront(nil)
        if !primary.isKeyWindow {stop()}
    }
    func stop() {
        guard !panels.isEmpty || timer != nil || left != 0 else {return}
        timer?.invalidate();timer=nil;left=0;displayCount=0
        let old=panels;panels=[]
        for panel in old {
            panel.owner=nil;panel.orderOut(nil);panel.contentView=nil;panel.close()
        }
        changed?(false)
    }
    isolated deinit {changed=nil;stop()}
}

extension EdgeModel {
    var mayCleanKeyboard:Bool {
        running && !mac.cleaning.active && !work.live.busy && work.media.state != .capture && deskSheet==nil
    }
}

struct CleaningOverlay:View {
    let session:CleanSession
    var small=false
    private var time:String {String(format:"%02d:%02d",session.left/60,session.left%60)}
    var body:some View {
        VStack(spacing:small ? 10:18) {
            if !small {
                Image(systemName:"keyboard").font(.system(size:42)).foregroundStyle(Color.solar)
                Text(session.ru ? "Чистка клавиатуры":"Cleaning the keyboard").font(.planet(24,700))
            }
            Text(time).font(.figures(small ? 22:56,600))
                .accessibilityLabel(String(session.left)+(session.ru ? " секунд":" seconds"))
            if !small {
                ProgressView(value:Double(session.left),total:Double(session.seconds))
                    .progressViewStyle(.linear).tint(.solar).frame(width:230)
                Text(session.ru ? "Системные сочетания остаются активны.":"System shortcuts remain active.")
                    .font(.planet(14)).foregroundStyle(Color.muted)
            }
            Button(session.ru ? "Закончить   Esc":"Finish   Esc") {session.stop()}
                .buttonStyle(EdgeButton(tint:.solar,large:!small))
        }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(.white).background(.black)
    }
}

private struct SelectedKeys:View {
    let model:EdgeModel
    private var mac:MacDesk {model.mac}
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        let picked=mac.choices.selectedKeys
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                Text(l("Выберите позиции на схеме ANSI","Pick keys on the ANSI layout"))
                    .font(.planet(12.5,625))
                Spacer(minLength:4)
                Text(String(picked.count)+" / "+String(KeyboardPositions.maximum)).font(.figures(12,575))
                    .foregroundStyle(skin.muted)
                Button(l("Очистить","Clear")){mac.choices.bounceKeys=nil}
                    .buttonStyle(.plain).foregroundStyle(skin.accent).disabled(picked.isEmpty)
            }
            VStack(spacing:4) {
                ForEach(KeyboardPositions.rows.indices,id:\.self) { i in
                    HStack(spacing:4) {
                        ForEach(KeyboardPositions.rows[i]) { key in
                            let on=picked.contains(key.id)
                            let label=key.id==49 ? l("Пробел","Space"):key.id==51 ? l("Удаление","Delete"):key.label
                            Button {mac.choices.toggleKey(key.id)} label:{
                                Text(label).font(.planet(12,on ? 725:600)).lineLimit(1)
                                    .frame(maxWidth:.infinity).frame(height:29)
                                    .foregroundStyle(on ? skin.rail:.white)
                                    .background(on ? skin.accent:Color.white.opacity(0.065),in:RoundedRectangle(cornerRadius:5))
                                    .contentShape(Rectangle())
                            }.buttonStyle(QuickPress()).disabled(!on && picked.count>=KeyboardPositions.maximum)
                                .accessibilityAddTraits(on ? .isSelected:[])
                        }
                    }.padding(.horizontal,[0,4,19,32,55][i])
                }
            }
            Text(picked.isEmpty ? l("Пока не выбрана клавиша, фильтр бездействует.","Filtering starts when a key is selected."):
                    l("Позиции сохраняются при смене раскладки.","Positions stay the same when you switch layouts."))
                .foregroundStyle(skin.muted).font(.planet(12,500))
        }.padding(.horizontal,16).padding(.bottom,12)
    }
}

struct MacInputView:View {
    let model:EdgeModel
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    @State private var test=""
    @State private var confirm=false
    var body:some View {
        @Bindable var mac=model.mac
        let keys=mac.hotkeys
        ToolHeading(name:l("Клавиатура и трекпад","Keyboard & trackpad"))
        Block {
            SettingRow(icon:"keyboard",title:l("Случайные повторы","Accidental repeats"),
                detail:l("Основное окно и заметка. Удержание клавиши не меняется.","Main window and note. Held keys still repeat.")) {
                Picker("ms",selection:$mac.choices.debounce) {
                    Text(l("Выкл.","Off")).tag(0)
                    ForEach([25,40,55,70],id:\.self){ms in Text("\(ms) "+l("мс","ms")).tag(ms)}
                }.labelsHidden().frame(width:106)
            }
            if mac.choices.debounce>0 {
                SettingRow(icon:"text.cursor",title:l("Фильтровать","Filter"),
                           detail:l("За сеанс пропущено повторов · ","Repeats filtered · ")+String(mac.rejectedRepeats)) {
                    Picker(l("Клавиши","Keys"),selection:$mac.choices.group) {
                        ForEach(BounceGroup.allCases){item in Text(item.label(model.ru)).tag(item)}
                    }.labelsHidden().frame(width:164)
                    Button {mac.rejectedRepeats=0} label:{Image(systemName:"arrow.counterclockwise")}
                        .buttonStyle(.plain).help(l("Сбросить счётчик","Reset count"))
                }
                if mac.choices.group == .custom {SelectedKeys(model:model)}
                TextField(l("Проверьте набор текста здесь","Try typing here"),text:$test)
                    .textFieldStyle(.roundedBorder).padding(.horizontal,16).padding(.bottom,13)
                    .onChange(of:test){_,value in test=String(value.prefix(120))}
                    .onDisappear{test=""}.onChange(of:model.fileSession){test=""}
            }
            Rule()
            CheckRow(icon:"hand.tap",title:l("Касание тремя пальцами","Three-finger tap"),
                detail:l("Назначение средней кнопки на островке, знаке в сводке и в зоне проверки.",
                         "Middle-button action on the island, task center mark and gesture pad."),value:$mac.choices.threeTap)
            if mac.choices.threeTap {
                SettingRow(icon:"computermouse",title:model.label(model.prefs.gestures[.middleButton]),
                           detail:model.prefs.gestures.enabled ? l("Текущее назначение","Current mapping"):l("Жесты отключены","Gestures disabled")) {
                    Button(l("Настроить","Configure")){model.page = .gestures}.buttonStyle(EdgeButton())
                }
            }
            Rule()
            SettingRow(icon:"keyboard.badge.ellipsis",title:l("Режим чистки","Cleaning mode"),
                       detail:l("Чёрный экран с таймером. Выход по Esc.","Black screen with a timer. Esc exits.")) {
                HStack(spacing:8) {
                    Picker("s",selection:$mac.choices.cleanSeconds) {
                        ForEach(CleanSession.durations,id:\.self){n in Text("\(n) "+l("с","s")).tag(n)}
                    }.labelsHidden().frame(width:79)
                    Button(l("Начать…","Start…")) {confirm=true}.buttonStyle(EdgeButton())
                        .disabled(!model.mayCleanKeyboard)
                }
            }
            if model.work.live.busy || model.work.media.state == .capture {
                Text(l("Сначала завершите захват окна или снимка.","Finish the active capture first."))
                    .font(.planet(12)).foregroundStyle(Color.muted).padding(.bottom,9)
            }
            HStack(spacing:18) {
                Toggle(l("Все экраны","All displays"),isOn:Binding(get:{mac.choices.cleanAll ?? false},set:{mac.choices.cleanAll=$0}))
                Toggle(l("Маленький таймер","Small timer"),isOn:Binding(get:{mac.choices.cleanQuiet ?? false},set:{mac.choices.cleanQuiet=$0}))
            }.toggleStyle(.checkbox).padding(.horizontal,16).padding(.bottom,14)
        }.alert(l("Перейти в режим чистки?","Start cleaning mode?"),isPresented:$confirm) {
            Button(l("Отмена","Cancel"),role:.cancel){}
            Button(l("Начать","Begin")){
                guard let screen=model.work.mainWindow?.screen ?? NSScreen.main else {return}
                DispatchQueue.main.async {
                    guard model.mayCleanKeyboard,model.work.mainWindow?.isVisible==true else {return}
                    mac.cleaning.start(on:screen,seconds:mac.choices.cleanSeconds,ru:model.ru,
                                       all:mac.choices.cleanAll ?? false,quiet:mac.choices.cleanQuiet ?? false)
                }
            }
        } message:{
            let scope=mac.choices.cleanAll==true ? l("Все экраны","All displays"):l("Текущий экран","This display")
            let note=l("Системные сочетания и питание останутся активны. Нажмите Esc или смените приложение для досрочного выхода.",
                       "Power and system shortcuts remain active. Press Esc or switch apps to exit early.")
            Text(scope+" · "+String(mac.choices.cleanSeconds)+l(" с"," s")+"\n"+note)
        }
        ToolHeading(name:l("Быстрые клавиши избранного","Favorite shortcuts"))
        Block {
            SettingRow(icon:"option",title:l("Правая клавиша","Right modifier"),
                       detail:l("В главном окне вне поля ввода, до сна или блокировки.",
                                "In the main window outside text fields, until sleep or lock.")) {
                Picker(l("Клавиша","Modifier"),selection:$mac.sideKey) {
                    ForEach(SideKey.allCases) {key in Text(key.label(model.ru)).tag(key)}
                }.labelsHidden().frame(width:162)
            }
            Rule()
            SettingRow(icon:"hand.tap",title:l("Короткое нажатие","Tap alone")) {
                Picker(l("Действие","Action"),selection:$mac.sideTap) {
                    ForEach(OptionShortcut.allCases){item in Text(item.label(model.ru)).tag(item)}
                }.labelsHidden().frame(width:162)
            }
            Rule()
            CheckRow(icon:"number",title:mac.sideKey.keyCap+l(" + цифра · избранное"," + digit · favorites"),
                     detail:l("Удерживайте выбранную клавишу и нажмите цифру 1–8.",
                              "Hold the selected modifier and press 1–8."),value:$mac.sideFavorites)
                .disabled(mac.favorites.isEmpty)
            Rule()
            SettingRow(icon:"command",title:l("Глобальные сочетания","Global shortcuts"),
                       detail:l("Открывают избранное по порядку до сна или выхода.","Use favorites in order until sleep or quit.")) {
                @Bindable var named=keys
                Picker(l("Сочетание","Chord"),selection:$named.chord) {
                    ForEach(ShortcutChord.allCases){item in Text(item.rawValue+" + 1…8").tag(item)}
                }.labelsHidden().frame(width:142).disabled(keys.count>0)
                Toggle("Hyper",isOn:Binding(get:{keys.count>0},set:{enable in
                    if enable {model.enableHyper()} else {keys.disable()}
                })).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(model.mac.favorites.isEmpty)
            }
            ForEach(Array(mac.favorites.enumerated()),id:\.element.id) {i,link in
                Rule()
                ToolEntry(symbol:link.symbol,title:link.title(model.ru),tint:model.skin.accent) {
                    if mac.sideFavorites {
                        Text(mac.sideKey.keyCap+" "+String(i+1)).font(.figures(12)).foregroundStyle(model.skin.accent)
                    }
                    Text(keys.chord.rawValue+" "+String(i+1)).font(.figures(12)).foregroundStyle(model.skin.muted)
                }
            }
        }
        if let index=keys.failedIndex {
            ToolHint(value:l("Сочетание занято. Регистрация всего набора отменена. Номер ",
                             "Shortcut unavailable. Set registration was cancelled. No. ")+"\(index+1)",warning:true)
        }
        ToolHint(value:l("Сочетания регистрируются в macOS, ввод из других приложений не читается. Изменение избранного останавливает горячие клавиши.",
            "These shortcuts register with macOS. No key stream is read from other apps. Editing favorites disables the shortcuts."))
        Button(l("Мышь и Dock в YSKlanet Windows…","Mouse and Dock in YSKlanet Windows…")){model.openArrangement()}
            .buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
    }
}
