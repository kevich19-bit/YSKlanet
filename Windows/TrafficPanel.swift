import SwiftUI
import AppKit

#if !CONTROL_TESTS && !CONTROL_PREVIEWS
private actor TrafficReader {
    static let shared = TrafficReader()
    func collect(_ pids: [Int32]) -> [Int32: TrafficCounts] {
        guard !Task.isCancelled, !pids.isEmpty else {return [:]}
        let interfaces = planetBeginLinks()
        defer {planetEndLinks(interfaces)}
        var readings = [Int32: TrafficCounts]()
        for pid in pids.prefix(TrafficSnapshot.maxApps) {
            guard !Task.isCancelled else {return [:]}
            var value = YSKConnectionCounts()
            guard planetConnectionCounts(pid, interfaces, &value) == 1 else {continue}
            var names = [value.links.first, value.links.second].compactMap {bytes -> String? in
                let name = withUnsafeBytes(of:bytes) {String(decoding:$0.prefix(while:{$0 != 0}), as:UTF8.self)}
                return name.isEmpty ? nil : name
            }.sorted()
            if value.links.more != 0 {names.append("…")}
            if value.links.unknown != 0 {names.append("—")}
            readings[pid] = TrafficCounts(tcp4:Int(value.tcp4), tcp6:Int(value.tcp6),
                                          udp4:Int(value.udp4), udp6:Int(value.udp6),
                                          links:names, partial:value.partial != 0)
        }
        return readings
    }

    @MainActor static func sample() async -> TrafficSnapshot? {
        guard !Task.isCancelled, NSApp.isActive else {return nil}
        let apps = LocalApplication.choices()
        let eligible = apps.prefix(TrafficSnapshot.maxApps).filter {$0.launched != nil && $0.available}
        let readings = await shared.collect(eligible.map(\.id))
        guard !Task.isCancelled, NSApp.isActive else {return nil}
        let valid = Set(eligible.filter(\.available).map(\.id))
        return TrafficSnapshot(roster:apps.map {($0.id, $0.label)}, readings:readings.filter {valid.contains($0.key)})
    }
}
#endif

extension TrafficMonitor {
    func show() {
        #if !CONTROL_TESTS && !CONTROL_PREVIEWS
        start(sample:TrafficReader.sample)
        #endif
    }
}

struct TrafficPanel: View {
    let desk: ConsoleModel
    @State private var expanded = false
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    private var monitor: TrafficMonitor {desk.traffic}

    var body: some View {
        DeskSection(title:l("Сеть по приложениям","Network by app")) {
            DeskRow(title:l("Подключённые сокеты TCP и UDP","Connected TCP and UDP sockets"),
                    subtitle:monitor.live
                        ? l("Обновление каждые 3 с, пока окно активно.","Refreshes every 3 s while the window is active.")
                        : l("Основные процессы открытых приложений. Без записи истории.",
                            "Main processes of open apps. No history is kept.")) {
                Button(monitor.live ? l("Стоп","Stop") : l("Показать","Show")) {
                    if monitor.live {monitor.stop()}
                    else {
                        expanded = false
                        desk.request(.network)
                    }
                }.buttonStyle(DeskAction(main:monitor.live))
            }
            if monitor.live {
                DeskDivider()
                if let snapshot = monitor.snapshot {table(snapshot)}
                else {DeskFootnote(value:l("Проверяем подключения…","Checking sockets…")).padding(.vertical,10)}
            }
        }.onDisappear {monitor.stop()}
    }

    @ViewBuilder private func table(_ snapshot:TrafficSnapshot) -> some View {
        let limit = 5
        let rows = expanded ? snapshot.rows : Array(snapshot.rows.prefix(limit))
        HStack(spacing:8) {
            Text(snapshot.measured, format:.dateTime.hour().minute().second()).font(.figures(12))
            Text(l("Проверено","Checked")+" \(snapshot.complete)")
            if snapshot.limited > 0 {
                Text(l("Есть ограничения","Limited")+" \(snapshot.limited)").foregroundStyle(Color.ember)
            }
            if snapshot.skipped > 0 {Text(l("Вне лимита","Over limit")+" \(snapshot.skipped)")}
        }.font(.planet(12)).foregroundStyle(Color.steel).padding(.vertical,9)
        if rows.isEmpty {
            DeskFootnote(value:snapshot.complete > 0
                ? l("В доступных данных подключений нет.","No connected sockets in available data.")
                : l("Нет доступных данных приложений.","No app data available."))
        } else {
            Grid(alignment:.leading, horizontalSpacing:8, verticalSpacing:8) {
                GridRow {
                    Text(l("Приложение","App"))
                    Text(l("Интерфейс","Interface"))
                    ForEach(["TCP v4","TCP v6","UDP v4","UDP v6"],id:\.self) {key in
                        Text(key).frame(width:51,alignment:.trailing)
                    }
                }.font(.planet(11.5,625)).foregroundStyle(Color.steel)
                ForEach(rows) {row in
                    let c = row.counts
                    GridRow {
                        Text(row.title).font(.planet(12.5,600))
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading)
                            .help(row.label + " · PID \(row.id)")
                        Text(row.interfaces).lineLimit(1).frame(width:112,alignment:.leading).help(row.interfaces)
                        number(c.tcp4)
                        number(c.tcp6)
                        number(c.udp4)
                        number(c.udp6)
                    }.font(.figures(12)).accessibilityElement(children:.ignore)
                        .accessibilityLabel(row.spoken(desk.ru))
                }
            }.padding(.vertical,5)
            if snapshot.rows.count > limit {
                Button(expanded ? l("Свернуть","Show fewer") : l("Показать все","Show all")+" · \(snapshot.rows.count)") {
                    expanded.toggle()
                }.buttonStyle(DeskAction()).padding(.top,7)
            }
        }
        if snapshot.limited > 0 {
            DeskFootnote(value:l("Часть данных недоступна. Звёздочка означает неполный подсчёт.",
                                "Some readings are unavailable. An asterisk marks a partial count."),warn:true).padding(.top,6)
        }
        DeskFootnote(value:l("Учтены и локальные подключения. Дочерние процессы не входят в подсчёт. Интерфейс определён по локальному адресу, прочерк означает, что он неизвестен. Скорость по приложениям недоступна.",
                             "Includes local connections. Excludes child processes. Interface matches the local address. A dash means unknown. Per-app speed is unavailable."))
            .padding(.vertical,9)
    }

    private func number(_ count:Int) -> some View {
        Text(String(count)).foregroundStyle(count > 0 ? Color.white : Color.steel)
            .frame(width:51,alignment:.trailing)
    }
}
