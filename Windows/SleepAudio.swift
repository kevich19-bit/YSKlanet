import SwiftUI
import CoreAudio
import IOBluetooth
import Observation

enum HeadsetOutcome:CaseIterable,Sendable {
    case requested,changed,outputBusy,inputBusy,unavailable,cancelled,refused
    static func barrier(output:UInt32?,inputIdle:Bool?)->Self? {
        guard let output,output==0 || output==1,let inputIdle else {return .unavailable}
        if output != 0 {return .outputBusy}
        return inputIdle ? nil:.inputBusy
    }
    func label(_ ru:Bool)->String {
        switch self {
        case .requested:ru ? "macOS приняла запрос на отключение.":"macOS accepted the disconnect request."
        case .changed:ru ? "Звуковой выход изменился. Отключение пропущено.":"Output changed. No disconnect was requested."
        case .outputBusy:ru ? "Звуковой выход был занят. Отключение пропущено.":"Skipped because the output was in use."
        case .inputBusy:ru ? "Был включён микрофон. Отключение пропущено.":"Skipped because the default microphone was in use."
        case .unavailable:ru ? "Не удалось проверить устройство или занятость звука.":"Device or audio usage could not be verified."
        case .cancelled:ru ? "Время запроса истекло или Mac уже проснулся.":"The request expired or the Mac already woke."
        case .refused:ru ? "macOS не приняла запрос.":"macOS did not accept the request."
        }
    }
}

