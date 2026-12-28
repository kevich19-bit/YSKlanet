import Foundation
import DiskArbitration
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import IOKit.storage

/// Optional, local measurements. Charge, source and remaining minutes stay in MeterReading.
struct DeviceVitals: Equatable, Sendable {
    var batteryCycles: Int?
    var batteryCondition: String?
    var batteryTemperatureC: Double?
    var batteryFullMAh: Int?
    var batteryDesignMAh: Int?

    /// Approximate full-charge/design ratio. macOS can use a separate, smoothed value.
    var batteryHealthPercent: Int? {
        guard let full = batteryFullMAh, let design = batteryDesignMAh,
              full > 0, design > 0 else { return nil }
        let fraction = Double(full) / Double(design)
        guard (0.01...1.5).contains(fraction) else { return nil }
        return Int((fraction * 100).rounded())
    }

    var diskTotalBytes: Int64?
    var diskAvailableBytes: Int64?
    var diskUsedBytes: Int64? {
        guard let total = diskTotalBytes, total > 0,
              let free = diskAvailableBytes, (0...total).contains(free) else { return nil }
        return total - free
    }
    var diskModel: String?

    // Registry capability flags don't report SMART results. Never infer these from uptime,
    // a battery sensor, APFS space, thermal pressure or a drive's support for SMART.
    var diskHealth: String?
    var diskTemperatureC: Double?
    var diskPowerOnHours: UInt64?
    var diskPowerCycles: UInt64?

    /// Synchronous. Call off the main thread while the corresponding UI is visible.
    static func read(includeSMART: Bool = false) -> DeviceVitals {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let space = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        let drive = bootDrive(root, includeSMART: includeSMART)
        return snapshot(
            battery: smartBattery(),
            power: batteryDescription(),
            total: space?.volumeTotalCapacity.map(Int64.init),
            available: space?.volumeAvailableCapacity.map(Int64.init),
            product: drive?.product, smart: drive?.smart
        )
    }

    /// One user-requested read in the companion. This calls the same bounded
    /// boot-volume adapter, without collecting battery, identifiers or capacity.
    static func readDriveHealth() -> Self {
        let root = URL(fileURLWithPath: "/", isDirectory:true)
        return snapshot(smart:bootDrive(root,includeSMART:true)?.smart)
    }

    static func snapshot(battery: [String: Any] = [:], power: [String: Any] = [:],
                         total: Int64? = nil, available: Int64? = nil, product: String? = nil,
                         smart: YSKNVMeReading? = nil) -> Self {
        var result = Self()
        if let total, total > 0 {
            result.diskTotalBytes = total
            if let available, (0...total).contains(available) {
                result.diskAvailableBytes = available
            }
        }
        if let product, product.utf8.count <= 64,
           product.utf8.allSatisfy({ (32...126).contains($0) }) {
            let name = product.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { result.diskModel = name }
        }

        if let smart { result.applySMART(smart) }

        if power[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
            if let warning = power[kIOPSBatteryHealthConditionKey] as? String,
               [kIOPSCheckBatteryValue, kIOPSPermanentFailureValue].contains(warning) {
                result.batteryCondition = warning
            } else if let grade = power[kIOPSBatteryHealthKey] as? String,
                      [kIOPSGoodValue, kIOPSFairValue, kIOPSPoorValue].contains(grade) {
                result.batteryCondition = grade
            }
            // IOPSKeys.h: temperature in this dictionary is in whole degrees C.
            result.batteryTemperatureC = number(power[kIOPSTemperatureKey], in: -40...110).map(Double.init)
        }
        guard battery[kIOPMPSBatteryInstalledKey] as? Bool == true else { return result }
        result.batteryCycles = number(battery[kIOPMPSCycleCountKey], in: 0...65_534)
        result.batteryDesignMAh = number(battery[kIOPMPSDesignCapacityKey], in: 101...65_534)
        // MaxCapacity may be normalized to 100. Only accept physical capacities.
        result.batteryFullMAh = number(battery["AppleRawMaxCapacity"], in: 101...65_534)
            ?? number(battery[kIOPMPSMaxCapacityKey], in: 101...65_534)
        // macOS AppleSmartBattery publishes the Smart Battery Data value (0.1 kelvin).
        if let raw = number(battery[kIOPMPSBatteryTemperatureKey], in: 2332...3831) {
            result.batteryTemperatureC = Double(raw) / 10 - 273.15
        }
        return result
    }

