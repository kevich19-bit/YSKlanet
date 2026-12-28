import SwiftUI
import Foundation

/// Monotonic deltas only. A reset, wrap, gap or missing interface starts a new baseline.
struct SessionLinks:Sendable {
    struct Line:Identifiable,Sendable {
        let id:String
        var incoming:Double
        var outgoing:Double
    }
    private(set) var rows=[Line]()
    private(set) var down=0.0
    private(set) var up=0.0
    private(set) var peak=0.0
    private(set) var seconds=0.0
    mutating func append(_ current:LinkTotals,prior:LinkTotals?,interval:Double) {
        rows=[]
        guard let prior,interval.isFinite,(0.2...30).contains(interval) else {return}
        let valid=current.deltas(since:prior)
        guard !valid.isEmpty else {return}
        seconds+=interval
        var speed=0.0
        for key in valid.keys.sorted() {
            guard let item=valid[key] else {continue}
            let receive=Double(item.received), send=Double(item.sent)
            down+=receive;up+=send
            speed+=(receive+send)/interval
            rows.append(Line(id:key,incoming:receive/interval,outgoing:send/interval))
        }
        peak=max(peak,speed)
    }
}

extension EdgeModel {
    var heatLabel:String {
        switch thermal {
        case .nominal:l("Норма","Nominal")
        case .fair:l("Умеренный","Fair")
        case .serious:l("Высокий","Serious")
        case .critical:l("Критический","Critical")
        @unknown default:l("Нет оценки","Unavailable")
        }
    }
    var powerDescription:String {
        guard meter.battery != nil else {return l("Нет данных о батарее","No battery reading")}
        if let m=meter.estimateMinutes {
            let time=String(format:"%d:%02d",m/60,m%60)
            return meter.charging ? l("До полной зарядки ≈ ","Full in about ")+time :
                l("От батареи, осталось ≈ ","Battery, about ")+time+l(""," remaining")
        }
        if meter.charging {return l("Заряжается","Charging")}
        return meter.pluggedIn ? l("От сети","Connected to power"):l("От батареи","On battery")
    }
}

struct SystemHealth:View {
    let model:EdgeModel
    @State private var details=false
    private var devices:PeripheralDesk {model.work.devices}
    private var link:SessionLinks {devices.links}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private func bytes(_ amount:Double)->String {
        guard amount.isFinite,amount>=0 else {return "—"}
        return StudioFile.byteString(Int64(min(amount,1e16)))
    }
    private func speed(_ amount:Double)->String {bytes(amount)+l("/с","/s")}
    var body:some View {
        Block {
            MemoryPanel(model:model)
            if devices.graphics.rendering != nil || devices.graphics.tiling != nil {
                SettingRow(icon:"cpu",title:l("Рендеринг и тайлинг","Renderer and tiler"),
                           detail:l("Счётчики нагрузки GPU, доступные в macOS","Available GPU counters from macOS")) {
                    Text(MeterReading.percent(devices.graphics.rendering)+" / "+MeterReading.percent(devices.graphics.tiling))
                        .font(.figures(13,575))
                }
                Rule()
            }
            Button {details.toggle()} label:{
                HStack(spacing:12) {
                    Image(systemName:"arrow.left.arrow.right").frame(width:22).foregroundStyle(model.skin.accent)
                    Text(l("Трафик за сеанс","Session traffic")).font(.planet(13,650))
                    Spacer(minLength:9)
                    Text(link.seconds>0 ? "↓ "+bytes(link.down)+"   ↑ "+bytes(link.up):"—").font(.figures(12.5))
                    Image(systemName:details ? "chevron.up":"chevron.down").font(.system(size:11))
                }.contentShape(Rectangle()).padding(.horizontal,15).padding(.vertical,14)
            }.buttonStyle(.plain)
            if details {
                Divider()
                ForEach(link.rows) {line in
                    HStack {
                        Text(line.id).font(.figures(13,650))
                        Spacer()
                        Text("↓ "+speed(line.incoming)+"    ↑ "+speed(line.outgoing)).font(.figures(12))
                    }.padding(.horizontal,15).padding(.top,10)
                }
                HStack {
                    Text(l("Пиковая скорость","Peak traffic"))
                    Spacer()
                    Text(link.seconds>0 ? speed(link.peak):"—").font(.figures(12))
                }.padding(.horizontal,15).padding(.top,10)
                Text(l("Только активные интерфейсы en. Сеанс длится, пока открыт мониторинг, список устройств или скорость в строке меню. Адреса и содержимое пакетов не читаются.",
                       "Active en interfaces only. Only while stats, devices or a menu bar rate is shown. No addresses or packet data are read."))
                    .font(.planet(12)).foregroundStyle(model.skin.muted).padding(.horizontal,15).padding(.vertical,11)
            }
        }
    }
}

struct ThermalControls:View {
    let model:EdgeModel
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var detail:String {
        if model.heatPolicy.resumeAt != nil {
            return l("Ждём 30 секунд устойчивой нормы перед возвратом эффектов.",
                     "Waiting for 30 seconds of normal readings before resuming effects.")
        }
        if model.thermalLimit {
            return l("Приостановлены эффекты и EDR. Интервал замеров увеличен до 15 с.",
                     "Effects and EDR are paused. Stats are limited to once every 15 s.")
        }
        return l("Оценка macOS. При высоком нагреве эффекты остановятся.",
                 "macOS assessment. Effects pause under serious pressure.")
    }
    var body:some View {
        Block {
            SettingRow(icon:"thermometer.medium",title:l("Нагрев Mac","Thermal pressure"),detail:detail) {
                Text(model.heatLabel).foregroundStyle(model.thermalLimit ? model.skin.accent:.white).font(.planet(14,650))
            }
            Rule()
            CheckRow(icon:"leaf.circle",title:l("Раньше снижать нагрузку","Pause effects earlier"),
                     detail:l("Пауза уже при умеренном нагреве. Таймеры и экспорт продолжаются.",
                              "Pause at fair pressure. Timers and exports continue."),
                     value:Binding(get:{model.earlyThermalPause},set:{model.preferEarlyPause($0)}))
            Rule()
            SettingRow(icon:"fan",title:l("Обороты вентиляторов","Fan speeds"),
                       detail:l("Раздел «Охлаждение» в YSKlanet Windows. Обороты задаёт macOS.",
                                "Open Cooling in YSKlanet Windows. macOS controls fan speeds.")){
                Button(l("Помощник…","Open helper…")) {model.openArrangement()}.buttonStyle(EdgeButton())
            }
            if model.work.launchError {
                Text(l("Выберите YSKlanet Windows из этой сборки.","Choose this build’s copy of YSKlanet Windows."))
                    .foregroundStyle(model.skin.accent).padding(.horizontal,15)
            }
            Rule()
            EconomyRow(model:model)
        }
    }
}