/// Scoped to the current audio output. Never enumerate paired devices,
/// change radio power or connect to a device.
struct SleepOutput:Equatable,Sendable {
    let output:UInt32
    let label:String
    let address:String
    static func canonical(_ uid:String)->String? {
        guard uid.utf8.count<=32 else {return nil}
        let parts=uid.split(separator:":",omittingEmptySubsequences:false)
        var body=uid
        if let part=parts.last,part=="output" {body=String(uid.dropLast(7))}
        let separator:Character=body.contains("-") ? "-":":"
        let pairs=body.split(separator:separator,omittingEmptySubsequences:false)
        guard pairs.count==6,pairs.allSatisfy({$0.utf8.count==2 && $0.allSatisfy{$0.isASCII && $0.isHexDigit}}) else {return nil}
        let result=pairs.joined(separator:"-").uppercased()
        guard result != "00-00-00-00-00-00",result != "FF-FF-FF-FF-FF-FF" else {return nil}
        return result
    }
    static func supported(major:UInt32,minor:UInt32)->Bool {
        major==kBluetoothDeviceClassMajorAudio &&
            [kBluetoothDeviceClassMinorAudioHeadset,kBluetoothDeviceClassMinorAudioHandsFree,
             kBluetoothDeviceClassMinorAudioHeadphones].contains(Int(minor))
    }
    private static func number(_ id:UInt32,_ key:UInt32)->UInt32? {
        var address=AudioObjectPropertyAddress(mSelector:key,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var bytes:UInt32=4,value:UInt32=0
        guard AudioObjectGetPropertyData(id,&address,0,nil,&bytes,&value)==noErr,bytes==4 else {return nil}
        return value
    }
    private static func label(_ id:UInt32,_ key:UInt32)->String? {
        var address=AudioObjectPropertyAddress(mSelector:key,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var raw:Unmanaged<CFString>?
        var bytes=UInt32(MemoryLayout.size(ofValue:raw))
        guard AudioObjectGetPropertyData(id,&address,0,nil,&bytes,&raw)==noErr,
              let value=raw?.takeRetainedValue() else {return nil}
        return value as String
    }
    static func current()->Self? {
        guard let id=number(AudioObjectID(kAudioObjectSystemObject),kAudioHardwarePropertyDefaultOutputDevice),id>0,
              number(id,kAudioDevicePropertyTransportType)==kAudioDeviceTransportTypeBluetooth,
              number(id,kAudioDevicePropertyDeviceIsAlive)==1,
              let uid=label(id,kAudioDevicePropertyDeviceUID),let value=canonical(uid),
              let name=label(id,kAudioObjectPropertyName),!name.isEmpty,name.utf8.count<=180,
              !name.unicodeScalars.contains(where:{$0.properties.generalCategory == .format || CharacterSet.controlCharacters.contains($0)})
        else {return nil}
        return Self(output:id,label:name,address:value)
    }
    func sameHeadset(_ other:Self)->Bool {
        address==other.address && label==other.label && Self.canonical(address)==address
    }
    private static func defaultInputIdle()->Bool? {
        guard let id=number(AudioObjectID(kAudioObjectSystemObject),kAudioHardwarePropertyDefaultInputDevice),
              id>0,let active=number(id,kAudioDevicePropertyDeviceIsRunningSomewhere),active<2 else {return nil}
        return active==0
    }
    private func accessory()->IOBluetoothDevice? {
        guard Self.current()==self,let device=IOBluetoothDevice(addressString:address),
              device.isPaired(),device.isConnected(),
              let actual=device.addressString,Self.canonical(actual)==address,
              Self.supported(major:device.deviceClassMajor,minor:device.deviceClassMinor) else {return nil}
        return device
    }
    func eligible()->Bool {accessory() != nil}
    func disconnect(before:ContinuousClock.Instant)->HeadsetOutcome {
        guard ContinuousClock.now<before,!Task.isCancelled else {return .cancelled}
        guard let device=accessory() else {return .unavailable}
        let active=Self.number(output,kAudioDevicePropertyDeviceIsRunningSomewhere)
        if let stop=HeadsetOutcome.barrier(output:active,inputIdle:Self.defaultInputIdle()) {return stop}
        guard Self.current()==self else {return .changed}
        guard ContinuousClock.now<before,!Task.isCancelled else {return .cancelled}
        return device.closeConnection()==kIOReturnSuccess ? .requested:.refused
    }
}

/// At most one attempt per actual sleep/wake pair. The continuous deadline
/// includes sleep time. An idle/identity failure consumes the attempt as well.
struct SleepBudget {
    enum Limit:Int,CaseIterable,Identifiable {
        case once=1,work=4
        var id:Int {rawValue}
        var hours:Int {rawValue}
    }
    private(set) var attempts:Int
    private(set) var awaitingWake=false
    private let deadline:ContinuousClock.Instant
    init(_ limit:Limit,now:ContinuousClock.Instant = .now) {
        deadline=now.advanced(by:.seconds(limit.hours*3600))
        attempts=limit.rawValue
    }
    func minutes(_ now:ContinuousClock.Instant = .now)->Int {
        let span=now.duration(to:deadline)
        guard span > .zero else {return 0}
        let parts=span.components
        return min(240,max(1,Int((parts.seconds+(parts.attoseconds>0 ? 1:0)+59)/60)))
    }
    mutating func take(_ now:ContinuousClock.Instant = .now)->Bool {
        guard attempts>0,!awaitingWake,minutes(now)>0 else {return false}
        attempts-=1
        awaitingWake=true
        return true
    }
    mutating func wake() {awaitingWake=false}
}

@Observable @MainActor
final class HeadsetRule {
    enum Status {case off,waiting,armed,missing,unsupported,expired,removed,skipped,disconnecting}
    private(set) var target:SleepOutput?
    var pending:SleepOutput?
    private(set) var status=Status.off
    private(set) var budget=SleepBudget(.once)
    private(set) var remaining=0
    private(set) var lastResult:HeadsetOutcome?
    var live:Bool {target != nil || status == .waiting || status == .disconnecting}
    @ObservationIgnored private var current:Task<Void,Never>?
    @ObservationIgnored private var ticket=UUID()
    func lookup() {
        guard !live else {return}
        status = .off
        lastResult=nil
        pending=SleepOutput.current()
        if pending==nil {status = .missing}
    }
    func enable(_ choice:SleepOutput,limit:SleepBudget.Limit) {
        guard !live,choice==SleepOutput.current() else {pending=nil;status = .missing;return}
        pending=nil;lastResult=nil;status = .waiting
        let key=ticket
        current=Task { [weak self] in
            let eligible=await Task.detached(priority:.utility){choice.eligible()}.value
            guard let self,!Task.isCancelled,ticket==key else {return}
            current=nil
            if eligible,choice==SleepOutput.current() {
                target=choice
                budget=SleepBudget(limit)
                remaining=budget.minutes()
                status = .armed
            } else {status = .unsupported}
        }
    }
    func tick() {
        if target != nil {
            if budget.minutes()==0 {clear();status = .expired;return}
            remaining=budget.minutes()
        }
    }
    private func finish(_ done:HeadsetOutcome) {
        lastResult=done
        if budget.attempts<1 || budget.minutes()==0 {
            target=nil
            status=done == .requested ? .removed:.skipped
        } else {status = .armed}
        current=nil
    }
    func wake() {
        // A delayed job must never execute after the user resumes work.
        if status == .disconnecting {
            ticket=UUID()
            current?.cancel()
            finish(.cancelled)
        }
        budget.wake()
        tick()
    }
    func sleep() {
        pending=nil
        if status == .waiting {clear();return}
        tick()
        guard let wanted=target,status == .armed,budget.take() else {return}
        let before=ContinuousClock.now.advanced(by:.seconds(2))
        guard let choice=SleepOutput.current(),wanted.sameHeadset(choice) else {finish(.changed);return}
        status = .disconnecting
        let key=ticket
        current=Task { [weak self] in
            let job=Task.detached(priority:.userInitiated){choice.disconnect(before:before)}
            let done=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
            guard let self,!Task.isCancelled,ticket==key else {return}
            finish(done)
        }
    }
    func clear() {
        ticket=UUID()
        current?.cancel();current=nil
        pending=nil;target=nil;status = .off;remaining=0;lastResult=nil;budget=SleepBudget(.once)
    }
}

struct SleepAudioCard:View {
    let desk:ConsoleModel
    @State private var limit=SleepBudget.Limit.once
    @State private var settingsError=false
    private var rule:HeadsetRule {desk.headset}
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        @Bindable var rule=rule
        DeskSection(title:l("Bluetooth при засыпании","Bluetooth at sleep")) {
            DeskRow(title:rule.target?.label ?? l("Наушники на основном выходе","Default output headphones"),subtitle:summary) {
                if rule.live {
                    Button(l("Отменить","Cancel")){rule.clear()}.buttonStyle(DeskAction())
                        .disabled(rule.status == .disconnecting)
                } else {
                    Button(l("Выбрать текущие…","Use current…")){rule.lookup()}.buttonStyle(DeskAction())
                }
            }
            DeskDivider()
            if !rule.live {
                Picker(l("Срок","Limit"),selection:$limit) {
                    Text(l("Один сон · 1 ч","One sleep · 1 h")).tag(SleepBudget.Limit.once)
                    Text(l("До 4 раз · 4 ч","Up to 4 times · 4 h")).tag(SleepBudget.Limit.work)
                }.pickerStyle(.segmented).padding(.top,10)
            }
            if let result=rule.lastResult {
                DeskFootnote(value:result.label(desk.ru),warn:result == .unavailable || result == .refused).padding(.top,8)
            }
            DeskFootnote(value:l("Пропускаем сон при активном выходе или основном микрофоне. Радиомодуль и устройства ввода остаются включёнными.",
                                "Skipped when output or the default microphone is in use. Bluetooth and input devices stay on.")).padding(.vertical,12)
            DeskDivider()
            HStack(spacing:8) {
                Text(l("Подключить в macOS","Reconnect in macOS")).font(.planet(12.5,625))
                Spacer(minLength:0)
                Button("Bluetooth…"){settingsError=false;SettingsLink.bluetooth.open{settingsError=true}}.buttonStyle(DeskAction())
                Button(l("Звук…","Sound…")){settingsError=false;SettingsLink.sound.open{settingsError=true}}.buttonStyle(DeskAction())
            }.padding(.vertical,10)
            if settingsError {
                DeskFootnote(value:l("Откройте настройки системы вручную.","Open System Settings manually."),warn:true).padding(.bottom,9)
            }
        }.alert(l("Отключать наушники при засыпании?","Disconnect headphones at sleep?"),
                isPresented:Binding(get:{rule.pending != nil},set:{if !$0 {rule.pending=nil}}),
                presenting:rule.pending) {device in
            Button(l("Отмена","Cancel"),role:.cancel){}
            Button(limit == .once ? l("Разрешить один раз","Allow once"):l("Разрешить на 4 ч","Allow for 4 h")){rule.enable(device,limit:limit)}
        } message:{device in
            let scope=limit == .once ? l("Один сон в течение часа.","One sleep within one hour."):
                l("До четырёх засыпаний за четыре часа. Каждый раз проверим те же наушники.","Up to four sleeps in four hours. The same headphones are checked every time.")
            Text(device.label+"\n\n"+scope+" "+l("macOS может запросить Bluetooth. Работает, пока окно открыто, в том числе при блокировке. Подключать обратно нужно вручную. Звук может перейти на динамики.",
                                      "macOS may request Bluetooth access. Applies while this window is open, including while locked. Reconnect manually. Sound may switch to speakers."))
        }
    }
    private var summary:String {
        switch rule.status {
        case .off:l("Отключить на время сна","Disconnect for sleep")
        case .armed:l("Осталось попыток · ","Attempts left · ")+String(rule.budget.attempts)+" · "+String(rule.remaining)+l(" мин"," min")
        case .waiting:l("Проверяю устройство…","Checking device…")
        case .missing:l("Выберите Bluetooth-наушники в звуковых настройках macOS.","Choose Bluetooth headphones as your Mac’s sound output.")
        case .unsupported:l("Доступ закрыт или тип устройства не подтверждён.","Permission or device type could not be verified.")
        case .removed:l("Запрос передан системе.","Request sent to macOS.")
        case .expired:l("Срок правила истёк.","Rule expired.")
        case .skipped:l("Отключение пропущено.","Disconnection skipped.")
        case .disconnecting:l("Отключение…","Disconnecting…")
        }
    }
}
