import SwiftUI

struct Studio: View {
    @Bindable var model: EdgeModel
    var tone:Color {model.skin.accent}

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 207).background(model.skin.rail)
            Color.line.frame(width: 1)
            VStack(spacing: 0) {
                if model.page == .home {
                    HomeDesk(model:model)
                } else if model.page == .desk {
                    Workspace(model: model)
                } else if model.page == .workbench {
                    WorkbenchView(model:model)
                } else if model.page == .mac {
                    MacStudio(model:model)
                } else if model.page == .ai {
                    AICenter(model: model)
                } else {
                    titleBar
                    if tabs.count > 1 { subnavigation }
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 15) {
                            switch model.page {
                            case .home, .desk, .ai, .workbench, .mac: EmptyView()
                            case .style: ThemesPage(model: model)
                            case .scenes: ScenesPage(model:model)
                            case .weather: ParticlesPage(model:model)
                            case .edges: EdgesPage(model:model)
                            case .gestures: GesturesPage(model:model)
                            case .island: IslandPage(model: model)
                            case .pointer: PointerPage(model: model)
                            case .focus: FocusPage(model: model)
                            case .monitor: MonitorPage(model: model)
                            case .settings: OptionsPage(model: model)
                            }
                        }
                        .frame(maxWidth: 890, alignment: .leading).padding(.horizontal, 28)
                        .padding(.bottom, 26).frame(maxWidth: .infinity)
                    }
                    .id(model.page)
                    .scrollBounceBehavior(.basedOnSize)
                }
                if let notice = model.notice, model.page != .desk {
                    Text(notice).font(.callout).padding(.bottom, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(model.skin.background)
        }
        .background(model.skin.background).ignoresSafeArea()
        .opacity(model.presenting ? 0:1).allowsHitTesting(!model.presenting).accessibilityHidden(model.presenting)
        .environment(\.studioSkin,model.skin)
        .font(.planet(13,525)).foregroundStyle(.white).preferredColorScheme(.dark)
        .tint(tone)
        .sheet(item:$model.deskSheet,onDismiss:{model.runPendingCommand()}) {item in
            DeskDialog(model: model, mode: item).preferredColorScheme(.dark)
                .environment(\.studioSkin,model.skin).font(.planet(13,525))
        }
        .environment(\.locale,model.interfaceLocale)
    }

    private var tabs: [Page] {
        switch model.page {
        case .style,.weather,.pointer,.scenes,.edges: [.style,.scenes,.pointer,.weather,.edges]
        case .island, .gestures: [.island,.gestures]
        default: [model.page]
        }
    }

    private var subnavigation: some View {
        HStack(spacing:21) {
            ForEach(tabs,id:\.self) { tab in
                Button { model.page = tab } label: {
                    Text(tab == .style ? model.l("Темы","Themes") : tab == .island ? model.l("Панель","Panel") : model.title(tab))
                        .font(.planet(14,tab == model.page ? 725:525))
                        .foregroundStyle(tab == model.page ? Color.white : model.skin.muted)
                        .padding(.bottom, 11)
                        .overlay(alignment: .bottom) {
                            if tab == model.page { model.skin.accent.frame(height: 2) }
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(tab == model.page ? .isSelected : [])
            }
            Spacer(minLength:8)
            if tabs.first == .style {
                Button {model.showIdentity()} label:{
                    Label(model.l("Шрифт и знак","Type and mark"),systemImage:"textformat")
                        .font(.planet(12.5,600)).foregroundStyle(model.skin.accent).lineLimit(1)
                        .padding(.bottom,11).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.background(alignment: .bottom) { Color.line.frame(height: 1) }
            .padding(.horizontal, 28).padding(.bottom, 18)
    }

    private var titleBar: some View {
        HStack(spacing: 12) {
            Text(model.title(tabs.first ?? model.page)).font(.planet(25,700))
                .lineLimit(1).minimumScaleFactor(0.86).layoutPriority(1)
            Spacer(minLength:6)
            if model.tryOn != nil {
                TrialControls(model:model)
            } else if model.paused {
                Button { model.togglePause() } label: {
                    Label(model.l("Вернуть эффекты", "Resume effects"), systemImage: "play.fill")
                }.buttonStyle(EdgeButton(tint: tone))
            } else {
                if model.page == .edges {
                    if model.prefs.design.perimeter.enabled {
                        Button {model.prefs.design.perimeter.enabled=false} label:{
                            Label(model.l("Убрать края","Turn off edges"),systemImage:"rectangle.dashed")
                        }.buttonStyle(EdgeButton()).help(model.l("Остальные эффекты останутся включены.",
                                                                "Leave the other effects as they are."))
                    } else {
                        Button {model.tryScene(edges:model.prefs.design.perimeter)} label: {
                            Label(model.l("Примерить 20 с","Try for 20s"),systemImage:"play")
                        }.buttonStyle(EdgeButton(tint:tone)).disabled(!model.animating)
                            .help(model.l("Через 20 секунд края исчезнут, если их не оставить.",
                                          "Edges turn off again in 20 seconds unless you keep them."))
                    }
                } else if model.page == .style {
                    Button { model.tryScene() } label: {
                        Label(model.l("Примерить 20 с", "Try for 20s"), systemImage: "play")
                    }.buttonStyle(EdgeButton(tint: tone))
                        .help(model.l("Вернуть исходный вид через 20 секунд.", "Restore original look after 20 seconds."))
                }
                Button { model.togglePause() } label: {
                    Label(model.l("Пауза эффектов", "Pause effects"), systemImage: "eye.slash")
                }.buttonStyle(EdgeButton())
                    .help(model.l("Скрыть фон, эффекты и островок. Таймер продолжит работу.",
                                  "Hide background, effects and island. The timer keeps running."))
            }
        }.padding(.horizontal, 28).padding(.top, 35).padding(.bottom, 18)
    }

    private var sidebar: some View {
        VStack(alignment:.leading, spacing: 0) {
            HStack(spacing:5) {
                Button {model.showIdentity()} label:{
                    HStack(spacing:7) {
                        if model.mark != .quiet {StudioEmblem(mark:model.mark,compact:true).frame(width:32,height:32)}
                        Text("YSKlanet").font(.wordmark(19,675)).tracking(-0.55).lineLimit(1)
                    }.frame(height:34).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(model.l("Выбрать шрифт, знак и язык","Choose type, mark and language"))
                    .accessibilityLabel(model.l("YSKlanet. Шрифт и знак","YSKlanet. Type and mark"))
                Spacer(minLength:0)
                LanguageMenu(model:model)
            }.padding(.top,31).padding(.leading,17).padding(.trailing,14).padding(.bottom,11)
            Button { model.deskSheet = .palette } label: {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13))
                    Text(model.l("Найти", "Search")).font(.planet(14,500))
                    Spacer()
                    Text("⌘K").font(.figures(12,575))
                }.foregroundStyle(model.skin.muted).padding(.horizontal,6).frame(height:33)
                    .overlay(alignment:.bottom){Color.line.frame(height:1)}
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 15).padding(.bottom, 12)
                .help(model.l("Проекты, задачи, материалы и команды", "Projects, tasks, materials and commands"))
            ForEach([Page.home,.desk,.ai,.focus,.workbench,.mac,.monitor,.style,.island],id:\.self){page in
                if page == .workbench || page == .style {Color.clear.frame(height:7)}
                nav(page)
            }
            Color.line.frame(height:1).padding(.horizontal,19).padding(.vertical,7)
            HStack {
                Text(model.l("Мои проекты", "My projects")).font(.planet(12,675)).foregroundStyle(model.skin.muted)
                Spacer()
                FlatIcon(symbol: "plus", label: model.l("Создать проект", "New project")) { model.deskSheet = .newProject }
                    .disabled(model.projects.book.list.count >= 32 || model.projects.storageUnavailable)
            }.padding(.leading, 22).padding(.trailing, 13).padding(.bottom, 3)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(model.emptyStarter ? [] : model.projects.book.projects) { item in
                        Button {
                            model.selectProject(item.id)
                            model.page = .desk
                        } label: {
                            HStack(spacing:9) {
                                Circle().fill(Color(hex:item.color.rawValue)).frame(width: 8, height: 8)
                                Text(item.title).font(.planet(13,model.page == .desk && item.id == model.project.id ? 625:475))
                                    .lineLimit(1).minimumScaleFactor(0.93).truncationMode(.middle).foregroundStyle(model.page == .desk && item.id == model.project.id ? Color.white : model.skin.muted)
                                Spacer(minLength: 0)
                                if item.id == model.activeTimerProject && model.timer.phase == .running {
                                    Image(systemName:"timer").foregroundStyle(tone).font(.caption)
                                } else if model.page == .desk && item.id == model.project.id {
                                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(model.skin.muted)
                                }
                            }.padding(.leading,10).padding(.trailing,4).frame(height:32).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(model.page == .desk && item.id == model.project.id ? .isSelected : [])
                            .help(item.title)
                    }
                    if model.projects.book.list.contains(where: \.archived) {
                        Button { model.deskSheet = .archive } label: {
                            Label(model.l("Архив","Archive"),systemImage:"archivebox")
                                .font(.planet(12,500)).foregroundStyle(model.skin.muted)
                                .frame(maxWidth:.infinity,alignment:.leading).padding(.leading, 10).frame(height:32)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 13)
            }.scrollBounceBehavior(.basedOnSize)
            if model.timer.phase != .ready || model.isAwake {
                Button { model.page = .focus } label: {
                    HStack {
                        Image(systemName: model.timer.phase != .ready ? "timer" : "cup.and.saucer.fill")
                        Text(model.timer.phase != .ready ? model.text : model.awakeRemaining)
                            .monospacedDigit().font(.figures(14,675))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(9).foregroundStyle(tone)
                }.buttonStyle(.plain).padding(.horizontal, 13).padding(.bottom, 6)
            }
            nav(.settings)
            Color.line.frame(height: 1).padding(.horizontal, 18).padding(.vertical, 9)
            HStack(spacing: 7) {
                Button { model.togglePause() } label: {
                    Label(model.paused ? model.l("Вернуть","Resume") : model.l("Эффекты","Effects"),
                          systemImage: model.paused ? "eye" : "eye.slash")
                        .foregroundStyle(model.paused ? tone : model.skin.muted).font(.planet(12,600)).lineLimit(1)
                }.buttonStyle(.plain)
                    .help(model.l("Приостановить оформление и островок. Для показа экрана выберите соседнюю кнопку.","Pause overlays and the island. Use the adjacent button for screen sharing."))
                Spacer()
                FlatIcon(symbol:"rectangle.slash",label:model.l("Скрыть YSKlanet при показе экрана  ⇧⌘D","Hide YSKlanet for screen sharing  ⇧⌘D")) {model.requestPresentation()}
                FlatIcon(symbol:"power", label:model.l("Завершить YSKlanet", "Quit YSKlanet")) { model.onQuit?() }
            }.padding(.horizontal, 19).padding(.bottom, 13)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }

    private func nav(_ item: Page) -> some View {
        let title = item == .monitor ? model.l("Мониторинг", "Mac stats") : item == .island ? model.l("Островок","Island") : model.title(item)
        return NavControl(item:item,title:title,active:tabs.first==item,counter:item == .ai ? model:nil) {
            model.page=item
        }
    }
}

struct TrialControls:View {
    let model:EdgeModel
    var body:some View {
        Text("\(model.trialSeconds) " + model.l("с", "s"))
            .font(.figures(13,675)).foregroundStyle(model.skin.accent).frame(minWidth:36,alignment:.trailing)
        Button(model.l("Вернуть", "Undo")) { model.endTrial(keep: false) }.buttonStyle(EdgeButton())
        Button(model.l("Оставить", "Keep")) { model.endTrial(keep: true) }.buttonStyle(EdgeButton(tint:model.skin.accent))
    }
}

/// Keep timer observation local to this label. Do not expose counts when sharing privately.
private struct SidebarActivity:View {
    let model:EdgeModel
    @ViewBuilder var body:some View {
        if !model.ai.showingExample,let counts=model.activityCount(),counts.monitor>0 {
            let alert=counts.attention>0
            let active=counts.busy>0
            let count=alert ? counts.attention:(active ? counts.busy:counts.monitor)
            let label=alert ? model.l("Нужно внимание","Needs attention"):
                      active ? model.l("В работе","In progress"):model.l("Под наблюдением","Watching")
            let detail=label+" · "+String(count)
            Text((alert ? "!":(active ? "▸":""))+(count>99 ? "99+":String(count)))
                .font(.figures(11.25,650)).lineLimit(1).minimumScaleFactor(0.94)
                .foregroundStyle(alert ? model.skin.accent:model.skin.muted)
                .accessibilityLabel(detail).help(detail)
        }
    }
}

private struct NavControl: View {
    @Environment(\.studioSkin) private var interfaceSkin
    let item: Page
    let title: String
    let active: Bool
    let counter:EdgeModel?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: item.icon).font(.system(size: item == .island ? 13 : 15, weight: .medium))
                    .frame(width:20).foregroundStyle(active ? interfaceSkin.accent : interfaceSkin.muted)
                HStack(spacing:3) {
                    Text(title).font(.planet(13.5,active ? 700:550)).lineLimit(1).minimumScaleFactor(0.95)
                        .foregroundStyle(active ? Color.white : Color.white.opacity(0.86))
                    Spacer(minLength:0)
                    if let counter {SidebarActivity(model:counter)}
                }
            }.padding(.leading,21).padding(.trailing,17).frame(height:33)
                .background(Color.white.opacity(active ? 0.068:hovering ? 0.044:0))
                .overlay(alignment:.leading){if active {interfaceSkin.accent.frame(width:2,height:21)}}
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { hovering = $0 }.accessibilityAddTraits(active ? .isSelected : [])
            .contextMenu {
                if let counter {
                    Button(counter.l("Открыть сводку","Open summary")){counter.revealSummary()}
                    if counter.background.visible {
                        Button(counter.l("Скрыть мини-панель","Hide task panel")){counter.background.closePanel?()}
                    } else {
                        Button(counter.l("Показать мини-панель","Show task panel")){counter.background.showPanel?()}
                            .disabled(!counter.mayFloatActivity)
                    }
                }
            }
    }
}

struct FlatIcon: View {
    let symbol: String
    let label: String
    @Environment(\.studioSkin) private var interfaceSkin
    var color: Color? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight:.medium))
                .frame(width: 26, height: 26).foregroundStyle(hover ? Color.white : color ?? interfaceSkin.muted)
                .background(Color.white.opacity(hover ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help(label).accessibilityLabel(label)
    }
}

struct ThemesPage: View {
    @Bindable var model: EdgeModel
    var tone: Color { model.tone }
    @State private var group: CollectionKind = .atelier
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                if model.prefs.island {
                    HStack(spacing: 8) {
                        Image(systemName: model.theme.icon).foregroundStyle(tone)
                        Spacer()
                        Text(model.timer.phase == .running ? model.text : model.timeOfDay)
                            .monospacedDigit().fontWeight(.semibold)
                    }
                    .font(.planet(11,500)).padding(.horizontal, 13)
                    .frame(width: 158, height: 25).background(.black, in: UnevenRoundedRectangle(
                        bottomLeadingRadius: 13, bottomTrailingRadius: 13))
                }
                Spacer()
            }
            Spacer()
            VStack(alignment: .leading, spacing: 5) {
                Label(model.label(model.theme.family).uppercased(), systemImage: model.theme.icon).tracking(1.3)
                    .font(.planet(12,675))
                    .foregroundStyle(tone)
                Text(model.name(model.theme)).font(.planet(36,725))
                Text(model.subtitle(model.theme)).font(.planet(13,600)).foregroundStyle(.white.opacity(0.83))
            }.shadow(color: .black.opacity(0.4), radius: 5).padding(23)
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 218)
        .background {
            LiveBackdrop(model:model, preview:true)
            if model.prefs.weather && model.prefs.design.plane == .behind { WeatherSample(model:model) }
            LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.27), .clear], startPoint: .bottomLeading, endPoint: .trailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.line, lineWidth: 1))
        .overlay(alignment:.bottomTrailing) {
            HStack(spacing:8) {
                IconControl(symbol:"chevron.left",label:model.l("Предыдущая тема","Previous theme"),size:31) {
                    model.choose(model.theme.moving(-1))
                }
                IconControl(symbol:"chevron.right",label:model.l("Следующая тема","Next theme"),size:31) {
                    model.choose(model.theme.next)
                }
            }.padding(7).background(.black.opacity(0.47),in:Capsule()).padding(17)
        }
        .onAppear { group = model.theme.family }
        .onChange(of:model.theme) { _, value in group = value.family }

        HStack(spacing:14) {
            Text(model.l("Палитра приложения","App palette")).font(.planet(14,650))
            Spacer(minLength:4)
            SkinSelector(model:model,small:true).frame(maxWidth:355)
        }

        HStack {
            Text(model.l("Коллекции","Collections")).font(.planet(16,675))
            Spacer()
            Picker(model.l("Коллекция","Collection"),selection:$group) {
                ForEach(CollectionKind.allCases,id:\.self) { family in
                    Text(model.label(family)).tag(family)
                }
            }.labelsHidden().pickerStyle(.segmented).frame(width:358)
        }
        HStack(spacing: 12) {
            ForEach(group.items, id: \.self) { theme in
                ThemeCard(title: model.name(theme), theme: theme, palette:model.prefs.design.palette, active: model.theme == theme,
                          check: model.l("Выбрано", "Selected")) { model.choose(theme) }
            }
        }
        if model.theme.custom && group == .studio { PaletteControls(model:model) }
        Block {
            AccentRow(model:model)
            Rule()
            CheckRow(icon:"desktopcomputer",title:model.l("Фон рабочего стола","Desktop background"),
                     detail:model.l("Выключите, чтобы увидеть исходные обои.","Turn off to see your original wallpaper."),
                     value:$model.prefs.desktop)
            Rule()
            SettingRow(icon:"sparkles",title:model.l("Частицы","Particles"),
                       detail:model.label(model.prefs.design.particle.actual(model.theme)) + "  ·  " + model.label(model.prefs.design.wind)) {
                HStack(spacing:12) {
                    Button(model.l("Настроить","Customize")) { model.page = .weather }.buttonStyle(EdgeButton())
                    Toggle(model.l("Частицы","Particles"),isOn:$model.prefs.weather).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
        }
        if !model.motion { MotionNote(model: model) }
        ProjectColors(model:model)
        SectionLabel(text:model.l("Переходы и цвет","Transitions and color"))
        Block {
            ChoiceRow(model:model,icon:"rectangle.on.rectangle",title:model.l("Смена темы","Theme transition"),
                      value:$model.prefs.design.transition)
            if model.prefs.design.transition != .instant {
                Rule()
                ValueRow(icon:"clock",title:model.l("Длительность","Duration"),
                         value:$model.prefs.design.transitionTime,suffix:model.l(" мс"," ms"),
                         multiplier:1000,range:0.15...1.6)
            }
            Rule()
            ChoiceRow(model:model,icon:"camera.filters",title:model.l("Фильтр фона","Background filter"),
                      value:$model.prefs.design.finish)
            Rule()
            ValueRow(icon:"sun.min",title:model.l("Затемнение","Dimming"),
                     value:$model.prefs.design.dim,range:0...0.75)
            Rule()
            ValueRow(icon:"waveform",title:model.l("Скорость живых фонов","Live wallpaper speed"),
                     value:$model.prefs.design.liveSpeed)
            Rule()
            CheckRow(icon:"move.3d",title:model.l("Параллакс за курсором","Pointer parallax"),
                     detail:model.l("Фон рабочего стола слегка смещается вслед за указателем.","Adds subtle depth as you move over the desktop."),
                     value:$model.prefs.design.parallax)
            if model.prefs.design.parallax {
                Rule()
                ValueRow(icon:"square.3.layers.3d",title:model.l("Глубина","Depth"),value:$model.prefs.design.depth)
            }
        }
        SectionLabel(text:model.l("Расписание","Schedule"))
        Block {
            ChoiceRow(model:model,icon:"calendar",title:model.l("Смена тем","Rotate themes"),
                      detail:scheduleHint,value:$model.prefs.schedule)
            if model.prefs.schedule == .daylight {
                Rule()
                timeRow(true)
                Rule()
                timeRow(false)
            }
        }
        Hint(icon:"cursorarrow.click",text:model.l("Выбор темы вручную отключает расписание. Для смены акцента выберите цвет в палитре.",
                                                   "Selecting a theme manually disables scheduling. Pick a swatch to override its accent."))
    }

    private var scheduleHint: String {
        switch model.prefs.schedule {
        case .fixed: model.l("Выбранная тема останется активной.","Keep the current theme.")
        case .season: model.l("Праздники, сакура весной и полярное сияние в остальные дни.",
                              "Holiday themes, spring blossoms and aurora the rest of the year.")
        case .daylight: model.l("Две темы по местному времени Mac.","Two themes based on local Mac time.")
        case .hourly: model.l("По порядку в начале каждого часа, с полуночи.","Switch on the hour, starting at midnight.")
        }
    }

    private func timeRow(_ day:Bool) -> some View {
        let title = day ? model.l("День с","Day starts") : model.l("Ночь с","Night starts")
        let hour = Binding<Int>(get:{ day ? model.prefs.design.dayStart : model.prefs.design.nightStart },
                                set:{ h in
            var d = model.prefs.design
            if day { d.dayStart = h } else { d.nightStart = h }
            d.sanitize()
            model.prefs.design = d
        })
        return SettingRow(icon:day ? "sun.max" : "moon",title:title) {
            HStack(spacing:9) {
                Picker(title, selection:hour) {
                    ForEach(0..<24,id:\.self) { h in
                        if h != (day ? model.prefs.design.nightStart : model.prefs.design.dayStart) {
                            Text(String(format:"%02d:00",h)).tag(h)
                        }
                    }
                }.frame(width:102).labelsHidden()
                Picker(model.l("Тема","Theme"), selection:day ? $model.prefs.design.dayTheme : $model.prefs.design.nightTheme) {
                    ForEach(Theme.allCases,id:\.self) { t in Text(model.name(t)).tag(t) }
                }.frame(width:157).labelsHidden()
            }
        }
    }
}

