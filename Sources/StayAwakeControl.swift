import SwiftUI

struct StayAwakeControl: View {
    let model: EdgeModel
    var compact = false
    @State private var choosingTime = false
    @State private var hour = 0
    @State private var minute = 0

    private func l(_ ru: String, _ en: String) -> String { model.l(ru, en) }

    private var target: Date? {
        StayAwakeSession.nextTime(hour: hour, minute: minute, after: model.date)
    }

    private func day(_ date: Date) -> String {
        Calendar.current.isDate(model.date, inSameDayAs: date) ? l("Сегодня", "Today") : l("Завтра", "Tomorrow")
    }

    private var detail: String {
        if model.awakeIssue == .stopFailed { return l("Не удалось отключить", "Couldn’t stop") }
        if model.awakeBatteryWarning { return l("На батарее · без срока", "On battery · no limit") }
        if choosingTime && !model.isAwake {
            return target == nil ? l("Выберите другое время", "Choose another time")
                                 : l("Когда разрешить сон", "When to allow sleep")
        }
        if model.awakeIssue == .startFailed { return l("macOS отклонила запрос", "macOS declined this request") }
        if model.awakeIssue == .invalidTime { return l("Укажите время ещё раз", "Choose the time again") }
        switch model.awakeMode {
        case .indefinite: return l("До отмены или выхода", "Until stopped or app quits")
        case .minutes: return l("Осталось ", "Remaining ") + model.awakeRemaining
        case .until(let date): return day(date) + " " + model.awakeRemaining
        case nil: return l("Только при бездействии", "Only when idle")
        }
    }

    var body: some View {
        let warning = model.awakeBatteryWarning || model.awakeFailed
        let color = warning ? Color.solar : model.skin.accent
        VStack(spacing: 8) {
            HStack(spacing: compact ? 8 : 12) {
                Image(systemName: warning ? "exclamationmark.triangle.fill" :
                        (model.isAwake ? "cup.and.saucer.fill" : "cup.and.saucer"))
                    .frame(width: compact ? 19 : 22).font(.system(size: 16)).foregroundStyle(color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l("Не давать Mac уснуть", "Keep Mac awake")).font(.planet(compact ? 13 : 13.5, 650))
                    Text(detail).font(.planet(12, 500)).monospacedDigit()
                        .foregroundStyle(warning ? color : model.skin.muted)
                }
                .lineLimit(1).minimumScaleFactor(0.90)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if model.isAwake {
                    Button(l("Разрешить сон", "Allow sleep")) { model.stopAwake() }
                        .buttonStyle(EdgeButton(tint: color))
                } else if choosingTime {
                    Button(l("Отмена", "Cancel")) { choosingTime = false }.buttonStyle(EdgeButton())
                } else {
                    durationMenu
                }
            }.frame(minHeight: 34)
            if choosingTime && !model.isAwake { timePicker }
        }
        .padding(.horizontal, compact ? 12 : 5).padding(.vertical, compact ? 9 : 12)
        .onChange(of: model.isAwake) { _, active in if active { choosingTime = false } }
    }

    private var durationMenu: some View {
        Menu(l("Время", "Duration")) {
            ForEach(StayAwakeSession.presets, id: \.self) { minutes in
                Button("\(minutes) " + l("мин", "min")) { model.setAwake(minutes: minutes) }
            }
            Divider()
            Button(l("До указанного времени…", "Until a specific time…")) {
                let initial = Date().addingTimeInterval(3600)
                hour = Calendar.current.component(.hour, from: initial)
                minute = Calendar.current.component(.minute, from: initial)
                choosingTime = true
            }
            Button(l("∞  До отмены или выхода", "∞  Until stopped or app quits")) { model.setAwake(.indefinite) }
        }
        .fixedSize()
        .accessibilityLabel(l("Сколько не давать Mac уснуть", "How long to keep Mac awake"))
    }

    private var timePicker: some View {
        let date = target
        return HStack(spacing: 5) {
            Text(date.map(day) ?? "—").font(.planet(12.5, 600)).lineLimit(1)
            Spacer(minLength: 0)
            field(l("Часы", "Hour"), value: $hour, count: 24)
            Text(":").font(.figures(13, 600))
            field(l("Минуты", "Minute"), value: $minute, count: 60)
            Spacer(minLength: 0)
            Button(l("Включить", "Start")) {
                if let date { model.setAwake(.until(date)) }
                choosingTime = false
            }.buttonStyle(EdgeButton(tint: model.skin.accent)).disabled(date == nil)
        }
    }

    private func field(_ label: String, value: Binding<Int>, count: Int) -> some View {
        Picker(label, selection: value) {
            ForEach(0..<count, id: \.self) { number in
                Text(String(format: "%02d", number)).tag(number)
            }
        }.labelsHidden().accessibilityLabel(label).frame(width: 56)
    }
}
