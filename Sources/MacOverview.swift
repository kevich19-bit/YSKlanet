import SwiftUI

private enum OverviewTopic:CaseIterable {
    case network, disk, battery, cooling
    var symbol:String {
        switch self {
        case .network:"network"
        case .disk:"internaldrive"
        case .battery:"battery.75percent"
        case .cooling:"fanblades"
        }
    }
    func label(_ ru:Bool)->String {
        switch self {
        case .network:ru ? "Сеть":"Network"
        case .disk:ru ? "Диск":"Storage"
        case .battery:ru ? "Батарея":"Battery"
        case .cooling:ru ? "Охлаждение":"Cooling"
        }
    }
}

struct MacOverview:View {
    let model:EdgeModel
    var close:(()->Void)?
    @State private var topic:OverviewTopic?
    private var compact:Bool {close != nil}
    private var skin:StudioSkin {model.skin}
    private var store:OverviewStore {model.overview}
    private var hidden:Bool {model.prefs.hideIslandContent || !model.canUsePersonalUI}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var rule:some View {Color.line.frame(height:1)}
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            if let topic,model.prefs.metrics {
                if model.awakeBatteryWarning {StayAwakeControl(model:model,compact:true);rule}
                HStack(spacing:8) {
                    Button {self.topic=nil} label:{
                        Label(l("Назад","Back"),systemImage:"chevron.left").font(.planet(13,650))
                            .foregroundStyle(skin.accent).frame(minHeight:32).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Spacer()
                    Text(topic.label(model.ru)).font(.planet(16,725))
                }.padding(.bottom,5)
                rule
                if hidden && topic != .battery {
                    note(l("Личные данные скрыты. Выбор папки и переход к помощнику доступны через «Показывать данные» в мини-панели.",
                           "Personal data is hidden. Use Show personal content in the mini panel to enable the folder picker and companion link."))
                }
                switch topic {
                case .network:network
                case .disk:disk
                case .battery:battery
                case .cooling:cooling
                }
            } else {
                if compact {
                    HStack {
                        Text(model.greeting).font(.planet(20,725))
                        Spacer()
                        Text(model.homeDate).font(.planet(12.5,550)).foregroundStyle(skin.muted).lineLimit(1)
                    }.padding(.horizontal,3).padding(.bottom,13)
                }
                VStack(spacing:0) {
                    rule
                    HStack(spacing:8) {
                        Text(l("Звук","Sound")).font(.planet(13,650))
                        Spacer()
                        Button {close?();model.openTool(.audio)} label:{
                            HStack(spacing:5) {
                                Text(hidden ? l("Выход","Output"):(model.work.audio.routes.playing?.name ?? l("Устройства","Devices")))
                                    .lineLimit(1).truncationMode(.middle)
                                Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
                            }.font(.planet(12.5,550)).foregroundStyle(skin.muted).frame(minHeight:26).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }.padding(.horizontal,12).padding(.top,5)
                    OverviewVolume(model:model).padding(.horizontal,10).padding(.bottom,2)
                    rule
                    StayAwakeControl(model:model,compact:true)
                    rule
                }.background(skin.surface.opacity(0.52))
                if model.prefs.metrics {
                    HStack(spacing:6) {
                        Text(l("Сейчас","Now")).font(.planet(15.5,700))
                        Spacer()
                        Button {close?();model.follow(.monitor)} label:{
                            HStack(spacing:6) {
                                Text(l("Мониторинг","Mac stats"))
                                Image(systemName:"arrow.up.right").font(.system(size:11,weight:.bold))
                            }.font(.planet(12.5,650)).foregroundStyle(skin.accent)
                                .frame(height:30).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }.padding(.horizontal,3).padding(.top,9).padding(.bottom,3)
                    rule
                    ForEach(OverviewTopic.allCases,id:\.self) {item in
                        Button {topic=item} label:{
                            HStack(spacing:8) {
                                Image(systemName:item.symbol).font(.system(size:15)).frame(width:22).foregroundStyle(skin.muted)
                                Text(item.label(model.ru)).font(.planet(13,625)).fixedSize()
                                Spacer(minLength:0)
                                Text(value(item)).font(.planet(12.5,550)).monospacedDigit()
                                    .foregroundStyle(skin.muted).lineLimit(1).minimumScaleFactor(0.85)
                                Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold)).foregroundStyle(skin.muted)
                            }.padding(.horizontal,6).frame(minHeight:42).contentShape(Rectangle())
                        }.buttonStyle(QuickPress())
                        rule
                    }
                    HStack(spacing:0) {
                        reading("CPU",model.meter.cpu)
                        Divider().frame(height:15)
                        reading("GPU",model.work.devices.gpu)
                        Divider().frame(height:15)
                        reading(l("Память","Memory"),model.meter.memory)
                    }.padding(.top,15)
                } else {
                    note(l("Измерения отключены. Звук и режим сна доступны.","Monitoring is off. Sound and sleep controls are available."))
                    action(l("Включить мониторинг","Enable monitoring")) {model.prefs.metrics=true}
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
            .onChange(of:model.prefs.metrics) {_,enabled in if !enabled {topic=nil;store.reset()}}
            .onChange(of:hidden) {_,value in if value {store.clearFolder()}}
            .onAppear {
                #if !EDGE_PREVIEWS
                if compact && store.revealFolder && !hidden {topic = .disk;store.revealFolder=false}
                if model.prefs.metrics && model.canUsePersonalUI {
                    store.update(active:true,now:ProcessInfo.processInfo.systemUptime,privateMode:hidden)
                }
                #endif
            }
    }
    private func value(_ item:OverviewTopic)->String {
        switch item {
        case .network:model.networkSummary
        case .disk:model.usedSpace
        case .battery:model.compactPower
        case .cooling:model.heatLabel
        }
    }
    private func reading(_ name:String,_ value:Double?)->some View {
        HStack(spacing:5) {
            Text(name).font(.planet(12,550)).foregroundStyle(skin.muted)
            Text(MeterReading.percent(value)).font(.figures(12.5,575))
        }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }
    private func line(_ name:String,_ value:String?,warning:Bool=false)->some View {
        VStack(spacing:0) {
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text(name).font(.planet(12.5,525)).foregroundStyle(skin.muted).lineLimit(2)
                Spacer(minLength:0)
                Text(value ?? "—").font(.planet(12.5,625)).monospacedDigit().foregroundStyle(warning ? skin.accent:Color.white)
                    .multilineTextAlignment(.trailing).lineLimit(2).truncationMode(.middle)
            }.padding(.horizontal,4).frame(minHeight:32).accessibilityElement(children:.combine)
            rule
        }
    }
    private func note(_ text:String)->some View {
        Text(text).font(.planet(12.5,500)).foregroundStyle(skin.muted).lineSpacing(2)
            .fixedSize(horizontal:false,vertical:true).padding(.horizontal,4).padding(.vertical,9)
    }
    private func action(_ name:String,_ handler:@escaping ()->Void)->some View {
        Button(action:handler) {
            Text(name).font(.planet(13,650)).foregroundStyle(skin.accent)
                .padding(.horizontal,4).frame(minHeight:34).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var network:some View {
        let d=model.work.devices
        line(l("Приём и отдача","Down and up"),model.networkSummary)
        ForEach(d.links.rows) {port in
            line(port.id,"↓ "+model.linkSpeed(port.incoming)+"   ↑ "+model.linkSpeed(port.outgoing))
        }
        note(l("Сумма по интерфейсам enN. VPN не суммируется повторно. Первый замер задаёт точку отсчёта.",
               "Totals across enN interfaces. VPN is not added twice. The first reading sets the baseline."))
        if !hidden {
            helper
            note(l("В сводке помощника нажмите «Показать». Там видны соединения TCP и UDP по программам и локальные интерфейсы.",
                   "In the companion summary, choose Show for app TCP and UDP connections and local interfaces."))
        }
    }
    @ViewBuilder private var helper:some View {
        action(l("Открыть YSKlanet Windows ↗","Open YSKlanet Windows ↗")) {
            guard !hidden else {return}
            close?()
            model.openArrangement()
        }
        if model.work.launchError {
            note(l("Не найден проверенный помощник этой версии.","The matching verified companion is unavailable."))
        }
    }
    private func temperature(_ value:Double?)->String? {
        value.map{String(format:"%.1f °C",locale:model.interfaceLocale,$0)}
    }
    private var grade:String? {
        switch store.vitals.batteryCondition {
        case "Good":l("Хорошее","Good")
        case "Fair":l("Удовлетворительное","Fair")
        case "Poor":l("Плохое","Poor")
        case "Check Battery":l("Проверьте батарею","Check battery")
        case "Permanent Battery Failure":l("Неисправность","Battery failure")
        default:nil
        }
    }
    @ViewBuilder private var battery:some View {
        let data=store.vitals
        line(l("Заряд","Charge"),model.meter.battery.map{"\($0)%"})
        line(l("Питание","Power"),model.powerDescription)
        line(l("Состояние","Condition"),grade)
        line(l("Полная / проектная","Full / design capacity"),data.batteryHealthPercent.map{"≈ \($0)%"})
        line(l("Полных циклов","Full cycles"),data.batteryCycles.map(String.init))
        line(l("Температура батареи","Battery temperature"),temperature(data.batteryTemperatureC))
        if let full=data.batteryFullMAh,let design=data.batteryDesignMAh {
            line(l("Ёмкости, мА·ч","Capacities, mAh"),"\(full) / \(design)")
            note(l("Доля вычислена из показаний контроллера и может меняться. Максимальную ёмкость по оценке macOS смотрите в «Системных настройках» → «Аккумулятор» → «Состояние аккумулятора».",
                   "This ratio uses live controller readings and may vary. For the macOS maximum capacity estimate, open System Settings → Battery → Battery Health."))
        }
        note(l("Оценку времени даёт macOS. При смене нагрузки она может меняться или временно пропадать.",
               "macOS provides the estimate. It can change or disappear temporarily as demand changes."))
    }
    @ViewBuilder private var cooling:some View {
        line(l("Нагрев Mac","Thermal state"),model.heatLabel)
        line(l("Mac работал без сна","Mac awake time"),model.overviewClock)
        line(l("Энергосбережение","Low Power Mode"),model.lowPower ? l("Вкл.","On"):l("Выкл.","Off"))
        if !hidden {
            helper
            note(l("Откройте «Сводку» и нажмите «10 минут» у вентиляторов. Управление оборотами остаётся у macOS.",
                   "Open Summary and select 10 minutes under Fans. macOS controls fan speed."))
        }
    }
    @ViewBuilder private var disk:some View {
        let data=store.vitals
        if let name=data.diskModel,!hidden {line(l("Накопитель","Drive"),name)}
        line(l("Занято","Used"),data.diskUsedBytes.map(model.storageBytes))
        line(l("Свободно","Available"),data.diskAvailableBytes.map(model.storageBytes))
        if let used=data.diskUsedBytes,let total=data.diskTotalBytes,total>0 {
            ProgressView(value:Double(used)/Double(total)).tint(skin.accent)
                .accessibilityLabel(l("Заполнение диска","Disk utilization")).padding(.vertical,7)
        }
        HStack {
            if store.checking {ProgressView().controlSize(.small);Text(l("Чтение SMART…","Reading SMART…"))}
            else {action(l("Проверить SMART","Check SMART")) {store.read(smart:true)}}
            Spacer()
            if let stamp=store.driveDate {Text(stamp,style:.time).font(.figures(12)).foregroundStyle(skin.muted)}
        }.frame(minHeight:34)
        if let sample=store.drive {
            if let health=sample.diskHealth {
                let warning=health=="Critical warning"
                line("SMART",warning ? l("Критическое предупреждение","Critical warning"):l("Нет предупреждений","No warnings"),warning:warning)
            } else {note(l("Накопитель или macOS не предоставили статус SMART.","The drive or macOS did not provide SMART status."))}
            line(l("Температура диска","Drive temperature"),temperature(sample.diskTemperatureC))
            line(l("Часы работы диска","Power-on hours"),sample.diskPowerOnHours.map(String.init))
            line(l("Включения диска","Power cycles"),sample.diskPowerCycles.map(String.init))
        }
        if !hidden {
            if let sample=store.drive,sample.diskHealth == nil || sample.diskPowerOnHours == nil || sample.diskTemperatureC == nil || sample.diskPowerCycles == nil {
                note(l("Дополнительное чтение SSD доступно в YSKlanet Windows → «Сводка» → «Проверить SMART».",
                       "For a separate SSD reading, open YSKlanet Windows → Summary → Check SMART."))
                helper
            }
            folder
        } else if store.drive?.diskHealth == nil && store.drive != nil {
            note(l("Для отдельной проверки откройте YSKlanet Windows → «Сводка» → «Проверить SMART».",
                   "For a separate check, open YSKlanet Windows → Summary → Check SMART."))
        }
    }
    @ViewBuilder private var folder:some View {
        rule
        if store.scanning {
            HStack {ProgressView().controlSize(.small);Text(l("Считаем размеры…","Adding sizes…"));Spacer()
                action(l("Отмена","Cancel")) {store.clearFolder()}}
        } else {
            HStack {
                action(l("Что занимает место в папке…","Find large items in a folder…")) {
                    close?()
                    model.pickSpaceFolder(reopen:compact)
                }
                Spacer(minLength:0)
                if store.inventory != nil || store.failed {action(l("Скрыть","Clear")) {store.clearFolder()}}
            }
        }
        if let report=store.inventory {
            if report.partial {note(l("Показана только часть папки.","Only part of this folder was counted."))}
            if report.rows.isEmpty {note(l("Нет доступных файлов ненулевого размера.","No readable, non-empty files."))}
            ForEach(report.rows) {row in line(row.name,model.storageBytes(row.bytes))}
            note(l("Файлов","Files")+" \(report.files) · "+l("Пропущено","Skipped")+" \(report.ignored) · "+l("Размеры логические. Результат исчезнет через 5 минут.","Logical sizes. Clears after 5 minutes."))
        } else if store.failed {
            note(l("Не удалось прочитать папку. Выберите локальную папку без ссылок.","Could not inspect this folder. Choose a local folder without links."))
        } else if !store.scanning {
            note(l("До восьми крупных объектов. Учитываются размеры файлов без чтения содержимого.","Up to eight largest items. Only file lengths are read."))
        }
    }
}
