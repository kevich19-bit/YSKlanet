import SwiftUI
import AppKit
import Observation

/// An explicit one-shot read. No periodic access, external commands or IPC.
@MainActor @Observable
final class DriveHealth {
    private(set) var value:DeviceVitals?
    private(set) var measured:Date?
    private(set) var busy=false
    @ObservationIgnored private var generation=UUID()
    @ObservationIgnored private var sampler:Task<DeviceVitals,Never>?
    @ObservationIgnored private var expiry:Task<Void,Never>?

    func read() {
        guard NSApp.isActive,!busy else {return}
        #if !CONTROL_TESTS && !CONTROL_PREVIEWS
        run(isActive:{NSApp.isActive},sample:{DeviceVitals.readDriveHealth()})
        #endif
    }

    func run(isActive:@escaping @MainActor ()->Bool, sample:@Sendable @escaping ()->DeviceVitals) {
        guard isActive(),!busy else {return}
        clear()
        let token=generation
        busy=true
        let request=Task.detached(priority:.utility) {
            Task.isCancelled ? DeviceVitals() : sample()
        }
        sampler=request
        Task { [weak self] in
            let snapshot=await request.value
            guard let self, self.generation == token,!request.isCancelled else {return}
            guard isActive() else {clear();return}
            sampler=nil;busy=false
            value=snapshot;measured=Date()
            expiry=Task { [weak self] in
                do {try await Task.sleep(for:.seconds(300))} catch {return}
                guard let self,self.generation == token else {return}
                clear()
            }
        }
    }
    func clear() {
        generation=UUID()
        sampler?.cancel();sampler=nil
        expiry?.cancel();expiry=nil
        measured=nil;value=nil;busy=false
    }
    isolated deinit {sampler?.cancel();expiry?.cancel()}
}

struct DriveReadout:View {
    let desk:ConsoleModel
    private var sensor:DriveHealth {desk.drive}
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    private func row(_ title:String,_ result:String)->some View {
        HStack {
            Text(title).foregroundStyle(Color.steel)
            Spacer()
            Text(result).monospacedDigit()
        }.font(.planet(13,575)).accessibilityElement(children:.combine)
    }
    var body:some View {
        HStack {
            Label(l("Встроенный SSD","Internal SSD"),systemImage:"internaldrive").font(.planet(14.5,725))
            Spacer()
            if let date=sensor.measured {Text(date,style:.time).font(.figures(12)).foregroundStyle(Color.steel)}
            Button(sensor.busy ? l("Проверяю…","Checking…"):l("Проверить SMART","Check SMART")) {desk.request(.drive)}
                .buttonStyle(DeskAction()).disabled(sensor.busy || desk.requestingFocus)
        }
        if let v=sensor.value {
            if let health=v.diskHealth {
                let warn=health=="Critical warning"
                DeskFootnote(value:warn ? l("SMART сообщает о критическом предупреждении.","SMART reports a critical warning."):
                    l("SMART · нет предупреждений","SMART · no warnings"),warn:warn)
            } else {
                DeskFootnote(value:l("macOS не вернула статус SMART для этого диска.","macOS did not return SMART status for this drive."),warn:true)
            }
            row(l("Температура SSD","SSD temperature"),v.diskTemperatureC.map {String(format:"%.1f °C",locale:Locale(identifier:desk.ru ? "ru_RU":"en_US"),$0)} ?? "—")
            row(l("Часы работы","Power-on hours"),v.diskPowerOnHours.map(String.init) ?? "—")
            row(l("Включения","Power cycles"),v.diskPowerCycles.map(String.init) ?? "—")
        } else {
            DeskFootnote(value:l("Только чтение. Температура, часы и число включений, если доступны.","Read only. Temperature, hours and power cycles when available."))
        }
    }
}
