import AppKit
import SwiftUI

enum StatusReadout:String,CaseIterable,Identifiable,Sendable {
    case cpu, memory, gpu, power, storage, download, upload, timer, activity
    var id:String {rawValue}
    static let maximum=2
    static func select(_ raw:[String]?)->[Self] {
        var seen=Set<Self>()
        return Array((raw ?? []).compactMap(Self.init(rawValue:)).filter{seen.insert($0).inserted}.prefix(maximum))
    }
    var metric:Bool {self != .timer && self != .activity}
    var samplesDevice:Bool {self == .gpu || self == .download || self == .upload}
    var tag:String {
        switch self {
        case .cpu:"CPU"
        case .memory:"RAM"
        case .gpu:"GPU"
        case .power:"BAT"
        case .storage:"SSD"
        case .download:"↓"
        case .upload:"↑"
        case .timer,.activity:""
        }
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .cpu:"CPU"
        case .memory:ru ? "Память":"Memory"
        case .gpu:"GPU"
        case .power:ru ? "Батарея":"Battery"
        case .storage:ru ? "Свободно":"Storage"
        case .download:ru ? "Приём":"Download"
        case .upload:ru ? "Отдача":"Upload"
        case .timer:ru ? "Отсчёт":"Timer"
        case .activity:ru ? "Задачи":"Tasks"
        }
    }
    static func speed(_ amount:Double)->String {
        guard amount>=0,amount.isFinite else {return "—"}
        if amount>=1e12 {return ">999G"}
        if amount<1e3 {return String(Int(amount))+"B"}
        let unit=amount>=1e9 ? "G":(amount>=1e6 ? "M":"K")
        let value=amount/(amount>=1e9 ? 1e9:(amount>=1e6 ? 1e6:1e3))
        return (value<10 ? String(format:"%.1f",value):String(Int(value)))+unit
    }
    @MainActor func display(_ model:EdgeModel)->String {
        let value:String
        switch self {
        case .cpu:value=MeterReading.percent(model.meter.cpu)
        case .memory:value=MeterReading.percent(model.meter.memory)
        case .gpu:value=MeterReading.percent(model.work.devices.gpu)
        case .power:value=model.meter.battery != nil ? model.meter.batteryText:"—"
        case .storage:
            value=model.meter.freeGB.map{n in
                guard n.isFinite,n>=0 else {return "—"}
                return n>=1e3 ? String(format:"%.1fT",min(n/1e3,999)):String(Int(n))+"G"
            } ?? "—"
        case .download,.upload:
            let list=model.work.devices.traffic
            value=list.count==2 ? Self.speed(list[self == .download ? 0:1])+"/s":"—"
        case .timer:return model.timer.phase == .ready ? "—":model.text
        case .activity:return model.activityBadge()
        }
        return tag+" "+value
    }
    @MainActor static func visible(_ model:EdgeModel)->[Self] {
        guard model.canUsePersonalUI else {return []}
        return model.mac.readouts.filter{($0 != .timer || model.timer.phase != .ready) && (model.prefs.metrics || !$0.metric) && !($0 == .activity && model.prefs.hideIslandContent)}
    }
    @MainActor static func title(_ model:EdgeModel)->String {
        guard model.canUsePersonalUI else {return ""}
        return visible(model).map{$0.display(model)}.joined(separator:"  ")
    }
}

extension MacDesk {
    var readouts:[StatusReadout] {StatusReadout.select(choices.readouts)}
    var needsMeter:Bool {readouts.contains{$0.metric}}
    var needsDevice:Bool {readouts.contains(where:\.samplesDevice)}
    func toggleReadout(_ item:StatusReadout) {
        var fields=readouts
        if let n=fields.firstIndex(of:item) {fields.remove(at:n)}
        else if fields.count<StatusReadout.maximum {fields.append(item)}
        else {return}
        choices.readouts=fields.map(\.rawValue)
    }
}

struct ReadoutRow:View {
    let model:EdgeModel
    var compact=false
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        let mac=model.mac
        let text=StatusReadout.title(model)
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:10) {
                Image(systemName:"menubar.rectangle").font(.system(size:15.5,weight:.medium))
                    .foregroundStyle(model.skin.accent).frame(width:22).accessibilityHidden(true)
                Text(l("Показатели в строке меню","Menu bar readings")).font(.planet(13.5,650))
                Spacer(minLength:4)
                HStack(spacing:5) {
                    Image(nsImage:planetTemplate(model.mark)).resizable().renderingMode(.template).scaledToFit().frame(width:19,height:19)
                    if !text.isEmpty {Text(text).font(.figures(11.5,600)).lineLimit(1)}
                }.foregroundStyle(Color.white).padding(.horizontal,9).frame(height:25)
                    .background(model.skin.rail,in:RoundedRectangle(cornerRadius:7))
                    .accessibilityLabel(l("Предпросмотр","Preview")+" "+text)
            }
            if !compact {
                Text(l("До двух значений рядом со значком. Скорость сети в байтах за секунду, место на диске в ГБ или ТБ. Снятие показателей продолжается при закрытом окне.",
                       "Show up to two readings by the icon. Network rates use bytes per second and storage uses GB or TB. Sampling continues with the window closed."))
                    .font(.planet(12)).foregroundStyle(model.skin.muted).fixedSize(horizontal:false,vertical:true)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:4),spacing:6) {
                ForEach(StatusReadout.allCases){item in
                    let selected=mac.readouts.contains(item)
                    Button {mac.toggleReadout(item)} label:{
                        HStack(spacing:5) {
                            Image(systemName:selected ? "checkmark.circle.fill":"circle")
                                .font(.system(size:13)).foregroundStyle(selected ? model.skin.accent:model.skin.muted)
                            Text(item.name(model.ru)).font(.planet(12.5,selected ? 675:525))
                                .lineLimit(1).minimumScaleFactor(0.90)
                            Spacer(minLength:0)
                        }.padding(.horizontal,9).frame(height:31)
                        .background(selected ? model.skin.accent.opacity(0.12):.white.opacity(0.04),in:RoundedRectangle(cornerRadius:7))
                        .contentShape(Rectangle())
                    }.buttonStyle(QuickPress())
                        .accessibilityAddTraits(selected ? .isSelected:[])
                        .disabled(!selected && (mac.readouts.count>=2 || (!model.prefs.metrics && item.metric)))
                }
            }
            if !model.prefs.metrics {
                Text(l("В разделе «Мониторинг» можно включить остальные показатели.","Enable monitoring to show the other readings."))
                    .font(.planet(12)).foregroundStyle(model.skin.muted)
            }
        }.padding(.horizontal,16).padding(.vertical,13)
    }
}
