import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import OSLog
import Security

let edgeLog = Logger(subsystem: "studio.ysk.edge", category: "runtime")

struct MeterReading {
    var cpu: Double?
    var memory: Double?
    var battery: Int?
    var pluggedIn = false
    var freeGB: Double?
    var charging=false
    var estimateMinutes:Int?
    var pages:MemoryPages?
    static func estimate(_ input:Int?)->Int? {
        guard let value=input,(1...2880).contains(value) else {return nil}
        return value
    }
    var totalGB: Int { Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) }
    var batteryText: String { battery.map { "\($0)%" } ?? "AC" }
    static func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

struct MacMeters {
    private var lastTicks: ProcessorTicks?

    mutating func sample() -> MeterReading {
        let ticks = Self.cpu()
        let charge = Self.power()
        let percent = lastTicks.flatMap { older in ticks?.percent(since: older) }
        lastTicks = ticks
        let home = FileManager.default.homeDirectoryForCurrentUser
        let capacity = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        let pages=Self.memory()
        return MeterReading(cpu: percent, memory: pages?.share, battery: charge.0, pluggedIn: charge.1,
                            freeGB: capacity.map { Double($0)/1_000_000_000 },charging:charge.2,estimateMinutes:charge.3,pages:pages)
    }

    private static func cpu() -> ProcessorTicks? {
        var stats = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return ProcessorTicks(user: stats.cpu_ticks.0, system: stats.cpu_ticks.1,
                              idle: stats.cpu_ticks.2, nice: stats.cpu_ticks.3)
    }

    // An approximation, not the memory pressure or App Memory statistic.
    private static func memory() -> MemoryPages? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return MemoryPages(active:stats.active_count,wired:stats.wire_count,compressed:stats.compressor_page_count,
                           pageSize:getpagesize(),total:ProcessInfo.processInfo.physicalMemory)
    }

    static func power() -> (Int?, Bool, Bool, Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return (nil,false,false,nil)
        }
        for item in list {
            guard let item = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  item[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = item[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = item[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let level = Double(current) / Double(maximum)
            let charging=item[kIOPSIsChargingKey] as? Bool == true
            let ac=item[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes=charging ? item[kIOPSTimeToFullChargeKey] as? Int:
                (ac ? nil:item[kIOPSTimeToEmptyKey] as? Int)
            return (Int((min(1, max(0, level)) * 100).rounded()),ac,charging,MeterReading.estimate(minutes))
        }
        return (nil,true,false,nil)
    }
}

@MainActor
final class PreventIdleSleep: StayAwakeDriver {
    private var assertion: IOPMAssertionID?

    func acquire(timeout: TimeInterval?) -> Bool {
        guard assertion == nil else { return false }
        if let timeout, !timeout.isFinite || timeout <= 0 { return false }
        var id = IOPMAssertionID()
        // A finite request also expires in powerd if the app stops responding.
        // TurnOff leaves the reference available for our normal release path.
        let result = IOPMAssertionCreateWithDescription(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            "YSKlanet work session" as CFString, nil, nil, nil, timeout ?? 0,
            kIOPMAssertionTimeoutActionTurnOff as CFString, &id)
        guard result == kIOReturnSuccess else {
            edgeLog.error("Could not request an idle-sleep assertion")
            return false
        }
        assertion = id
        return true
    }

    func release() -> Bool {
        guard let id = assertion else { return true }
        let status = IOPMAssertionRelease(id)
        guard status == kIOReturnSuccess || status == kIOReturnNotFound else {
            edgeLog.error("Idle-sleep assertion release failed")
            return false
        }
        assertion = nil
        return true
    }

    func onBattery() -> Bool? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return nil }
        return source as String == kIOPMBatteryPowerKey
    }

    deinit {
        if let assertion { IOPMAssertionRelease(assertion) }
    }
}

extension MacTool {

    var path: String {
        switch self {
        case .calculator: "/System/Applications/Calculator.app"
        case .calendar: "/System/Applications/Calendar.app"
        case .monitor: "/System/Applications/Utilities/Activity Monitor.app"
        case .settings: "/System/Applications/System Settings.app"
        case .notes: "/System/Applications/Notes.app"
        case .reminders: "/System/Applications/Reminders.app"
        case .freeform: "/System/Applications/Freeform.app"
        case .quicktime: "/System/Applications/QuickTime Player.app"
        case .preview: "/System/Applications/Preview.app"
        case .textedit: "/System/Applications/TextEdit.app"
        case .mail: "/System/Applications/Mail.app"
        case .clock: "/System/Applications/Clock.app"
        case .shortcuts: "/System/Applications/Shortcuts.app"
        case .photos: "/System/Applications/Photos.app"
        case .safari: "/Applications/Safari.app"
        case .chrome: "/Applications/Google Chrome.app"
        case .chatgpt: "/Applications/ChatGPT.app"
        case .telegram: "/Applications/Telegram.app"
        case .finalCut,.resolve,.premiere,.figma: editorPath
        }
    }

