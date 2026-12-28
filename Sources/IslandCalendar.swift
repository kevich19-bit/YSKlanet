import SwiftUI

struct IslandCalendar: View {
    let model: EdgeModel
    private var tone: Color { model.theme.accent }
    private var weekdays: [String] {
        model.prefs.language == .ru ? ["Пн","Вт","Ср","Чт","Пт","Сб","Вс"] : ["M","T","W","T","F","S","S"]
    }

    var body: some View {
        let grid = MonthGrid(today: model.date, offset: model.monthOffset)
        let marked=model.prefs.hideIslandContent ? Set<Int>():model.projects.book.marks(for:grid)
        HStack(spacing: 7) {
            VStack(spacing: 5) {
                Text(monthName(grid.start)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(String(grid.year)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                HStack(spacing: 5) {
                    IconControl(symbol: "chevron.left", label: model.l("Предыдущий месяц", "Previous month"), size: 23) {
                        model.monthOffset -= 1
                    }.disabled(model.monthOffset <= -120)
                    IconControl(symbol: "circle.fill", label: model.l("Сегодня", "Today"), tint: tone, size: 23) {
                        model.monthOffset = 0
                    }
                    IconControl(symbol: "chevron.right", label: model.l("Следующий месяц", "Next month"), size: 23) {
                        model.monthOffset += 1
                    }.disabled(model.monthOffset >= 120)
                }
            }.frame(width: 97)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(0..<7, id: \.self) { i in
                        Text(weekdays[i]).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tone).frame(maxWidth: .infinity).frame(height: 14)
                    }
                }
                ForEach(0..<6, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { col in
                            let d = grid.dayNumbers[row * 7 + col]
                            let today = grid.today == d
                            if d>0,let day=PlanDay(year:grid.year,month:grid.month,day:d) {
                                let busy=marked.contains(d)
                                Button {model.openAgenda(day)} label:{
                                    Text(String(d)).font(.figures(10,today || busy ? 725:525))
                                        .foregroundStyle(today ? Color.canvas:(busy ? tone:Color.white.opacity(col>4 ? 0.74:1)))
                                        .frame(width:18,height:14).background(today ? tone:.clear,in:Capsule())
                                        .frame(maxWidth:.infinity)
                                        .overlay(alignment:.trailing){
                                            if busy {Circle().fill(tone).frame(width:3,height:3).padding(.trailing,1)}
                                        }.contentShape(Rectangle())
                                }.buttonStyle(QuickPress())
                                    .accessibilityLabel(String(d)+" "+monthName(grid.start)+(busy ? model.l(", есть задачи",", tasks due"):""))
                                    .help(model.l("Задачи на день","Daily tasks"))
                            } else {Color.clear.frame(height:14).accessibilityHidden(true)}
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity).frame(height: 104)
        .background(tone.opacity(0.11), in: RoundedRectangle(cornerRadius: 16))
    }

    private func monthName(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: model.l("ru_RU", "en_US"))
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "LLLL"
        return formatter.string(from: date).capitalized
    }
}
