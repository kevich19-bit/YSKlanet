import SwiftUI
import AppKit

struct SessionStrip:View {
    let desk:ConsoleModel
    let running:Bool
    let deadline:TimeInterval
    let enabled:Bool
    @Binding var minutes:Int
    let toggle:()->Void
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        HStack(spacing:12) {
            if running {
                Image(systemName:"circle.fill").font(.system(size:8)).foregroundStyle(Color.ember)
                Text(l("Осталось","Remaining")).font(.planet(13,650))
                Text(desk.remaining(deadline)).font(.figures(16)).foregroundStyle(Color.ember)
            } else {
                Text(l("Сеанс","Session")).foregroundStyle(Color.steel)
                Picker(l("Длительность","Duration"),selection:$minutes) {
                    ForEach([10,30,60],id:\.self) {n in Text("\(n) "+l("мин","min")).tag(n)}
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:225)
            }
            Spacer(minLength:0)
            Button(running ? l("Остановить","Stop"):l("Включить","Start"),action:toggle)
                .buttonStyle(DeskAction(main:true)).disabled(!running && !enabled)
        }
    }
}

struct MousePanel:View {
    @Bindable var desk:ConsoleModel
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    @State private var advanced=false
    var body:some View {
        @Bindable var engine=desk.wheel
        SessionStrip(desk:desk,running:engine.running,deadline:engine.deadline,
                     enabled:desk.trusted && engine.profile.hasAdjustment && engine.scope?.isTerminated != true,
                     minutes:$desk.mouseMinutes) {
            if engine.running {engine.stop()}
            else {desk.now=ProcessInfo.processInfo.systemUptime;engine.start(seconds:desk.mouseMinutes*60)}
        }
        if !engine.profile.hasAdjustment && !engine.running {
            DeskFootnote(value:l("Укажите действие кнопки или измените прокрутку, чтобы запустить сеанс.",
                                  "Assign a button or adjust scrolling to start a session."))
        }
        if engine.blockedHistory {
            DeskFootnote(value:l("У активной программы нет подходящей команды перехода.","No matching navigation command in the active app."),warn:true)
        }
        if engine.failed || engine.blockedZoom {
            DeskFootnote(value:engine.failed ?
                l("macOS не разрешила обработку или отключила сеанс. Проверьте доступ и обновите список.",
                  "macOS denied input changes or stopped this session. Check access and refresh."):
                l("В меню активного окна нет доступной команды масштаба.","Zoom is unavailable in this window’s View menu."),warn:true)
        }
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Text(l("Когда активно","While active")).font(.planet(13,625))
                Spacer()
                RunningPicker(desk:desk,placeholder:l("Любое приложение","Any app"),selected:$engine.scope)
                    .frame(maxWidth:280)
            }
            if engine.scope==nil {exceptionList}
            else if !engine.exceptions.list.isEmpty {
                DeskFootnote(value:l("При выборе одной программы список исключений на паузе.",
                                     "Choosing one app pauses the exclusion list."))
            }
            wheelSettings
            DeskSection(title:l("Кнопки","Buttons")) {
                DeskRow(title:l("Средняя кнопка с трекпада","Middle click from trackpad"),
                        subtitle:l("Выбранное сочетание с обычным кликом. Работает и с мышью, включая перетаскивание.",
                                   "Hold the selected modifiers and click. Also works with a mouse, including drags.")) {
                    Picker(l("Сочетание","Middle chord"),selection:$engine.profile.middleChord) {
                        ForEach(MiddleChord.allCases){item in
                            Text(item == .off ? l("Выкл.","Off"):item.rawValue+l(" + клик"," + click")).tag(item)
                        }
                    }.labelsHidden().frame(width:135)
                }
                DeskDivider()
                DeskRow(title:l("Дребезг левой кнопки","Duplicate left clicks"),
                        subtitle:l("Только рядом с точкой первого нажатия","Only near the original click")) {
                    Picker("ms",selection:$engine.profile.bounce) {
                        Text(l("Выкл.","Off")).tag(0)
                        ForEach([25,40,55,70],id:\.self){n in Text("\(n) "+l("мс","ms")).tag(n)}
                    }.labelsHidden().frame(width:118)
                }
                DeskDivider()
                DisclosureGroup(isExpanded:$advanced) {
                    assign(l("Колесо","Middle"),$engine.profile.middle)
                    assign(l("Боковая 1","Side 1"),$engine.profile.back)
                    assign(l("Боковая 2","Side 2"),$engine.profile.forward)
                    HStack {
                        Button(l("Назад и вперёд","Back and Forward")){
                            engine.profile.back = .back;engine.profile.forward = .forward
                        }.buttonStyle(DeskAction())
                        Button(l("Обычные кнопки","Reset buttons")){
                            engine.profile.back = .standard;engine.profile.forward = .standard;engine.profile.middle = .standard
                        }.buttonStyle(DeskAction())
                        Spacer()
                    }.padding(.vertical,6)
                    DeskFootnote(value:l("Назад и вперёд через пункты меню Finder и браузеров. Поддерживаются русские и английские меню с ⌘[ и ⌘].",
                        "Back and Forward use matching Finder and browser menu commands. Requires Russian or English menus with ⌘[ and ⌘]."))
                } label:{Text(l("Действия кнопок","Button actions")).font(.planet(13.5,625))}
                    .padding(.vertical,13)
            }
        }.disabled(engine.running)
        DeskFootnote(value:l("Трекпад остаётся системным, пока не включено сочетание для масштаба или средней кнопки. Область действия определяется активной программой.",
            "Trackpad gestures stay native unless you choose a zoom or middle-click chord. Scope follows the active app."))
    }
    private var exceptionList:some View {
        let engine=desk.wheel
        let available=desk.apps.filter{engine.exceptions.canAdd($0.bundle)}
        return VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                Text(l("Исключения","Except")).font(.planet(13,625))
                Text("\(engine.exceptions.list.count) / \(WheelExceptions.ceiling)").font(.figures(11.5,575)).foregroundStyle(Color.steel)
                Spacer(minLength:4)
                Menu {
                    if available.isEmpty {Text(l("Нет доступных программ","No other apps available"))}
                    ForEach(available) {app in
                        Button(app.label+" · "+String(app.id)) {
                            guard !engine.running,!app.owner.isTerminated else {return}
                            engine.exceptions.add(app.bundle,name:app.label)
                        }
                    }
                } label:{Label(l("Добавить программу","Add app"),systemImage:"plus")}
                .menuStyle(.borderlessButton).fixedSize().disabled(available.isEmpty)
            }
            if !engine.exceptions.list.isEmpty {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:143),spacing:6)],spacing:6) {
                    ForEach(engine.exceptions.list) {app in
                        HStack(spacing:6) {
                            Text(app.name).lineLimit(1).truncationMode(.middle).font(.planet(12.5,575))
                            Spacer(minLength:2)
                            Button {engine.exceptions.remove(app.id)} label:{Image(systemName:"xmark")}
                                .buttonStyle(.plain).foregroundStyle(Color.steel)
                                .accessibilityLabel(l("Убрать из исключений ","Remove exception ")+app.name)
                        }.padding(.horizontal,11).frame(height:30)
                            .background(Color.controlRow,in:RoundedRectangle(cornerRadius:6)).help(app.id)
                    }
                }
                DeskFootnote(value:l("До блокировки, сна или закрытия панели. Исключения действуют и после перезапуска выбранной программы.",
                                     "Clears on lock, sleep or closing this window. A listed app stays excluded when relaunched."))
            }
        }
    }
    private var wheelSettings:some View {
        @Bindable var engine=desk.wheel
        return DeskSection(title:"") {
            DeskRow(title:l("Механическое колесо","Mechanical wheel"),
                    subtitle:l("Прокрутка без зажатых клавиш","Scroll without modifiers")) {
                Toggle(l("Колесо","Wheel"),isOn:$engine.profile.wheel).labelsHidden()
            }
            if engine.profile.wheel {
                DeskDivider()
                HStack(spacing:16) {
                    Image(systemName:engine.profile.policy.horizontal ? "arrow.left.and.right":"arrow.up.and.down")
                        .foregroundStyle(Color.ember)
                    Text(l("Скорость","Speed")).font(.planet(13.5,625))
                    Slider(value:$engine.profile.policy.gain,in:0.25...3,step:0.05)
                        .accessibilityLabel(l("Скорость прокрутки","Wheel speed"))
                    Text(String(format:"%.2f×",engine.profile.policy.gain)).font(.figures(13,575)).frame(width:55)
                    Button {engine.profile.policy=WheelPolicy()} label:{Image(systemName:"arrow.counterclockwise")}
                        .buttonStyle(.plain).help(l("Сбросить параметры колеса","Reset wheel"))
                }.padding(.vertical,14)
                DeskDivider()
                HStack(spacing:24) {
                    VStack(alignment:.leading,spacing:13) {
                        Toggle(l("Инверсия","Reverse"),isOn:$engine.profile.policy.reverse)
                        Toggle(l("Постоянный шаг","Fixed step"),isOn:$engine.profile.policy.linear)
                    }
                    Spacer()
                    VStack(alignment:.leading,spacing:13) {
                        Toggle(l("По горизонтали","Horizontal"),isOn:$engine.profile.policy.horizontal)
                        Toggle(l("Сглаживание","Smooth scroll"),isOn:$engine.profile.policy.ease)
                    }
                    Spacer()
                }.toggleStyle(.checkbox).padding(.vertical,14)
                WheelPlot(policy:engine.profile.policy,ru:desk.ru).padding(.bottom,12)
            }
            DeskDivider()
            DeskRow(title:l("Масштаб с прокруткой","Scroll to zoom"),
                    subtitle:l("Через меню «Вид» в Просмотре и совместимых браузерах. Без подходящей команды сохранится обычная прокрутка.",
                               "Uses the View menu in Preview and supported browsers. Falls back to scrolling if no command matches.")) {
                Toggle(l("Масштаб","Zoom"),isOn:$engine.profile.zoom).labelsHidden()
            }
            if engine.profile.zoom {
                DeskDivider()
                HStack {
                    Picker(l("Клавиши","Keys"),selection:$engine.profile.zoomChord) {
                        ForEach(ZoomChord.allCases) {key in Text(key.rawValue).tag(key)}
                    }.frame(maxWidth:163)
                    Spacer()
                    Picker(l("Отклик","Response"),selection:$engine.profile.zoomRate) {
                        ForEach(ZoomRate.allCases) {rate in Text(rate.label(desk.ru)).tag(rate)}
                    }.frame(maxWidth:195)
                }.padding(.vertical,11)
                HStack(spacing:18) {
                    Toggle(l("Двумя пальцами","Two-finger scroll"),isOn:$engine.profile.trackpadZoom)
                    Toggle(l("Инверсия масштаба","Reverse zoom"),isOn:$engine.profile.zoomReversed)
                }.toggleStyle(.checkbox).padding(.bottom,12)
            }
        }
    }
    private func assign(_ name:String,_ value:Binding<WheelButtonAction>)->some View {
        DeskRow(title:name) {
            Picker(name,selection:value) {
                ForEach(WheelButtonAction.allCases) {action in Text(action.label(desk.ru)).tag(action)}
            }.labelsHidden().frame(maxWidth:232)
        }
    }
}

