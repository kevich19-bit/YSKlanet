import Foundation
import Observation

@MainActor @Observable
final class OverviewStore {
    private(set) var vitals = DeviceVitals()
    private(set) var drive: DeviceVitals?
    private(set) var driveDate: Date?
    private(set) var checking = false
    private(set) var inventory: StorageMap?
    private(set) var failed = false
    private(set) var scanning = false
    var revealFolder = false
    @ObservationIgnored private var next = 0.0
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private var sample: Task<DeviceVitals, Never>?
    @ObservationIgnored private var walk: Task<StorageMap?, Never>?
    @ObservationIgnored private var discardBy = 0.0

    func update(active: Bool, now: Double, privateMode: Bool) {
        if privateMode || (discardBy > 0 && now >= discardBy) {clearFolder()}
        guard active else {
            if sample != nil || next != 0 {clearVitals()}
            return
        }
        if now >= next && sample == nil {read(smart:false)}
    }
    func read(smart: Bool) {
        if sample != nil {
            guard smart && !checking else {return}
            sample?.cancel()
        }
        generation = UUID()
        let key = generation
        checking = smart
        let request = Task.detached(priority:.utility) {
            Task.isCancelled ? DeviceVitals() : DeviceVitals.read(includeSMART:smart)
        }
        sample = request
        Task { [weak self] in
            let result = await request.value
            guard let self, generation == key, !request.isCancelled else {return}
            sample = nil
            checking = false
            next = ProcessInfo.processInfo.systemUptime + 30
            vitals = result
            if smart {drive = result;driveDate = Date()}
        }
    }
    func inspect(_ grant:LocalAccess) {
        clearFolder()
        scanning = true
        let url = grant.url
        let key = ticket
        let request = Task.detached(priority:.utility) {StorageMap.scan(url)}
        walk = request
        Task { [weak self] in
            let report = await request.value
            grant.close()
            guard let self, key == ticket, !request.isCancelled else {return}
            walk = nil
            inventory = report
            scanning = false
            failed = report == nil
            discardBy = ProcessInfo.processInfo.systemUptime + 300
        }
    }
    func clearFolder() {
        revealFolder = false
        guard walk != nil || inventory != nil || failed || scanning else {return}
        ticket = UUID()
        walk?.cancel()
        walk = nil
        inventory = nil
        discardBy = 0
        scanning = false
        failed = false
    }
    private func clearVitals() {
        generation = UUID()
        sample?.cancel()
        sample = nil
        checking = false
        drive = nil
        driveDate = nil
        vitals = DeviceVitals()
        next = 0
    }
    func reset() {clearFolder(); clearVitals()}
}

extension EdgeModel {
    var homeDate: String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(interfaceLocale)).capitalizingFirst
    }
    var greeting: String {l("Привет!","Hello!")}
    var compactPower: String {
        guard let level=meter.battery else {return l("Нет данных","Unavailable")}
        let value = "\(level)%"
        if let m=meter.estimateMinutes, (meter.charging || !meter.pluggedIn) {
            let time = String(format:"%d:%02d",m/60,m%60)
            return value + (meter.charging ? l(" · до 100% ≈ "," · full in ≈ "):" · ≈ ") + time
        }
        return value + (meter.charging ? l(" · зарядка"," · charging") :
                            meter.pluggedIn ? l(" · от сети"," · plugged in"):l(" · от батареи"," · battery"))
    }
    var usedSpace: String {
        let v = overview.vitals
        if let used=v.diskUsedBytes,let capacity=v.diskTotalBytes {
            return storageBytes(used) + l(" из "," of ") + storageBytes(capacity)
        }
        return meter.freeGB.map{l("Свободно ","Free ")+String(format:"%.1f GB",$0)} ?? "—"
    }
    func storageBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount:bytes,countStyle:.decimal)
    }
    func linkSpeed(_ speed:Double) -> String {
        guard speed.isFinite, speed >= 0 else {return "—"}
        let unit: String
        let scale: Double
        switch speed {
        case 1e9...: unit=l("ГБ/с","GB/s");scale=1e9
        case 1e6...: unit=l("МБ/с","MB/s");scale=1e6
        case 1e3...: unit=l("КБ/с","KB/s");scale=1e3
        default: unit=l("Б/с","B/s");scale=1
        }
        let value = min(9999,speed/scale)
        return value.formatted(.number.precision(.fractionLength(value < 10 && scale > 1 ? 1:0)).locale(interfaceLocale))+" "+unit
    }
    var networkSummary: String {
        let rates = work.devices.traffic
        guard rates.count == 2 else {return l("Ждём замер","Sampling")}
        return "↓ "+linkSpeed(rates[0])+"   ↑ "+linkSpeed(rates[1])
    }
    var overviewClock: String {
        let minutes = Int(ProcessInfo.processInfo.systemUptime / 60)
        return "\(minutes / 60)" + l(" ч "," h ") + "\(minutes % 60)" + l(" мин"," min")
    }
    func pickSpaceFolder(reopen:Bool) {
        guard !prefs.hideIslandContent,canUsePersonalUI,!overview.scanning,prefs.metrics else {return}
        selectLocal(folder:true) { [weak self] access in
            guard let self,canUsePersonalUI,!prefs.hideIslandContent,prefs.metrics else {access.close();return}
            overview.inspect(access)
            if reopen {overview.revealFolder=true;onOverview?()}
        }
    }
}