    private mutating func applySMART(_ reading: YSKNVMeReading) {
        guard reading.valid, reading.warning != .max else { return }
        // Reject unrepresentable 128-bit counters instead of keeping their low halves.
        let hours = reading.hoursHigh == 0 && reading.hoursLow != .max ? reading.hoursLow : nil
        let cycles = reading.cyclesHigh == 0 && reading.cyclesLow != .max ? reading.cyclesLow : nil
        // NVMe composite temperature uses whole kelvin. Zero means unavailable.
        if (234...423).contains(reading.kelvin) {
            diskTemperatureC = Double(reading.kelvin) - 273.15
        }
        // An empty page cannot attest to health. Preserve explicit warnings independently.
        if reading.warning != 0 { diskHealth = "Critical warning" }
        guard diskTemperatureC != nil || (hours ?? 0) > 0 || (cycles ?? 0) > 0 else { return }
        if reading.warning == 0 { diskHealth = "No warnings" }
        diskPowerOnHours = hours
        diskPowerCycles = cycles
    }

    private static func number(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              let integer = Int(exactly: n), range.contains(integer) else { return nil }
        return integer
    }

    private static func batteryDescription() -> [String: Any] {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [:] }
        for item in list {
            if let entry = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
               entry[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
                return entry
            }
        }
        return [:]
    }

    private static func property(_ node: io_registry_entry_t, _ key: String) -> AnyObject? {
        IORegistryEntryCreateCFProperty(node, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func smartBattery() -> [String: Any] {
        guard let request = IOServiceMatching("AppleSmartBattery") else { return [:] }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, request)
        guard service != 0 else { return [:] }
        defer { IOObjectRelease(service) }
        var values: [String: Any] = [:]
        for key in [kIOPMPSBatteryInstalledKey, kIOPMPSCycleCountKey, kIOPMPSDesignCapacityKey,
                    kIOPMPSMaxCapacityKey, "AppleRawMaxCapacity", kIOPMPSBatteryTemperatureKey] {
            values[key] = property(service, key)
        }
        return values
    }

    private struct BootDrive {
        var product: String?
        var smart: YSKNVMeReading?
    }

    private static func bootDrive(_ root: URL, includeSMART: Bool) -> BootDrive? {
        guard let session = DASessionCreate(nil),
              let disk = DADiskCreateFromVolumePath(nil, session, root as CFURL) else { return nil }
        let media = DADiskCopyIOMedia(disk)
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        return storageDevice(media, remaining: 16, includeSMART: includeSMART)
    }

    static func supportsSMART(nested: String?, direct: String?, capable: Bool) -> Bool {
        let locations = [nested, direct].compactMap { $0 }
        return capable && !locations.isEmpty && locations.allSatisfy { $0 == kIOPropertyInternalKey }
    }

    // Follow only the boot volume's own ancestry. Refuse ambiguous branches (e.g. pooled media).
    private static func storageDevice(_ node: io_registry_entry_t, remaining: Int,
                                      includeSMART: Bool) -> BootDrive? {
        if IOObjectConformsTo(node, "IOBlockStorageDevice") != 0 {
            let characteristics = property(node, kIOPropertyDeviceCharacteristicsKey) as? NSDictionary
            var drive = BootDrive(product: characteristics?[kIOPropertyProductNameKey] as? String)
            guard includeSMART else { return drive }
            let info = property(node, kIOPropertyProtocolCharacteristicsKey) as? NSDictionary
            let nested = info?[kIOPropertyPhysicalInterconnectLocationKey] as? String
            let direct = property(node, kIOPropertyPhysicalInterconnectLocationKey) as? String
            let capable = property(node, "NVMe SMART Capable") as? Bool == true
            if supportsSMART(nested: nested, direct: direct, capable: capable) {
                drive.smart = YSKReadNVMeHealth(node)
            }
            return drive
        }
        guard remaining > 0 else { return nil }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetParentIterator(node, kIOServicePlane, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        let parent = IOIteratorNext(iterator)
        guard parent != 0 else { return nil }
        defer { IOObjectRelease(parent) }
        let extra = IOIteratorNext(iterator)
        if extra != 0 {
            IOObjectRelease(extra)
            return nil
        }
        guard IOIteratorIsValid(iterator) != 0 else { return nil }
        return storageDevice(parent, remaining: remaining - 1, includeSMART: includeSMART)
    }
}
