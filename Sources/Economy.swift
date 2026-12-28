import SwiftUI
import Observation
import Dispatch

/// The VM page estimate and pressure notifications are independent readings.
struct MemoryPages:Equatable,Sendable {
    let active:Double
    let wired:Double
    let compressed:Double
    let capacity:Double
    var share:Double {min(100,max(0,100*(active+wired+compressed)/capacity))}
    init?(active:UInt32,wired:UInt32,compressed:UInt32,pageSize:Int32,total:UInt64) {
        guard total>0,pageSize>0,pageSize<=1_048_576 else {return nil}
        let page=Double(pageSize)
        self.active=Double(active)*page
        self.wired=Double(wired)*page
        self.compressed=Double(compressed)*page
        self.capacity=Double(total)
    }
}

/// Local workload policy. No hardware commands, exact temperatures or
/// assumptions about fan speeds. Early pause is opt-in. Hysteresis keeps
/// effects off if successive fair/nominal transitions arrive close together.
struct ThermalPolicy:Equatable {
    let level:ProcessInfo.ThermalState
    let early:Bool
    let resumeAt:ContinuousClock.Instant?
    init(_ level:ProcessInfo.ThermalState = .nominal,early:Bool=false,resumeAt:ContinuousClock.Instant?=nil) {
        self.level=level;self.early=early;self.resumeAt=resumeAt
    }
    var limited:Bool {
        switch level {
        case .nominal:resumeAt != nil
        case .fair:early
        case .serious,.critical:true
        @unknown default:true
        }
    }
    func reading(_ value:ProcessInfo.ThermalState,early:Bool,at now:ContinuousClock.Instant)->Self {
        guard early && value == .nominal else {return Self(value,early:early)}
        if level != .nominal && limited && self.early {
            return Self(value,early:true,resumeAt:now.advanced(by:.seconds(30)))
        }
        if let resumeAt,now<resumeAt {return self}
        return Self(value,early:true)
    }
}

@Observable @MainActor
final class Economy {
    enum Signal:Equatable {
        case nominal,warning,critical
        init?(_ event:DispatchSource.MemoryPressureEvent) {
            if event.contains(.critical) {self = .critical}
            else if event.contains(.warning) {self = .warning}
            else if event.contains(.normal) {self = .nominal}
            else {return nil}
        }
        func title(_ ru:Bool)->String {
            switch self {
            case .nominal:ru ? "Норма":"Normal"
            case .warning:ru ? "Предупреждение":"Warning"
            case .critical:ru ? "Критический":"Critical"
            }
        }
    }
    static let periods=[15,30,60]
    private(set) var signal:Signal?
    private(set) var activeMinutes=0
    @ObservationIgnored private var until:ContinuousClock.Instant?
    @ObservationIgnored private var stream:(any DispatchSourceMemoryPressure)?
    @ObservationIgnored private var generation=UUID()
    @ObservationIgnored var changed:(()->Void)?
    var quiet:Bool {activeMinutes>0}
    var limitsEffects:Bool {quiet || signal == .critical}
    var observing:Bool {stream != nil}
    func observe(_ enabled:Bool) {
        guard enabled != observing else {return}
        generation=UUID()
        stream?.cancel();stream=nil;signal=nil
        guard enabled else {return}
        let epoch=generation
        let source=DispatchSource.makeMemoryPressureSource(eventMask:[.normal,.warning,.critical],queue:.main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self,epoch==self.generation,let event=self.stream?.data else {return}
                self.receive(event)
            }
        }
        stream=source
        source.activate()
    }
    func receive(_ event:DispatchSource.MemoryPressureEvent) {
        guard let next=Signal(event),signal != next else {return}
        signal=next
        changed?()
    }
    func begin(_ minutes:Int,now:ContinuousClock.Instant = .now) {
        guard Self.periods.contains(minutes) else {return}
        until=now.advanced(by:.seconds(minutes*60));activeMinutes=minutes
        changed?()
    }
    func tick(_ now:ContinuousClock.Instant = .now) {
        guard let until,now>=until else {return}
        end()
    }
    func remaining(at now:ContinuousClock.Instant = .now)->Int {
        guard let until else {return 0}
        let left=now.duration(to:until).components
        return min(activeMinutes,max(0,Int(ceil((Double(left.seconds)+Double(left.attoseconds)/1e18)/60.0))))
    }
    func end() {
        guard quiet else {return}
        until=nil;activeMinutes=0;changed?()
    }
    func suspend() {
        observe(false);signal=nil;end()
    }
    isolated deinit {stream?.cancel()}
}

