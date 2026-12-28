import SwiftUI

struct FocusPage: View {
    @Bindable var model: EdgeModel
    var tone: Color { model.tone }
    var body: some View {
        VStack(spacing: 17) {
            Picker(model.l("Режим", "Mode"), selection: Binding(
                get: { model.timer.mode }, set: { model.resetTimer(mode: $0) })) {
                    Text(model.l("Таймер", "Timer")).tag(SessionTimer.Mode.countdown)
                    Text(model.l("Секундомер", "Stopwatch")).tag(SessionTimer.Mode.stopwatch)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 248)
                .disabled(model.timer.phase == .running || model.timer.phase == .paused)
            Text(model.text).font(.figures(62,675)).monospacedDigit()
                .contentTransition(.identity)
            HStack(spacing: 12) {
                Button { model.startTimer() } label: {
                    Label(model.playTitle, systemImage: model.timer.phase == .running ? "pause.fill" : "play.fill")
                        .frame(minWidth: 105)
                }.buttonStyle(EdgeButton(tint: tone, large: true))
                IconControl(symbol: "arrow.counterclockwise", label: model.l("Сбросить", "Reset"), size: 37) {
                    model.resetTimer()
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: 236)
        .background {
            Landscape(theme: model.theme)
            Color.black.opacity(0.52)
        }
        .overlay(alignment: .bottomLeading) {
            GeometryReader { proxy in
                Capsule().fill(tone).frame(width: proxy.size.width * model.timer.progress(model.seconds), height: 4)
            }.frame(height: 4).padding(.horizontal, 15)
        }
        .clipShape(RoundedRectangle(cornerRadius: 19))
        Block {
            if model.timer.mode == .countdown {
                SettingRow(icon: "clock", title: model.l("Длительность", "Duration")) {
                    HStack(spacing: 7) {
                        ForEach([5, 15, 25, 45], id: \.self) { minutes in
                            Button("\(minutes)") { model.resetTimer(minutes) }
                                .buttonStyle(EdgeButton(tint: model.prefs.focusMinutes == minutes ? tone : nil))
                        }
                        Stepper(value: Binding(get: { model.prefs.focusMinutes }, set: { model.resetTimer($0) }), in: 1...180) {
                            Text("\(model.prefs.focusMinutes) " + model.l("мин", "min")).monospacedDigit()
                                .frame(width: 62, alignment: .trailing)
                        }.controlSize(.small)
                    }
                }.disabled(model.timer.phase == .running || model.timer.phase == .paused)
                Rule()
            }
            CheckRow(icon: "bell", title: model.l("Сигнал при завершении", "Play a completion sound"),
                     value: $model.prefs.chime)
            Rule()
            CheckRow(icon:"clock.arrow.circlepath",title:model.l("Запоминать отсчёт","Save timer on quit"),
                     detail:model.l("После перезапуска таймер или секундомер останется на паузе. Продолжение засчитается выбранному проекту.",
                                    "Reopen your countdown or stopwatch paused. Resume it in the current project."),
                     value:$model.rememberTimer)
        }
        SectionLabel(text: model.l("Не засыпать", "Keep awake"))
        Block {
            StayAwakeControl(model: model)
        }
        Hint(text: model.l("Откладывает автоматический сон Mac. Дисплей может погаснуть. Явный переход в сон и закрытие крышки работают как обычно.",
                           "Delays automatic sleep. The display can dim or turn off. Sleep commands and closing the lid still work."))
    }
}

struct MonitorPage: View {
    @Bindable var model: EdgeModel
    var body: some View {
        Block {
            CheckRow(icon: "chart.xyaxis.line", title: model.l("Собирать показатели", "Sample system stats"),
                     detail: model.l("В памяти хранятся последние 60 замеров.", "The last 60 samples stay in memory."),
                     value: $model.prefs.metrics)
            Rule()
            ReadoutRow(model:model)
        }
        ThermalControls(model:model)
        if model.prefs.metrics {
            HStack(spacing: 13) {
                Graph(title: model.l("Процессор", "Processor"), symbol: "cpu", tint: model.tone,
                      value: MeterReading.percent(model.meter.cpu), samples: model.history.compactMap(\.cpu))
                Graph(title: model.l("Память", "Memory"), symbol: "memorychip", tint: model.theme.secondary,
                      value: MeterReading.percent(model.meter.memory), samples: model.history.compactMap(\.memory))
            }
            AdditionalMeters(model:model)
            SystemHealth(model:model)
            Button(model.l("Подключённые устройства","Connected devices")) {model.openTool(.devices)}.buttonStyle(EdgeButton())
            Block {
                SettingRow(icon: model.meter.pluggedIn ? "bolt.fill" : "battery.75percent",
                           title: model.l("Питание", "Power"),
                           detail:model.powerDescription) {
                    Text(model.meter.battery == nil ? "—" : model.meter.batteryText)
                        .font(.planet(20,725))
                }
                Rule()
                SettingRow(icon: "memorychip", title: model.l("Установлено памяти", "Physical memory")) {
                    Text("\(model.meter.totalGB) " + model.l("ГиБ", "GiB")).fontWeight(.semibold)
                }
                Rule()
                SettingRow(icon:"internaldrive",title:model.l("Свободно на диске","Available disk space"),
                           detail:model.l("Том с домашней папкой. Без просмотра файлов.","Home volume. No file scan.")) {
                    Text(model.meter.freeGB.map { String(format:"%.1f", $0) + model.l(" ГБ"," GB") } ?? "—")
                        .foregroundStyle((model.meter.freeGB ?? 100) < 15 ? model.skin.accent : .white).monospacedDigit()
                }
                Rule()
                SettingRow(icon: "leaf", title: model.l("Энергосбережение", "Low Power Mode")) {
                    Text(model.lowPower ? model.l("Вкл.", "On") : model.l("Выкл.", "Off")).foregroundStyle(model.skin.muted)
                }
            }
            Hint(text: model.l("CPU измеряется между двумя отсчётами. Память — оценка по активным, закреплённым и сжатым страницам. Она может отличаться от показаний macOS.",
                               "CPU needs two samples. Memory estimates active, wired and compressed pages. It may differ from Activity Monitor."))
        }
        Button {
            MacTool.monitor.open()
        } label: {
            Label(model.l("Открыть Мониторинг системы", "Open Activity Monitor"), systemImage: "arrow.up.forward.app")
        }.buttonStyle(EdgeButton(large: true))
    }
}

private struct Graph: View {
    @Environment(\.studioSkin) private var interfaceSkin
    let title: String
    let symbol: String
    let tint: Color
    let value: String
    let samples: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.planet(13,600)).foregroundStyle(tint)
            Text(value).monospacedDigit().font(.figures(35,675))
            Canvas { context, size in
                for i in 1...3 {
                    let y = size.height * Double(i)/4
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(grid, with: .color(.line), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                }
                guard let last = samples.last else { return }
                let values = samples.count > 1 ? samples : [last, last]
                var path = Path()
                for (i, sample) in values.enumerated() {
                    let point = CGPoint(x: size.width * Double(i) / Double(values.count - 1),
                                        y: (size.height - 4) * (1 - sample/100) + 2)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .linearGradient(Gradient(colors: [tint.opacity(0.5), tint.opacity(0.01)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }.frame(height: 97)
        }
        .padding(18).background(interfaceSkin.surface, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(Color.line))
    }
}

struct OptionsPage: View {
    @Bindable var model: EdgeModel
    @State private var showReset = false

    var body: some View {
        @Bindable var mac=model.mac
        SkinSelector(model:model)
        Block {
            CheckRow(icon:"menubar.rectangle",title:model.l("Панель в строке меню","Menu bar panel"),
                     detail:model.l("Щелчок по значку открывает избранное и инструменты. Правый клик всегда показывает обычное меню.",
                                    "Click the icon to open pinned tools. Right-click for the regular menu."),
                     value:$mac.choices.compact)
            Rule()
            ReadoutRow(model:model,compact:true)
            Rule()
            SettingRow(icon: "globe", title: model.l("Язык", "Language")) {
                LanguageSwitch(model:model)
            }
            Rule()
            SettingRow(icon:"textformat",title:model.l("Шрифт и знак","Type and mark"),
                       detail:ReadingStyle.shared.chosen.family+" · "+model.mark.name(model.ru)) {
                Button(model.l("Выбрать…","Choose…")){model.showIdentity()}.buttonStyle(EdgeButton())
            }
            Rule()
            SettingRow(icon:"hand.wave",title:model.l("Начало работы","Getting started")) {
                Button(model.l("Пройти ещё раз","Show again")){model.showWelcome()}.buttonStyle(EdgeButton())
            }
            Rule()
            SettingRow(icon:"rectangle.slash",title:model.l("Показ экрана","Screen sharing"),
                       detail:model.l("Скрывает только YSKlanet. Для возврата нажмите на щит в строке меню. Другие программы, включая YSKlanet Windows, останутся видны.",
                                      "Only YSKlanet is hidden. Use the menu bar shield to restore it. Other apps, including YSKlanet Windows, remain visible.")){
                Button(model.l("Скрыть  ⇧⌘D","Hide  ⇧⌘D")){model.requestPresentation()}.buttonStyle(EdgeButton())
            }
            Rule()
            SettingRow(icon: "display", title: model.l("Экран для оформления", "Decorated display"),
                       detail: model.displayName) {
                Picker("Display", selection: $model.prefs.screen) {
                    Text(model.l("Основной", "Primary")).tag(ScreenChoice.primary)
                    Text(model.l("Встроенный", "Built-in")).tag(ScreenChoice.builtIn)
                    Text(model.l("Внешний", "External")).tag(ScreenChoice.external)
                }.labelsHidden().pickerStyle(.menu).frame(width: 146)
            }
            Rule()
            CheckRow(icon: "macwindow", title: model.l("Открывать окно при запуске", "Show window at launch"),
                     detail: model.l("Окно можно открыть через значок в строке меню.",
                                     "Reopen the window from the icon in your menu bar."), value: $model.prefs.showWindow)
        }
        SectionLabel(text: model.l("Движение и энергия", "Motion and energy"))
        Block {
            CheckRow(icon: "figure.walk.motion", title: model.l("Уменьшить движение", "Reduce motion"),
                     detail: model.l("Отключить живые фоны, анимации и эффекты курсора.",
                                     "Stop live backgrounds, transitions and pointer effects."), value: $model.prefs.reduceMotion)
            Rule()
            CheckRow(icon:"globe",title:model.l("Поворот знака за курсором","Follow pointer with the mark"),
                     detail:model.l("В проектах и центре задач, пока окно активно. Знак замирает вместе с курсором.",
                                     "In Projects and Task center while this window is active. Stops when the pointer rests."),
                     value:$model.prefs.globeFollows)
            Rule()
            CheckRow(icon:"timer",title:model.l("Тишина во время таймера","Quiet timer"),
                     detail:model.l("Остановить анимации, пока идёт таймер или секундомер. При паузе вернуть их.",
                                     "Stop motion while a timer or stopwatch runs. Resume effects when paused."),
                     value:$model.prefs.silenceMotion)
            Rule()
            CheckRow(icon:"arrow.up.left.and.arrow.down.right",title:model.l("Эффекты в полноэкранном режиме","Full-screen effects"),
                     detail:model.l("Разрешить курсор и частицы поверх полноэкранных окон, если это поддерживает macOS.",
                                     "Allow pointer effects and particles over full-screen apps where macOS permits."),
                     value:$model.prefs.acrossFullScreen)
            Rule()
            CheckRow(icon: "leaf", title: model.l("Экономить заряд", "Conserve battery"),
                     detail: model.l("Останавливать эффекты в режиме энергосбережения macOS.",
                                     "Pause effects while macOS Low Power Mode is on."), value: $model.prefs.conserveEnergy)
        }
        SectionLabel(text: model.l("Конфиденциальность", "Privacy"))
        Block {
            SettingRow(icon: "lock.shield.fill", title: model.l("Локальная работа", "Local operation"),
                       detail: model.l("Без аккаунта, телеметрии и сетевых разрешений. На Mac хранятся проекты, заметки, сцены и ссылки на выбранные файлы. Сайты открывает браузер. Буфер обмена меняется при копировании.",
                                       "No accounts, telemetry or network permissions. Projects, notes, scenes and file references stay on this Mac. Websites open in your browser. The clipboard changes when you copy.")) {
                Text("MIT").font(.caption.weight(.bold)).foregroundStyle(model.tone)
            }
        }
        HStack {
            Button(model.l("Сбросить настройки…", "Reset settings…")) { showReset = true }
                .buttonStyle(EdgeButton())
            Spacer()
            Button(model.l("Завершить YSKlanet", "Quit YSKlanet")) { model.onQuit?() }.buttonStyle(EdgeButton())
        }
        .alert(model.l("Восстановить настройки?", "Restore defaults?"), isPresented: $showReset) {
            Button(model.l("Отмена", "Cancel"), role: .cancel) {}
            Button(model.l("Сбросить", "Reset"), role: .destructive) { model.reset() }
        } message: {
            Text(model.l("Таймер и режим бодрствования остановятся. Проекты и сохранённые сцены останутся.", "The timer and keep-awake session will stop. Projects and saved scenes stay available."))
        }
    }
}