    var symbol: String {
        switch self {
        case .calculator: "plus.forwardslash.minus"
        case .calendar: "calendar"
        case .monitor: "waveform.path.ecg"
        case .settings: "gearshape"
        case .notes: "note.text"
        case .reminders: "checklist"
        case .freeform: "pencil.and.outline"
        case .quicktime: "play.circle"
        case .preview: "photo"
        case .textedit: "doc.plaintext"
        case .mail: "envelope"
        case .clock: "clock"
        case .shortcuts: "square.stack.3d.up"
        case .photos: "photo.on.rectangle"
        case .safari: "safari"
        case .chrome: "globe"
        case .chatgpt: "bubble.left.and.bubble.right"
        case .telegram: "paperplane"
        case .finalCut: "film"
        case .resolve: "circle.hexagongrid"
        case .premiere: "timeline.selection"
        case .figma: "pencil.and.ruler"
        }
    }

    var installed: Bool { FileManager.default.fileExists(atPath:path) }

    // Editors use their own fixed bundle and publisher policies.
    // Match the publisher and bundle identity again at the moment of user-initiated launch.
    private var requirement: String? {
        switch self {
        case .safari: #"anchor apple and identifier "com.apple.Safari""#
        case .chrome: #"anchor apple generic and identifier "com.google.Chrome" and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
        case .chatgpt: #"anchor apple generic and (identifier "com.openai.codex" or identifier "com.openai.chat") and certificate leaf[subject.OU] = "2DC432GLL2""#
        case .telegram: #"anchor apple generic and identifier "ru.keepcoder.Telegram" and (certificate leaf[field.1.2.840.113635.100.6.1.9] exists or (certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "6N38VWS5BX"))"#
        default: nil
        }
    }

    var trusted: Bool {
        if Self.editors.contains(self) {return verifiedEditor() != nil}
        guard installed else { return false }
        guard let requirement else { return path.hasPrefix("/System/Applications/") }
        var code: SecStaticCode?
        var check: SecRequirement?
        let url = URL(fileURLWithPath:path, isDirectory:true)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &check) == errSecSuccess, let check else { return false }
        guard SecStaticCodeCheckValidity(code, .noNetworkAccess, check) == errSecSuccess else { return false }
        if self == .telegram {
            // The Store signs the package with an Apple leaf. Also require the signed team ID.
            var info: CFDictionary?
            guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue:kSecCSSigningInformation), &info) == errSecSuccess,
                  let dict = info as? [String:Any],
                  dict[kSecCodeInfoTeamIdentifier as String] as? String == "6N38VWS5BX" else { return false }
        }
        return true
    }

    @MainActor func open(allow:@escaping @MainActor ()->Bool={true},onFailure: (@MainActor () -> Void)? = nil) {
        Task { @MainActor in
            let verified = await Task.detached(priority:.userInitiated) { verifiedApplication() }.value
            guard allow() else {return}
            guard let verified,verified.valid else { onFailure?(); return }
            let url=verified.url
            do { _ = try await NSWorkspace.shared.openApplication(at:url, configuration:NSWorkspace.OpenConfiguration()) }
            catch { edgeLog.error("Opening a selected application failed"); onFailure?() }
        }
    }
}

@MainActor
extension NSScreen {
    static func chosen(_ preference: ScreenChoice) -> NSScreen? {
        let list = NSScreen.screens
        switch preference {
        case .primary: return list.first
        case .builtIn: return list.first(where: { $0.builtIn }) ?? list.first
        case .external: return list.first(where: { !$0.builtIn }) ?? list.first
        }
    }

    private var builtIn: Bool {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        return CGDisplayIsBuiltin(id.uint32Value) != 0
    }

    var geometry: DisplayGeometry {
        let leftEdge = auxiliaryTopLeftArea?.maxX
        let rightEdge = auxiliaryTopRightArea?.minX
        let gap = max(0, (rightEdge ?? 0) - (leftEdge ?? 0))
        return DisplayGeometry(bounds: frame, safeTop: safeAreaInsets.top,
                               menuHeight: frame.maxY - visibleFrame.maxY, cameraGap: gap,
                               cameraX: leftEdge.map { $0 + gap / 2 })
    }
}
