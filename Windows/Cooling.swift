import SwiftUI
import AppKit
import Observation

/// Keep a stopped fan (zero) distinct from a missing sensor (nil).
struct FanIndicator:Equatable, Sendable, Identifiable {
    let id:Int
    let rpm:Int?
    let minimum:Int?
    let maximum:Int?
    init(_ index:Int,read:Int32,lower:Int32,upper:Int32) {
        id=index
        let validPair=(1...15_999).contains(lower) && (lower+1...16_000).contains(upper)
        minimum=validPair ? Int(lower):nil
        maximum=validPair ? Int(upper):nil
        rpm=(0...16_000).contains(read) ? Int(read):nil
    }
    var fraction:Double? {
        guard let rpm,let maximum else {return nil}
        return min(1,Double(rpm)/Double(maximum))
    }
}
enum FanSnapshot: Equatable, Sendable {
    case unavailable,passive,report([FanIndicator])
    init(count:Int,values:[Int32]) {
        if count==0 {self = .passive;return}
        guard (1...2).contains(count),values.count==6 else {self = .unavailable;return}
        let readings=(0..<count).map {i in
            FanIndicator(i,read:values[3*i],lower:values[3*i+1],upper:values[3*i+2])
        }
        self=readings.contains(where:{$0.rpm != nil}) ? .report(readings):.unavailable
    }
}
struct CoolingRecord {
    private(set) var samples=[[Int?]]()
    private(set) var marks=[Date]()
    private(set) var last:FanSnapshot?
    static let maxSamples=60
    var duration:Double {
        guard let begin=marks.first,let end=marks.last else {return 0}
        return max(0,end.timeIntervalSince(begin))
    }
    mutating func append(_ value:FanSnapshot,at time:Date=Date()) {
        guard time.timeIntervalSinceReferenceDate.isFinite else {self=Self();return}
        defer {last=value}
        guard case .report(let list)=value else {samples=[];marks=[];return}
        if samples.last?.count != list.count || marks.last.map({time<$0 || time.timeIntervalSince($0)>600})==true {
            samples=[];marks=[]
        }
        marks.append(time)
        samples.append(list.map(\.rpm))
        if samples.count>Self.maxSamples {
            marks.removeFirst(marks.count-Self.maxSamples)
            samples.removeFirst(samples.count-Self.maxSamples)
        }
    }
    func x(_ index:Int)->Double {
        guard marks.indices.contains(index),let end=marks.last else {return 0}
        return max(0,min(1,1-end.timeIntervalSince(marks[index])/max(12,duration)))
    }
    func connected(_ index:Int)->Bool {
        guard index>0,marks.indices.contains(index) else {return false}
        return marks[index].timeIntervalSince(marks[index-1])<=6
    }
    func mean(_ index:Int)->Int? {
        let values=history(index).compactMap{$0}
        guard !values.isEmpty else {return nil}
        return Int((Double(values.reduce(0,+))/Double(values.count)).rounded())
    }
    func history(_ index:Int)->[Int?] {
        samples.map {$0.indices.contains(index) ? $0[index]:nil}
    }
    func peak(_ index:Int)->Int? {history(index).compactMap{$0}.max()}
}

private actor Tachometer {
    static let instance=Tachometer()
    func measure()->FanSnapshot {
        #if CONTROL_TESTS
        return .unavailable
        #else
        guard !Task.isCancelled else {return .unavailable}
        var values=[Int32](repeating:-1,count:6)
        let count=values.withUnsafeMutableBufferPointer {planetFanReadings($0.baseAddress,UInt32($0.count))}
        return FanSnapshot(count:Int(count),values:values)
        #endif
    }
}

