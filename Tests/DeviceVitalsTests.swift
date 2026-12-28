import Foundation
import IOKit.ps

/// No session, I/O, device access or UI. All dictionaries are synthetic.
@main
struct DeviceVitalsTests {
    static func main() {
        var count = 0
        func expect(_ test: Bool, line: UInt = #line) {
            precondition(test, "DeviceVitals fixture failed on line \(line)")
            count += 1
        }
        let battery: [String: Any] = [
            "BatteryInstalled": true, "CycleCount": 17, "Temperature": 3001,
            "DesignCapacity": 8_000, "MaxCapacity": 100, "AppleRawMaxCapacity": 7_200
        ]
        let power: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSBatteryHealthKey: kIOPSGoodValue, kIOPSTemperatureKey: 25
        ]
        func sample(_ changes: [String: Any]) -> DeviceVitals {
            DeviceVitals.snapshot(battery: battery.merging(changes) { _, new in new })
        }
        let result = DeviceVitals.snapshot(battery: battery, power: power, total: 1_000_000_000_000,
                                           available: 290_000_000_000, product: "  TEST SSD  ")
        expect(DeviceVitals.snapshot() == DeviceVitals())
        expect(result.batteryCycles == 17)
        expect(result.batteryCondition == "Good")
        expect(result.batteryFullMAh == 7_200 && result.batteryDesignMAh == 8_000)
        expect(result.batteryHealthPercent == 90)
        expect(abs((result.batteryTemperatureC ?? 0) - 26.95) < 0.00001)
        expect(result.diskUsedBytes == 710_000_000_000)
        expect(result.diskModel == "TEST SSD")
        expect(result.diskHealth == nil && result.diskTemperatureC == nil)
        expect(result.diskPowerOnHours == nil && result.diskPowerCycles == nil)

        expect(sample(["BatteryInstalled": false]) == DeviceVitals())
        expect(sample(["CycleCount": 0]).batteryCycles == 0)
        expect(sample(["AppleRawMaxCapacity": 0, "MaxCapacity": 6_840]).batteryHealthPercent == 86)
        expect(sample(["AppleRawMaxCapacity": 0]).batteryFullMAh == nil)
        expect(sample(["AppleRawMaxCapacity": 0]).batteryHealthPercent == nil)
        expect(sample(["AppleRawMaxCapacity": 8_240]).batteryHealthPercent == 103)
        expect(sample(["AppleRawMaxCapacity": 12_500]).batteryHealthPercent == nil)
        expect(sample(["DesignCapacity": 100]).batteryHealthPercent == nil)
        expect(sample(["DesignCapacity": 0]).batteryHealthPercent == nil)
        let bad: [Any] = [true, false, 1.5, "17", -1, 65_535, UInt64.max, Double.nan, Double.infinity, NSNull()]
        for invalid in bad {
            expect(sample(["CycleCount": invalid]).batteryCycles == nil)
            expect(sample(["Temperature": invalid]).batteryTemperatureC == nil)
            expect(sample(["AppleRawMaxCapacity": invalid]).batteryHealthPercent == nil)
        }
        expect(sample(["Temperature": 25]).batteryTemperatureC == nil)
        expect(DeviceVitals.snapshot(power: power).batteryTemperatureC == 25)
        var warning = power
        warning[kIOPSBatteryHealthConditionKey] = kIOPSCheckBatteryValue
        expect(DeviceVitals.snapshot(power: warning).batteryCondition == "Check Battery")
        warning[kIOPSBatteryHealthConditionKey] = kIOPSPermanentFailureValue
        expect(DeviceVitals.snapshot(power: warning).batteryCondition == "Permanent Battery Failure")
        warning[kIOPSTypeKey] = "UPS"
        expect(DeviceVitals.snapshot(power: warning) == DeviceVitals())

        expect(DeviceVitals.snapshot(total: .max, available: 0).diskUsedBytes == Int64.max)
        expect(DeviceVitals.snapshot(total: .max, available: .max).diskUsedBytes == 0)
        expect(DeviceVitals.snapshot(total: .min, available: .max).diskUsedBytes == nil)
        expect(DeviceVitals.snapshot(total: 0, available: 0).diskTotalBytes == nil)
        expect(DeviceVitals.snapshot(total: 1, available: -1).diskAvailableBytes == nil)
        expect(DeviceVitals.snapshot(total: 1, available: 2).diskUsedBytes == nil)
        for rejected in [" ", "SSD\nunsafe", "SSD\u{202e}", "SSD\0", String(repeating: "A", count: 65)] {
            expect(DeviceVitals.snapshot(product: rejected).diskModel == nil)
        }
        expect(DeviceVitals.supportsSMART(nested: "Internal", direct: nil, capable: true))
        expect(DeviceVitals.supportsSMART(nested: nil, direct: "Internal", capable: true))
        expect(!DeviceVitals.supportsSMART(nested: nil, direct: nil, capable: true))
        expect(!DeviceVitals.supportsSMART(nested: "Internal", direct: "External", capable: true))
        expect(!DeviceVitals.supportsSMART(nested: "Virtual", direct: nil, capable: true))
        expect(!DeviceVitals.supportsSMART(nested: "Internal", direct: nil, capable: false))

        var smart = YSKNVMeReading()
        func nvme() -> DeviceVitals { DeviceVitals.snapshot(smart: smart) }
        smart.valid = true
        expect(nvme() == DeviceVitals())
        smart.warning = 4
        expect(nvme().diskHealth == "Critical warning" && nvme().diskPowerCycles == nil)
        smart.warning = 0
        smart.kelvin = 315
        smart.hoursLow = 9_970
        smart.cyclesLow = 931
        expect(nvme().diskHealth == "No warnings")
        expect(abs((nvme().diskTemperatureC ?? 0) - 41.85) < 0.00001)
        expect(nvme().diskPowerOnHours == 9_970 && nvme().diskPowerCycles == 931)
        smart.valid = false
        expect(nvme() == DeviceVitals())
        smart.valid = true
        smart.warning = 255
        expect(nvme() == DeviceVitals())
        smart.warning = 1
        expect(nvme().diskHealth == "Critical warning")
        smart.hoursHigh = 1
        expect(nvme().diskPowerOnHours == nil && nvme().diskPowerCycles == 931)
        smart.cyclesHigh = 1
        expect(nvme().diskPowerCycles == nil)
        smart.hoursHigh = 0
        smart.cyclesHigh = 0
        smart.cyclesLow = .max
        smart.hoursLow = .max
        expect(nvme().diskPowerOnHours == nil && nvme().diskPowerCycles == nil)
        smart.cyclesLow = 1
        smart.hoursLow = 0
        smart.warning = 0
        smart.kelvin = 0
        expect(nvme().diskPowerOnHours == 0 && nvme().diskTemperatureC == nil)
        smart.kelvin = .max
        expect(nvme().diskTemperatureC == nil)
        print("DeviceVitals: \(count) fixture checks passed")
    }
}