extension EdgeModel {
    var reducedLoad:Bool {thermalLimit || economy.limitsEffects}
    func pauseVisuals(_ minutes:Int) {
        guard !suspended else {return}
        economy.begin(minutes)
    }
}

struct QuietMenu:View {
    let model:EdgeModel
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        let session=model.economy
        if session.quiet {
            Button(l("Завершить","End")){session.end()}.buttonStyle(EdgeButton(tint:model.skin.accent))
        } else {
            Menu(l("На время","Duration")) {
                ForEach(Economy.periods,id:\.self){limit in
                    Button("\(limit) "+l("мин","min")){model.pauseVisuals(limit)}
                }
            }.fixedSize()
        }
    }
}

struct EconomyRow:View {
    let model:EdgeModel
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        let session=model.economy
        TimelineView(.periodic(from:.now,by:session.quiet ? 30:3600)) {_ in
            let count=session.quiet ? " · \(session.remaining()) "+l("мин","min"):""
            SettingRow(icon:"leaf",title:l("Тихий режим","Quiet mode")+count,
                       detail:l("Убирает эффекты и снижает частоту замеров. Экспорт и таймер продолжают работать.",
                                "Pauses effects and lowers the sample rate. Exports and timers continue.")) {
                QuietMenu(model:model)
            }
        }
    }
}

struct MemoryPanel:View {
    let model:EdgeModel
    @State private var show=false
    init(model:EdgeModel,expanded:Bool=false) {
        self.model=model
        _show=State(initialValue:expanded)
    }
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private func gb(_ bytes:Double)->String {String(format:"%.1f",bytes/1_073_741_824)}
    var body:some View {
        if let memory=model.meter.pages {
            VStack(alignment:.leading,spacing:9) {
                Button {show.toggle()} label:{
                    HStack(spacing:12) {
                        Image(systemName:"memorychip").frame(width:22).foregroundStyle(model.skin.accent)
                        Text(l("Оперативная память","Physical memory")).font(.planet(13,650))
                        Spacer()
                        Text(gb(memory.active+memory.wired+memory.compressed)+" / "+gb(memory.capacity)+" GiB").font(.figures(12.5))
                        Image(systemName:show ? "chevron.up":"chevron.down").font(.system(size:11))
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if show {
                    HStack(spacing:15) {
                        field(l("Активная","Active"),memory.active)
                        field(l("Закреплено","Wired"),memory.wired)
                        field(l("Сжато","Compressed"),memory.compressed)
                    }.padding(.top,5)
                    HStack {
                        Text(l("Последний сигнал macOS","Last macOS pressure signal"))
                        Spacer()
                        Text(model.economy.signal?.title(model.ru) ?? l("Не поступал","None received"))
                    }.font(.planet(12.5,650))
                    Text(l("Оценка по страницам памяти. Доля занятого объёма и сигнал о нехватке памяти измеряются отдельно.",
                           "Estimate from VM page counts. Utilization is separate from system memory pressure."))
                        .font(.planet(12,500)).foregroundStyle(model.skin.muted).fixedSize(horizontal:false,vertical:true)
                }
            }.padding(.horizontal,15).padding(.vertical,14)
            Rule()
        }
    }
    private func field(_ label:String,_ n:Double)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(label).font(.planet(12,550)).foregroundStyle(model.skin.muted)
            Text(gb(n)+" GiB").font(.figures(14,650))
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