@MainActor @Observable
final class CoolingDesk {
    private(set) var record=CoolingRecord()
    private(set) var live=false
    private(set) var reading=false
    private(set) var date:Date?
    private(set) var stopAt:TimeInterval=0
    private(set) var heat=ProcessInfo.ThermalState.nominal
    private(set) var lowPower=false
    private(set) var settingsError=false
    @ObservationIgnored private var current=UUID()
    @ObservationIgnored private var reader:Task<Void,Never>?
    func measure(repeating:Bool) {
        guard !live,!reading else {return}
        stop()
        let token=current
        live=repeating
        stopAt=repeating ? ProcessInfo.processInfo.systemUptime+600:0
        reading=true
        let deadline=ContinuousClock.now.advanced(by:.seconds(600))
        reader=Task { [weak self] in
            repeat {
                guard !Task.isCancelled, self?.current==token, NSApp.isActive,
                      ContinuousClock.now<deadline else {break}
                let value=await Tachometer.instance.measure()
                guard !Task.isCancelled,let self,self.current==token,NSApp.isActive else {break}
                let stamp=Date()
                self.record.append(value,at:stamp)
                self.date=stamp
                self.heat=ProcessInfo.processInfo.thermalState
                self.lowPower=ProcessInfo.processInfo.isLowPowerModeEnabled
                self.reading=false
                guard case .report=value,repeating else {break}
                do {try await Task.sleep(for:.seconds(3))} catch {break}
            } while !Task.isCancelled
            if let self,self.current==token {self.live=false;self.stopAt=0;self.reading=false;self.reader=nil}
        }
    }
    func stop(clear:Bool=true) {
        current=UUID()
        reader?.cancel();reader=nil;live=false;reading=false;stopAt=0
        if clear {record=CoolingRecord();date=nil}
    }
    func showPower() {
        settingsError=false
        SettingsLink.battery.open { [weak self] in self?.settingsError=true }
    }
    #if CONTROL_PREVIEWS
    func preview() {
        for idx in 0..<48 {
            let a=Int32(2020+sin(Double(idx)/7.0)*355+Double(idx)*14)
            let b=Int32(2215+cos(Double(idx)/7.5)*315+Double(idx)*10)
            record.append(.init(count:2,values:[a,1499,5348,b,1499,5776]),at:Date(timeIntervalSince1970:1798200000-Double(47-idx)*3))
        }
        date=Date(timeIntervalSince1970:1798200000)
        heat = .fair
    }
    #endif
    isolated deinit {reader?.cancel()}
}

