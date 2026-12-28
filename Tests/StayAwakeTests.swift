import Foundation

@MainActor
private final class FakePower: StayAwakeDriver {
    var canStart = true
    var canStop = true
    var battery: Bool? = false
    var timeouts: [TimeInterval?] = []
    var stops = 0
    var checks = 0
    func acquire(timeout: TimeInterval?) -> Bool {
        timeouts.append(timeout)
        return canStart
    }
    func release() -> Bool { stops += 1; return canStop }
    func onBattery() -> Bool? { checks += 1; return battery }
}

@main @MainActor
struct StayAwakeTests {
    static var count = 0
    static func check(_ ok: Bool, _ label: String) {
        guard ok else { fatalError(label) }
        count += 1
    }
    static func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    static func main() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func next(_ now: String, _ h: Int, _ m: Int) -> Date? {
            StayAwakeSession.nextTime(hour: h, minute: m, after: date(now), calendar: cal)
        }
        let last = "2026-12-31T23:59:55+01:00"
        let midnight = date("2027-01-01T00:00:00+01:00")
        check(next(last, 0, 0) == midnight, "End of year rolls over at midnight")
        check(next(last, 23, 59) == midnight.addingTimeInterval(86340), "Current minute means tomorrow")
        check(next("2026-12-31T12:00:00+01:00", 12, 0) == midnight.addingTimeInterval(43200), "Exact minute")
        check(next("2028-02-28T15:00:30+01:00", 11, 45) == date("2028-02-29T11:45:00+01:00"), "Leap day")
        check(next("2026-03-29T00:30:00+01:00", 2, 45) == nil, "Invalid skipped minute")
        check(next("2026-03-28T23:00:00+01:00", 3, 5) == date("2026-03-29T03:05:00+02:00"), "Spring shift")
        check(next("2026-10-25T01:50:00+02:00", 2, 5) == date("2026-10-25T02:05:00+02:00"), "First occurrence")
        check(next("2026-10-25T02:04:59+01:00", 2, 5) == date("2026-10-25T02:05:00+01:00"), "Second occurrence")
        check(next(last, 24, 0) == nil && next(last, -1, 0) == nil && next(last, 0, 60) == nil, "Invalid times")
        let wallTime = date(last)
        check(StayAwakeSession.presets == [15,30,60,120,180,360], "Keep existing presets and add six hours")
        for minutes in [1] + StayAwakeSession.presets {
            let power = FakePower()
            let session = StayAwakeSession(driver: power)
            session.start(.minutes(minutes), at: 4, wallTime: wallTime)
            let duration = Double(minutes * 60)
            check(power.timeouts == [duration] && session.end == 4 + duration, "Finite OS timeout")
            check(!session.tick(at: 3.99 + duration, wallTime: .distantFuture) && session.mode == .minutes(minutes),
                  "Durations follow continuous time")
            check(!session.tick(at: 4 + duration, wallTime: .distantPast) && session.mode == nil, "Expires on the deadline")
            session.stop(at: 4 + duration)
            check(power.stops == 1 && power.checks == 0, "One release and no battery checks for a finite request")
        }
        let power = FakePower()
        let session = StayAwakeSession(driver: power)
        for invalid in [StayAwakeSession.Mode.minutes(0), .minutes(-1), .minutes(Int.max), .minutes(361),
                        .until(wallTime), .until(.distantPast), .until(.distantFuture)] {
            session.start(invalid, at: 0, wallTime: wallTime)
            check(session.mode == nil && session.issue == .invalidTime && power.timeouts.isEmpty, "Reject invalid intervals")
        }
        session.start(.until(midnight), at: 100, wallTime: wallTime)
        check(power.timeouts == [5] && session.end == 105, "Until uses the exact number of seconds")
        check(!session.tick(at: 101, wallTime: midnight) && session.mode == nil, "Manual forward adjustment")
        session.start(.until(midnight), at: 110, wallTime: wallTime)
        check(!session.tick(at: 115, wallTime: wallTime) && session.mode == nil, "Rollback cannot extend a request")
        power.canStart = false
        session.start(.indefinite, at: 120, wallTime: wallTime)
        check(session.issue == .startFailed && session.mode == nil, "Driver refusal does not appear active")
        power.canStart = true
        power.battery = true
        session.start(.indefinite, at: 121, wallTime: wallTime)
        session.start(.minutes(15), at: 122, wallTime: wallTime)
        check(session.mode == .indefinite && session.end == nil && power.timeouts == [5,5,nil,nil], "Single lease, no deadline")
        check(session.tick(at: 121, wallTime: wallTime) && session.batteryWarning, "Warn immediately on battery")
        check(!session.tick(at: 122, wallTime: wallTime) && power.checks == 1, "Rate limit checks")
        check(!session.tick(at: 126, wallTime: wallTime) && session.batteryWarning, "No repeated alerts")
        power.battery = nil
        check(!session.tick(at: 131, wallTime: wallTime) && session.batteryWarning, "Missing sample preserves known state")
        power.battery = false
        check(!session.tick(at: 136, wallTime: wallTime) && !session.batteryWarning, "Clear warning on external power")
        power.battery = true
        check(session.tick(at: 999999, wallTime: .distantFuture) && session.mode == .indefinite, "Unplug warns and keeps running")
        power.canStop = false
        session.stop(at: 1000000)
        check(session.issue == .stopFailed && session.mode == .indefinite && power.stops == 3, "Retain handle on failed release")
        power.canStop = true
        check(!session.tick(at: 1000001, wallTime: wallTime) && power.stops == 3, "Bound retry rate")
        check(!session.tick(at: 1000015, wallTime: wallTime) && power.stops == 4 && session.mode == nil &&
              !session.batteryWarning && session.issue == nil, "Retry releases the session and clears status")
        session.start(.indefinite, at: 1000020, wallTime: wallTime)
        session.stop(at: 1000021)
        check(session.mode == nil && power.stops == 5, "Manual cancel or quit")
        print("Stay awake: \(count) checks passed (fake power driver only)")
    }
}
