import SwiftUI

/// Shares foreground readings with the detailed pages, without starting either
/// sensor on presentation. Only sessions opened here are owned by this view.
struct DeskSummary: View {
    let desk: ConsoleModel
    @State private var ownsFan = false
    @State private var ownsNetwork = false
    private var fan: CoolingDesk {desk.cooling}
    private var network: TrafficMonitor {desk.traffic}
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}

    var body: some View {
        VStack(alignment:.leading, spacing:12) {
            fanSection
            DeskDivider()
            DriveReadout(desk:desk)
            DeskDivider()
            networkSection
            DeskDivider()
            DeskFootnote(value:l("Вентиляторы и сеть обновляются каждые 3 с. При уходе из окна опрос останавливается. SSD проверяется один раз.",
                                 "Fans and network refresh every 3 seconds. Leaving the window stops sampling. The SSD check runs once."))
        }.frame(maxWidth:.infinity,alignment:.leading)
            .onDisappear {
                desk.cancelStart();desk.drive.clear()
                if ownsFan {fan.stop()}
                if ownsNetwork {network.stop()}
            }
    }

    @ViewBuilder private var fanSection: some View {
        let running = fan.live || fan.reading
        HStack {
            Label(l("Вентиляторы","Fans"),systemImage:"fan").font(.planet(14.5,725))
            Spacer()
            if !running, ownsFan, let stamp=fan.date {Text(stamp,style:.time).font(.figures(12)).foregroundStyle(Color.steel)}
            if fan.live {
                Text(desk.remaining(fan.stopAt)).font(.figures(12)).foregroundStyle(Color.steel)
            }
            Button(running ? l("Стоп","Stop") : l("10 минут","10 minutes")) {
                if running {fan.stop(); ownsFan = false}
                else {ownsFan = true; desk.request(.fans)}
            }.buttonStyle(DeskAction(main:running))
        }
        if running || ownsFan {
            switch fan.record.last {
            case .report(let fans):
                HStack(spacing:18) {
                    ForEach(fans) {item in
                        let rpm = item.rpm.map(String.init) ?? "—"
                        HStack(alignment:.firstTextBaseline, spacing:6) {
                            Text("\(item.id+1) ·").font(.figures(13)).foregroundStyle(Color.steel)
                            Text(rpm).font(.figures(21,650))
                            Text(l("об/мин","rpm")).font(.planet(12)).foregroundStyle(Color.steel)
                        }.accessibilityElement(children:.ignore)
                            .accessibilityLabel(l("Вентилятор \(item.id+1), \(rpm) об/мин","Fan \(item.id+1), \(rpm) rpm"))
                    }
                }
            case .passive:
                DeskFootnote(value:l("Контроллер не обнаружил вентиляторов.","The controller reports no fans."))
            case .unavailable:
                DeskFootnote(value:l("Данные датчиков недоступны.","Sensor data unavailable."),warn:true)
            case .none:
                if running {DeskFootnote(value:l("Получаем показания…","Reading sensors…"))}
            }
        } else {
            DeskFootnote(value:l("Скорость вращения регулирует macOS.","macOS controls fan speed."))
        }
    }

    @ViewBuilder private var networkSection: some View {
        HStack {
            Label(l("Сеть по приложениям","Network by app"),systemImage:"network").font(.planet(14.5,725))
            Spacer()
            Button(network.live ? l("Стоп","Stop") : l("Показать","Show")) {
                if network.live {network.stop(); ownsNetwork = false}
                else {ownsNetwork = true; desk.request(.network)}
            }.buttonStyle(DeskAction(main:network.live))
        }
        if let snapshot = network.snapshot {
            if snapshot.rows.isEmpty {
                DeskFootnote(value:snapshot.complete > 0
                    ? l("В доступных данных подключений нет.","No connected sockets in available data.")
                    : l("Нет доступных данных приложений.","No app data available."))
            } else {
                HStack(spacing:6) {
                    Text(l("Приложение","App")).frame(maxWidth:.infinity,alignment:.leading)
                    Text(l("Интерфейс","Interface")).frame(width:108,alignment:.leading)
                    Text("TCP").frame(width:37,alignment:.trailing)
                    Text("UDP").frame(width:37,alignment:.trailing)
                }.font(.planet(11.5,625)).foregroundStyle(Color.steel).padding(.trailing,10)
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(snapshot.rows) {row in
                            HStack(spacing:6) {
                                Text(row.title).font(.planet(12.5,600)).truncationMode(.middle)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                Text(row.interfaces).frame(width:108,alignment:.leading)
                                Text(String(row.counts.tcp4 + row.counts.tcp6)).frame(width:37,alignment:.trailing)
                                Text(String(row.counts.udp4 + row.counts.udp6)).frame(width:37,alignment:.trailing)
                            }.font(.figures(12)).lineLimit(1).frame(height:23)
                                .help(row.spoken(desk.ru)).accessibilityElement(children:.ignore)
                                .accessibilityLabel(row.spoken(desk.ru))
                        }
                    }.padding(.trailing,10)
                }.scrollBounceBehavior(.basedOnSize).frame(height:CGFloat(min(5,snapshot.rows.count))*23)
            }
            if snapshot.limited + snapshot.skipped > 0 {
                DeskFootnote(value:l("Не все данные доступны. * Неполный замер.","Some data unavailable. * Partial reading."),warn:true)
            }
            DeskFootnote(value:l("Сокеты основных процессов, включая локальные. Прочерк в интерфейсе означает, что он неизвестен.",
                                 "Main-process sockets, including local ones. A dash means the interface is unknown."))
        } else {
            DeskFootnote(value:network.live ? l("Проверяем подключения…","Checking sockets…")
                : l("Количество подключённых сокетов и локальный интерфейс.",
                    "Connected socket counts and local interface."))
        }
    }
}
