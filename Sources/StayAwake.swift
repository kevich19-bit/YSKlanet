import Foundation
import Observation

/// A nil timeout is explicit. No sentinel or out-of-range interval can start an unlimited session.
@MainActor
protocol StayAwakeDriver: AnyObject {
    func acquire(timeout: TimeInterval?) -> Bool
    func release() -> Bool
    func onBattery() -> Bool?
}

@MainActor @Observable
final class StayAwakeSession {
    enum Mode: Equatable {
        case minutes(Int), until(Date), indefinite
    }
    enum Issue { case invalidTime, startFailed, stopFailed }
    static let presets = [15, 30, 60, 120, 180, 360]
    private let driver: any StayAwakeDriver
    private(set) var mode: Mode?
    private(set) var issue: Issue?
    private(set) var batteryWarning = false
    private(set) var end: TimeInterval?
    @ObservationIgnored private var nextCheck = 0.0

    init(driver: any StayAwakeDriver) { self.driver = driver }

    /// Equal or earlier clock times refer to tomorrow. A missing spring-forward
    /// minute is invalid. During a repeated hour choose the first future match.
    static func nextTime(hour: Int, minute: Int, after now: Date, calendar: Calendar = .current) -> Date? {
        guard (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        let current = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let offset = hour * 60 + minute > current ? 0 : 1
        guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { return nil }
        for policy in [Calendar.RepeatedTimePolicy.first, .last] {
            if let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day,
                                        matchingPolicy: .strict, repeatedTimePolicy: policy),
               calendar.isDate(day, inSameDayAs: date), date > now { return date }
        }
        return nil
    }

    func start(_ request: Mode, at now: TimeInterval, wallTime: Date) {
        guard mode == nil else { return }
        let timeout: TimeInterval?
        switch request {
        case .minutes(let minutes):
            guard (1...360).contains(minutes) else { issue = .invalidTime; return }
            timeout = Double(minutes * 60)
        case .until(let date):
            let interval = date.timeIntervalSince(wallTime)
            // Confirm the exact displayed instant. Never roll a stale click into another day.
            guard interval > 0, interval <= 26 * 3600 else { issue = .invalidTime; return }
            timeout = interval
        case .indefinite:
            timeout = nil
        }
        guard driver.acquire(timeout: timeout) else { issue = .startFailed; return }
        mode = request
        end = timeout.map { now + $0 }
        issue = nil
        nextCheck = now
    }

    func stop(at now: TimeInterval) {
        guard mode == nil || driver.release() else {
            issue = .stopFailed
            nextCheck = now + 15
            return
        }
        mode = nil
        end = nil
        issue = nil
        batteryWarning = false
    }

    /// Returns true only on entry into the warning state. The existing app
    /// heartbeat keeps running while the panel is closed and when stats are off.
    func tick(at now: TimeInterval, wallTime: Date) -> Bool {
        guard let mode else { return false }
        if issue == .stopFailed {
            if now >= nextCheck { stop(at: now) }
            return false
        }
        if let end {
            // A wall-clock jump can shorten an "until" request, never extend it.
            if now >= end { stop(at: now) }
            else if case .until(let date) = mode, wallTime >= date { stop(at: now) }
            return false
        }
        guard mode == .indefinite, now >= nextCheck else { return false }
        nextCheck = now + 4
        guard let battery = driver.onBattery(), battery != batteryWarning else { return false }
        batteryWarning = battery
        return battery
    }
}