struct ThemeCard: View {
    @Environment(\.studioSkin) private var interfaceSkin
    let title: String
    let theme: Theme
    let palette: Palette
    let active: Bool
    let check: String
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Landscape(theme: theme,palette:palette).frame(height: 72)
                    .overlay(alignment: .topTrailing) {
                        if active {
                            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(interfaceSkin.ink, theme.accent).font(.planet(19,500))
                                .shadow(radius: 3).padding(8)
                        }
                    }
                HStack(spacing: 7) {
                    Circle().fill(theme.accent).frame(width: 7, height: 7)
                    Text(title).font(.planet(13,675)).lineLimit(1).minimumScaleFactor(0.9)
                }.padding(.horizontal, 11).frame(height: 34)
            }
            .background(active ? theme.accent.opacity(0.14) : interfaceSkin.surface)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
                active ? theme.accent : .white.opacity(hovered ? 0.35 : 0.10), lineWidth: active ? 2 : 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }
            .accessibilityLabel(title).accessibilityValue(active ? check : "")
    }
}

struct AccentRow: View {
    @Bindable var model: EdgeModel
    var body: some View {
        SettingRow(icon:"paintpalette", title:model.l("Акцент","Accent"),detail:model.label(model.prefs.design.accent)) {
            HStack(spacing:9) {
                ForEach(Accent.allCases,id:\.self) { choice in
                    let selected = choice == model.prefs.design.accent
                    Button { model.prefs.design.accent = choice } label: {
                        Circle().fill(choice.rgb.map { Color(hex:$0) } ?? (model.theme.custom ? model.prefs.design.palette.accent : model.theme.accent))
                            .frame(width:22,height:22)
                            .overlay {
                                if choice == .theme { Image(systemName:"sparkles").foregroundStyle(model.skin.ink) }
                                else if selected { Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(model.skin.ink) }
                            }
                            .padding(3).overlay(Circle().stroke(.white.opacity(selected ? 0.86 : 0),lineWidth:1.45))
                            .contentShape(Circle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(model.label(choice))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(model.label(choice))
                }
            }
        }
    }
}

struct MotionNote: View {
    let model: EdgeModel
    var body: some View {
        Hint(icon: "pause.circle", text: model.timerQuiet ?
                model.l("Включена тишина во время таймера. Поставьте его на паузу, чтобы вернуть эффекты.",
                        "Quiet timer is active. Pause the timer to restore effects.") : model.systemReduced ?
                model.l("Анимации отключены в macOS. Включите движение в Универсальном доступе.",
                        "Motion is reduced in macOS Accessibility settings.") :
                model.l("Анимации приостановлены. Проверьте раздел «Настройки» и режим энергосбережения.",
                        "Animations are paused. Check Settings and Low Power Mode."))
    }
}