struct WheelPlot:View {
    let policy:WheelPolicy
    let ru:Bool
    var body:some View {
        let steps=policy.steps(ticks:1,points:37)
        let total=steps.reduce(0,+)
        HStack(spacing:10) {
            Text(ru ? "Пример одного шага":"One-step example").font(.planet(11.5)).foregroundStyle(Color.steel)
            GeometryReader {geo in
                let maxBar=geo.size.width/6
                HStack(alignment:.bottom,spacing:2) {
                    ForEach(0..<6) {i in
                        let step=i<steps.count ? abs(steps[i]):0
                        RoundedRectangle(cornerRadius:2).fill(Color.ember.opacity(step>0 ? 0.9:0.2))
                            .frame(width:max(1,maxBar-2),height:max(2,CGFloat(step)/CGFloat(max(1,abs(total)))*20))
                    }
                }.frame(maxHeight:.infinity,alignment:.bottom)
            }.frame(height:20)
            Text("\(total) pt").font(.figures(11.5,600))
        }.padding(.horizontal,11).padding(.vertical,8).background(Color.controlBase,in:RoundedRectangle(cornerRadius:8))
    }
}

struct HoverPanel:View {
    @Bindable var desk:ConsoleModel
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        @Bindable var engine=desk.hover
        SessionStrip(desk:desk,running:engine.running,deadline:engine.deadline,
                     enabled:desk.trusted && engine.canStart && (!engine.peek || !desk.photoEnabled || desk.capturingSelection != nil),
                     minutes:$desk.hoverMinutes) {
            if engine.running {engine.stop()}
            else {
                desk.now=ProcessInfo.processInfo.systemUptime;engine.ru=desk.ru
                engine.photoApp=desk.photoEnabled && desk.photoAccess && engine.peek ? desk.capturingSelection:nil
                engine.start(seconds:desk.hoverMinutes*60)
            }
        }
        if engine.failed {
            DeskFootnote(value:l("Не удалось начать. Проверьте разрешение и выбранные программы.",
                                 "Could not start. Check access and selected apps."),warn:true)
        }
        VStack(alignment:.leading,spacing:17) {
            DeskSection(title:l("Dock","Dock")) {
                DeskRow(title:l("Показать окна при наведении","Peek on hover"),
                        subtitle:l("До восьми схем без заголовков","Up to eight outlines without window titles")) {
                    Toggle(l("Обзор","Overview"),isOn:$engine.peek).labelsHidden()
                }
                DeskDivider()
                DeskRow(title:l("Повторный клик по значку","Click active app icon"),
                        subtitle:l("Для активного приложения","Only the current foreground app")) {
                    Picker(l("Клик","Click"),selection:$engine.click) {
                        ForEach(DockClickChoice.allCases) {mode in Text(mode.name(desk.ru)).tag(mode)}
                    }.labelsHidden().frame(maxWidth:179)
                }
                if engine.peek {
                    DeskDivider()
                    DeskRow(title:l("Снимки одной программы","One app’s thumbnails"),
                        subtitle:l("Требуют разрешения записи экрана. Без записи на диск.",
                                   "Requires Screen Recording access. No files are saved.")) {
                        if desk.photoAccess {
                            Toggle(l("Миниатюры","Thumbnails"),isOn:$desk.photoEnabled).labelsHidden()
                        } else {
                            Button(l("Разрешение…","Permission…")){desk.askForPreviews()}.buttonStyle(DeskAction())
                        }
                    }
                    if desk.photoAccess && desk.photoEnabled {
                        RunningPicker(desk:desk,placeholder:l("Выберите программу для снимков","Select app for thumbnails"),
                                      selected:$desk.capturingSelection).padding(.bottom,12)
                    } else if desk.photoRequested && !desk.photoAccess {
                        DeskFootnote(value:l("Если доступ уже выдан, перезапустите YSKlanet Windows.",
                            "If access is already granted, relaunch YSKlanet Windows."),warn:true).padding(.bottom,10)
                    }
                }
            }
            DeskSection(title:l("Фокус","Focus")) {
                DeskRow(title:l("Поднять окно под курсором","Raise window under pointer"),
                        subtitle:l("Когда курсор остановится. Печать продолжится в этом окне.",
                                   "After a dwell. Your next keystrokes will go to that window.")) {
                    Toggle(l("Фокус","Focus"),isOn:$engine.focus).labelsHidden()
                }
                if engine.focus {
                    RunningPicker(desk:desk,placeholder:l("Любое обычное окно","Any standard window"),
                                  selected:$engine.focusApp).padding(.bottom,10)
                }
                if engine.focus || engine.peek {
                    DeskDivider()
                    HStack(spacing:12) {
                        Text(l("Задержка","Dwell")).font(.planet(13.5,625))
                        Slider(value:$engine.delay,in:0.25...1.50,step:0.05)
                            .accessibilityLabel(l("Задержка","Dwell"))
                        Text(String(format:"%.2f s",engine.delay)).font(.figures(13,550)).frame(width:65)
                    }.padding(.vertical,16)
                }
            }
        }.disabled(engine.running)
        DeskFootnote(value:l("На результат влияют режим автоскрытия Dock и поддержка Универсального доступа в приложении. Если окно не определяется, откройте обзор вручную в «Раскладке».",
            "Behavior depends on Dock auto-hide and the app’s Accessibility support. The Layouts page also opens an overview manually."))
    }
}
