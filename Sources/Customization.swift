import SwiftUI

struct IslandPage: View {
    @Bindable var model: EdgeModel
    var body: some View {
        ZStack {
            Landscape(theme: model.theme,palette:model.prefs.design.palette)
            Color.black.opacity(0.35)
            IslandView(model: model, preview: true)
                .frame(width: model.prefs.scale.width, height: 208)
                .shadow(color: .black.opacity(0.5), radius: 15, y: 7)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(height: 242)
        .clipShape(RoundedRectangle(cornerRadius: 19))
        Block {
            SettingRow(icon: "capsule.fill", title: model.l("Показывать островок", "Show island")) {
                HStack(spacing: 14) {
                    Button(model.expanded ? model.l("Свернуть", "Collapse") : model.l("Развернуть", "Expand")) {
                        model.setExpanded(!model.expanded)
                    }.buttonStyle(EdgeButton()).disabled(!model.prefs.island || !model.running)
                    Toggle(model.l("Показывать островок", "Show island"), isOn: $model.prefs.island).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
            Rule()
            SettingRow(icon: "rectangle.topthird.inset.filled", title: model.l("Расположение", "Position"),
                       detail: model.companion && model.prefs.position == .automatic
                       ? model.l("Запущен Vorssaint. Островок справа.", "Vorssaint is running. Island on the right.") : nil) {
                Picker(model.l("Расположение", "Position"), selection: $model.prefs.position) {
                    Text(model.l("Авто", "Auto")).tag(Position.automatic)
                    Text(model.l("У камеры", "Camera")).tag(Position.notch)
                    Text(model.l("Ниже меню", "Below menu")).tag(Position.floating)
                    Text(model.l("Справа", "Right")).tag(Position.right)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 314)
            }
            Rule()
            SettingRow(icon: "arrow.left.and.right", title: model.l("Ширина панели", "Panel width")) {
                Picker(model.l("Ширина панели", "Width"), selection: $model.prefs.scale) {
                    Text(model.l("Малая", "Small")).tag(Scale.small)
                    Text(model.l("Средняя", "Medium")).tag(Scale.medium)
                    Text(model.l("Большая", "Large")).tag(Scale.large)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 252)
            }
            Rule()
            SettingRow(icon: "battery.75percent", title: model.l("Слева в островке", "Left indicator")) {
                Picker(model.l("Индикатор", "Indicator"), selection: Binding(
                    get: { model.prefs.compactWidget ?? .charge },
                    set: { model.prefs.compactWidget = $0 })) {
                    Text(model.l("Заряд", "Power")).tag(Widget.charge).disabled(!model.prefs.metrics)
                    Text("CPU").tag(Widget.cpu).disabled(!model.prefs.metrics)
                    Text("RAM").tag(Widget.memory).disabled(!model.prefs.metrics)
                    Text("YSK").tag(Widget.logo)
                    Text(model.l("Глазки","Eyes")).tag(Widget.eyes)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 317)
            }
            Rule()
            if model.prefs.compactWidget == .eyes {
                SettingRow(icon:"eyes",title:model.l("Глазки следят за курсором","Eyes follow the pointer"),
                           detail:model.l("Взгляд меняется на выбранном экране, пока движение разрешено.",
                                          "The eyes look toward your pointer on the selected display when motion is enabled.")) { EmptyView() }
                Rule()
            }
            CheckRow(icon:"eye.slash",title:model.l("Скрыть данные проекта","Hide project content"),
                     detail:model.l("Не показывать названия, задачи и файлы на островке. Отключает приём файлов в нём.",
                                    "Hide titles, tasks and file names on the island. Also disables island drops."),
                     value:$model.prefs.hideIslandContent)
            Rule()
            CheckRow(icon: "cursorarrow.motionlines", title: model.l("Открывать при наведении", "Expand on hover"),
                     value: $model.prefs.hover)
            if model.prefs.hover {
                Rule()
                ValueRow(icon: "clock", title: model.l("Задержка", "Delay"), value: $model.prefs.hoverDelay,
                         suffix: model.l(" мс", " ms"), multiplier: 1000)
            }
        }
        SectionLabel(text:model.l("Внешний вид","Appearance"))
        Block {
            ChoiceRow(model:model,icon:"paintbrush",title:model.l("Материал","Material"),value:$model.prefs.design.skin)
            Rule()
            ChoiceRow(model:model,icon:"rectangle.roundedtop",title:model.l("Форма","Shape"),value:$model.prefs.design.shape)
            Rule()
            ChoiceRow(model:model,icon:"waveform.path",title:model.l("Раскрытие","Expansion"),value:$model.prefs.design.islandMotion)
            Rule()
            CheckRow(icon:"timer",title:model.l("Прогресс в свёрнутом виде","Compact progress bar"),
                     detail:model.l("Показывать линию обратного отсчёта.","Show countdown progress below the compact island."),
                     value:$model.prefs.design.progressLine)
            Rule()
            SettingRow(icon:"hand.draw",title:model.l("Управление трекпадом","Trackpad control")) {
                Button(model.l("Назначить жесты","Map gestures")) { model.page = .gestures }.buttonStyle(EdgeButton())
            }
        }
        Hint(text:model.l("Нажмите на верхнюю строку, чтобы открыть или свернуть островок. Булавка удерживает панель открытой. Внизу можно перейти к задачам, полке, таймеру или оформлению.",
                          "Click the top strip to open or collapse the island. Pin to keep it open. Switch to tasks, files, timer or appearance below."))
    }
}

struct PointerPage: View {
    @Bindable var model: EdgeModel
    @State private var test = 0
    @State private var previous:PointerSnapshot?

    var body: some View {
        ZStack {
            Landscape(theme: model.theme,palette:model.prefs.design.palette)
            Color.black.opacity(0.52)
            VStack(spacing: 11) {
                Image(systemName: "cursorarrow.motionlines")
                    .font(.system(size: 34, weight: .medium)).foregroundStyle(model.tone)
                Text(model.l("Проведите курсором", "Move your pointer here"))
                    .font(.planet(19,675))
                Text(model.l("Проверьте эффект в этой области", "Try an effect in this area"))
                    .font(.planet(12,500)).foregroundStyle(.white.opacity(0.83))
            }.shadow(radius: 3)
            if model.motion {
                TrialField(prefs: model.prefs, theme: model.theme, pulse: test,
                           showLocalTrail: model.paused || !model.prefs.needsPointer)
            }
        }.frame(height: 165).clipShape(RoundedRectangle(cornerRadius: 19))

        HStack(spacing:7) {
            ForEach(PointerSet.allCases) {style in
                let active=style.matches(model.prefs)
                Button(model.label(style)) {
                    guard !active else {return}
                    previous=PointerSnapshot(model.prefs)
                    var next=model.prefs
                    style.apply(&next)
                    model.prefs=next
                    model.turn(1)
                }.buttonStyle(EdgeButton(tint:active ? model.skin.accent:nil))
                    .accessibilityAddTraits(active ? .isSelected:[])
            }
            Spacer(minLength:0)
            FlatIcon(symbol:"arrow.uturn.backward",label:model.l("Вернуть эффекты курсора","Undo pointer preset")){
                guard let previous else {return}
                var prefs=model.prefs
                previous.restore(&prefs)
                model.prefs=prefs
                self.previous=nil
            }.disabled(previous==nil)
        }
        Block {
            ChoiceRow(model:model,icon:"arrow.left.and.right",title:model.l("При перелистывании","Page turns"),
                      detail:model.l("У курсора при смене страницы, проекта или прокрутке в YSKlanet.",
                                     "At the pointer on page changes, project switches and scrolling in YSKlanet."),
                      value:$model.prefs.design.turn)
            if model.prefs.design.turn != .off {
                Rule()
                SettingRow(icon:"hand.draw",title:model.l("Попробовать","Try directions")) {
                    HStack(spacing:6) {
                        FlatIcon(symbol:"arrow.left",label:model.l("Влево","Left"),color:model.skin.accent) { model.turn(-1) }
                        FlatIcon(symbol:"arrow.right",label:model.l("Вправо","Right"),color:model.skin.accent) { model.turn(1) }
                        FlatIcon(symbol:"arrow.up",label:model.l("Вверх","Up"),color:model.skin.accent) { model.turn(-1,vertical:true) }
                        FlatIcon(symbol:"arrow.down",label:model.l("Вниз","Down"),color:model.skin.accent) { model.turn(1,vertical:true) }
                    }.disabled(!model.animating)
                }
                Rule()
                CheckRow(icon:"macwindow",title:model.l("При прокрутке в других приложениях","When scrolling in other apps"),
                         detail:model.l("Только направление прокрутки. Без клавиш, перехвата управления и записи событий.",
                                         "Scroll direction only. No keyboard events, input blocking or event logging."),
                         value:$model.prefs.externalScroll)
            }
        }
        SectionLabel(text:model.l("След курсора","Pointer trail"))
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:9),count:5),spacing:9) {
            ForEach(Pointer.allCases, id: \.self) { pointer in
                let selected = model.prefs.pointer == pointer
                Button { model.prefs.pointer = pointer } label: {
                    VStack(spacing: 10) {
                        Image(systemName: symbol(pointer)).font(.system(size: 23, weight: .medium))
                        Text(model.pointerTitle(pointer)).font(.planet(13,675))
                    }.frame(maxWidth: .infinity).frame(height: 72)
                        .foregroundStyle(selected ? model.tone : .white)
                        .background(selected ? model.tone.opacity(0.12) : model.skin.surface,
                                    in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(selected ? model.tone : Color.line, lineWidth: selected ? 1.6 : 1))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        Block {
            ChoiceRow(model:model,icon:"circle.circle",title:model.l("Подсветка курсора","Pointer halo"),
                      value:$model.prefs.design.halo)
            if model.prefs.design.halo != .off {
                Rule()
                ValueRow(icon:"circle.dashed",title:model.l("Радиус подсветки","Halo radius"),value:$model.prefs.design.radius)
            }
            Rule()
            AccentRow(model:model)
            Rule()
            ValueRow(icon:"arrow.up.left.and.arrow.down.right",title:model.l("Размер следа","Trail size"),
                     value:$model.prefs.design.pointerSize)
            Rule()
            ValueRow(icon:"line.diagonal",title:model.l("Длина следа","Trail length"),value:$model.prefs.design.trailLength)
            Rule()
            CheckRow(icon:"speedometer",title:model.l("Реакция на скорость","Speed response"),
                     detail:model.l("При быстром движении след становится крупнее.","Fast movements make the trail wider."),
                     value:$model.prefs.design.adaptive)
        }
        SectionLabel(text:model.l("Вылет и анимация","Burst animation"))
        Block {
            CheckRow(icon: "cursorarrow.rays", title: model.l("Вылет курсора", "Pointer burst"),
                     detail: model.l("При выходе из островка или у края экрана с активным следом.",
                                     "On leaving the island or at a screen edge with a trail enabled."),
                     value: $model.prefs.flyout)
            Rule()
            ChoiceRow(model:model,icon:"sparkles",title:model.l("Вид вылета","Burst style"),value:$model.prefs.design.flight)
            Rule()
            ValueRow(icon: "dial.medium", title: model.l("Интенсивность", "Intensity"), value: $model.prefs.intensity)
            Rule()
            SettingRow(icon: "sparkles", title: model.l("Проверить вылет", "Preview a burst")) {
                Button(model.l("Показать", "Try it")) { test += 1 }
                    .buttonStyle(EdgeButton(tint: model.tone)).disabled(!model.motion)
            }
        }
        SectionLabel(text:model.l("Для презентаций","Presenter tools"))
        Block {
            CheckRow(icon:"cursorarrow.click.2",title:model.l("Подсвечивать клик","Highlight clicks"),
                     detail:model.l("Проверяет состояние основной кнопки мыши, пока эффект включён.",
                                    "Samples the primary mouse button while this effect is enabled."),
                     value:$model.prefs.design.clickPulse)
            if model.prefs.design.clickPulse {
                Rule()
                ChoiceRow(model:model,icon:"smallcircle.filled.circle",title:model.l("Форма отклика","Click animation"),value:$model.prefs.design.clickShape)
            }
            Rule()
            CheckRow(icon:"hand.wave",title:model.l("Найти курсор встряхиванием","Shake to locate"),
                     detail:model.l("Быстро поводите курсором влево и вправо.","Move quickly left and right to show a beacon."),
                     value:$model.prefs.design.shake)
            Rule()
            CheckRow(icon:"scope",title:model.l("Прожектор","Spotlight"),
                     detail:model.l("Затемняет область вокруг указателя. Отключается также через меню YSKlanet.",
                                     "Dims the area around the pointer. You can also turn it off in the YSKlanet menu."),
                     value:$model.prefs.design.spotlight)
            if model.prefs.design.spotlight {
                Rule()
                ValueRow(icon:"circle",title:model.l("Размер луча","Beam size"),value:$model.prefs.design.spotSize)
                Rule()
                ValueRow(icon:"moon",title:model.l("Затемнение","Shade"),value:$model.prefs.design.shade,range:0.15...0.78, step:0.01)
            }
        }
        if !model.motion { MotionNote(model: model) }
        Hint(icon: "lock.shield", text: model.l("Для эффектов нужна текущая позиция курсора. Траектория не сохраняется. YSKlanet не перемещает указатель.",
                                              "Effects use the current pointer position. YSKlanet never moves the pointer or stores its path."))
    }

    private func symbol(_ mode: Pointer) -> String {
        switch mode {
        case .off: "cursorarrow"
        case .comet: "sparkle"
        case .sparkles: "sparkles"
        case .ring: "circle.dotted"
        case .silk: "wind"
        case .frost: "snowflake"
        case .prism: "rainbow"
        case .orbit: "atom"
        case .laser: "scope"
        case .bubbles: "bubbles.and.sparkles"
        case .braid:"wave.3.right"
        case .nib:"paintbrush.pointed"
        case .signal:"waveform"
        case .satellites:"sparkle.magnifyingglass"
        case .ember:"flame"
        }
    }
}

private struct TrialField: NSViewRepresentable {
    let prefs: Preferences
    let theme: Theme
    let pulse: Int
    let showLocalTrail: Bool
    func makeNSView(context: Context) -> PreviewField {
        let view = PreviewField(frame: .zero)
        view.lastPulse = pulse
        return view
    }
    func updateNSView(_ view: PreviewField, context: Context) {
        view.prefs = prefs
        view.theme = theme
        view.showLocalTrail = showLocalTrail
        if pulse != view.lastPulse {
            view.lastPulse = pulse
            view.field.burst(point: CGPoint(x: view.bounds.midX, y: view.bounds.midY + 28),
                             theme: theme, prefs: prefs)
        }
    }
}

private final class PreviewField: NSView {
    let field = ParticleField(frame: .zero)
    var prefs = Preferences()
    var theme = Theme.newyear
    var lastPulse = 0
    var showLocalTrail = false
    private var tracking: NSTrackingArea?
    override init(frame: NSRect) {
        super.init(frame: frame)
        field.frame = bounds
        field.autoresizingMask = [.width, .height]
        addSubview(field)
    }
    required init?(coder: NSCoder) { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeInActiveApp],
                                  owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
    }
    override func mouseExited(with event: NSEvent) { field.clearPointer() }
    override func mouseMoved(with event: NSEvent) {
        guard showLocalTrail else { return }
        var preview = prefs
        if !prefs.needsPointer { preview.pointer = .comet }
        field.trail(point: convert(event.locationInWindow, from: nil), prefs: preview, theme: theme, time: event.timestamp)
    }
}