struct CoolingPanel:View {
    let desk:ConsoleModel
    private var sensor:CoolingDesk {desk.cooling}
    @State private var details=false
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    private var pressure:String {
        switch sensor.heat {
        case .nominal:l("Норма","Nominal")
        case .fair:l("Умеренный","Fair")
        case .serious:l("Высокий","Serious")
        case .critical:l("Критический","Critical")
        @unknown default:"—"
        }
    }
    var body:some View {
        DeskSection(title:l("Обороты вентиляторов","Fan speed")) {
            DeskRow(title:l("Управляет macOS","Managed by macOS"),
                    subtitle:l("Датчики читаются по запросу. Обороты не меняются.","On-demand sensing only. Fan speeds are never changed.")){
                if sensor.live || sensor.reading {
                    if sensor.live {Text(desk.remaining(sensor.stopAt)).font(.figures(13,650)).foregroundStyle(Color.ember)}
                    Button(l("Остановить","Stop")){sensor.stop(clear:false)}.buttonStyle(DeskAction(main:true))
                } else {
                    Button(l("Замер","Read once")){desk.request(.fanOnce)}.buttonStyle(DeskAction())
                    Button(l("10 минут","10 minutes")){desk.request(.fans)}.buttonStyle(DeskAction(main:true))
                }
            }
            DeskDivider()
            switch sensor.record.last {
            case .none:
                DeskFootnote(value:l("Разовый замер или график с шагом 3 с. При уходе со страницы наблюдение останавливается.",
                                     "Take a reading or sample every 3 s. Monitoring stops when you leave this page.")).padding(.vertical,13)
            case .unavailable:
                DeskFootnote(value:l("Контроллер не вернул данные. Изменять системную защиту не нужно.",
                                     "No reading available. Keep system protections enabled."),warn:true).padding(.vertical,13)
            case .passive:
                DeskFootnote(value:l("Контроллер сообщил, что вентиляторов нет.","The controller reports no fans.")).padding(.vertical,13)
            case .report(let fans):
                HStack(spacing:18) {
                    ForEach(fans) { fan in meter(fan) }
                }.padding(.vertical,12)
                DeskDivider()
                HStack(spacing:8) {
                    Image(systemName:"thermometer.medium").foregroundStyle(Color.ember)
                    Text(l("Нагрев","Thermal state")+" · "+pressure)
                    if sensor.lowPower {Image(systemName:"leaf").accessibilityLabel(l("Энергосбережение","Low Power"))}
                    Spacer()
                    if let date=sensor.date {
                        Text(sensor.live ? l("Замер каждые 3 с","Every 3 s"):l("Последний замер","Last reading")).foregroundStyle(Color.steel)
                        Text(date,format:.dateTime.hour().minute().second()).font(.figures(12,575))
                    }
                }.padding(.vertical,10)
                if sensor.record.samples.count>1 {
                    DeskDivider()
                    readouts(fans).padding(.vertical,11)
                }
            }
        }.onChange(of:sensor.record.samples.count) { _,n in if n<2 {details=false} }
        DeskSection(title:l("Режим питания","Power mode")) {
            DeskRow(title:l("Выбор в macOS","Choose in macOS"),
                    subtitle:l("На совместимом Mac режим высокой мощности разрешает более высокие обороты. Автоматический режим оставляет баланс системе.",
                               "High Power Mode allows faster fans on supported Macs. Automatic lets macOS balance energy and performance.")) {
                Button(l("Аккумулятор…","Battery…")){sensor.showPower()}.buttonStyle(DeskAction())
            }
            if sensor.settingsError {
                DeskFootnote(value:l("Откройте настройки системы → Аккумулятор.","Open System Settings → Battery."),warn:true)
            }
        }
        DeskFootnote(value:l("Ноль означает остановку. Диапазон относится к работающему вентилятору. Прочерк означает, что измерение недоступно. Для разных моделей результаты могут отличаться.",
                             "Zero is a stopped fan. The range is for a spinning fan. A dash means no reading. Availability varies by Mac."))
    }
    private func readouts(_ fans:[FanIndicator])->some View {
        let data=sensor.record
        let count=data.samples.count
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                Button {details.toggle()} label:{
                    Label(l("Замеры","Readings")+" · "+String(count),systemImage:details ? "chevron.down":"chevron.right")
                }.buttonStyle(.plain).foregroundStyle(Color.ember).font(.planet(12.5,650))
                Spacer()
                Text(l("Интервал","Window")+" · "+String(Int(data.duration.rounded()))+l(" с"," s")).foregroundStyle(Color.steel)
            }
            if details {
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:6) {
                    GridRow {
                        Text(l("Время","Time"))
                        ForEach(fans) { fan in
                            Text(l("Вентилятор ","Fan ")+String(fan.id+1)+l("  ·  об/мин","  ·  rpm"))
                                .frame(maxWidth:.infinity,alignment:.trailing)
                        }
                    }.font(.planet(11.5,625)).foregroundStyle(Color.steel)
                    ForEach(data.samples.indices.reversed(),id:\.self){i in
                        GridRow {
                            Text(data.marks[i],format:.dateTime.hour().minute().second())
                            ForEach(fans) {fan in
                                Text(data.samples[i][fan.id].map(String.init) ?? "—")
                                    .frame(maxWidth:.infinity,alignment:.trailing)
                            }
                        }.font(.figures(11.5,575))
                    }
                }
            }
        }
    }
    private func meter(_ fan:FanIndicator)->some View {
        let series=sensor.record.history(fan.id)
        return VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Image(systemName:"fan").foregroundStyle(Color.steel)
                Text(l("Вентилятор ","Fan ")+String(fan.id+1)).font(.planet(12.5,675))
            }
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Text(fan.rpm.map(String.init) ?? "—").font(.figures(25,650))
                Text(l("об/мин","rpm")).font(.planet(12)).foregroundStyle(Color.steel)
                if fan.rpm==0 {
                    Text(l("Стоит","Stopped")).font(.planet(11.5,600)).foregroundStyle(Color.steel)
                }
            }
            if series.count>1 {
              Canvas {context,size in
                let height=max(1,size.height-3),width=size.width
                let limit=Double(fan.maximum ?? 16000)
                let accent=fan.id==0 ? Color.ember:Color(red:0.48,green:0.76,blue:1)
                var path=Path(),connected=false
                for (idx,item) in series.enumerated() {
                    guard let rpm=item else {connected=false;continue}
                    let point=CGPoint(x:2+(width-5)*sensor.record.x(idx),
                                      y:1+height*(1-min(1,Double(rpm)/limit)))
                    if !connected || !sensor.record.connected(idx) {path.move(to:point)} else {path.addLine(to:point)}
                    if idx==series.count-1 || !connected || !sensor.record.connected(idx) {
                        context.fill(Path(ellipseIn:CGRect(x:point.x-2,y:point.y-2,width:4,height:4)),with:.color(accent))
                    }
                    connected=true
                }
                context.stroke(path,with:.color(accent),style:StrokeStyle(lineWidth:1.75,lineJoin:.round))
              }.frame(height:40).background(Color.black.opacity(0.13),in:RoundedRectangle(cornerRadius:4)).accessibilityHidden(true)
            }
            if let lo=fan.minimum,let hi=fan.maximum {
                Text(l("Диапазон  ","Range  ")+"\(lo)–\(hi)").font(.planet(12,550)).foregroundStyle(Color.steel)
            }
            if let peak=sensor.record.peak(fan.id),let mean=sensor.record.mean(fan.id),series.count>1 {
                Text(l("Пик ","Peak ")+String(peak)+"  ·  "+l("Среднее ","Average ")+String(mean))
                    .font(.planet(11.5,550)).foregroundStyle(Color.steel)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
