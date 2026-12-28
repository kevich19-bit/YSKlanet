import Foundation
import CoreGraphics

@main
struct EdgeChecks {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ label: String, line: UInt = #line) {
            guard condition else { fatalError("FAIL line \(line): \(label)") }
            count += 1
        }
        designTests { check($0,$1) }
        projectTests { check($0,$1) }
        let base = Preferences()
        let encoded = try? JSONEncoder().encode(base)
        check(Preferences.decode(encoded) == base, "round trip")
        check(Preferences.decode(nil) == nil, "missing settings")
        check(Preferences.decode(Data(repeating: 65, count: 4097)) == nil, "bounded input")
        check(Preferences.decode(Data("{}".utf8)) == nil, "partial settings")
        check(Preferences.decode(Data([0xFF, 0xFE])) == nil, "unsupported bytes")
        var dirty = base
        dirty.focusMinutes = Int.max
        dirty.density = -24
        dirty.hoverDelay = .infinity
        dirty.intensity = .nan
        dirty.sanitize()
        check(dirty.focusMinutes == 180 && dirty.density == 0.1, "upper/lower limit")
        check(dirty.hoverDelay == 0.28 && dirty.intensity == 0.65, "finite inputs")
        dirty.focusMinutes = Int.min
        dirty.density = 500
        let decoded = Preferences.decode(try? JSONEncoder().encode(dirty))
        check(decoded?.focusMinutes == 1 && decoded?.density == 1, "persisted bounds")
        if let encoded, let json = String(data: encoded, encoding: .utf8) {
            let replaced = json.replacingOccurrences(of: "onyx", with: "missing-theme")
            check(Preferences.decode(Data(replaced.utf8)) == nil, "closed set of themes")
        }
        for month in 1...12 {
            for day in 1...31 {
                let theme = Theme.seasonal(month: month, day: day)
                if (month == 1 && (6...7).contains(day)) || (month == 12 && (20...25).contains(day)) {
                    check(theme == .christmas, "Christmas")
                } else if (month == 12 && day > 25) || (month == 1 && day <= 10) {
                    check(theme == .newyear, "New Year")
                } else if (3...5).contains(month) { check(theme == .sakura, "spring") }
                else { check(theme == .aurora, "rest of year") }
            }
        }
        for theme in Theme.allCases {
            var settings = base
            settings.select(theme)
            check(!settings.calendar && settings.resolved(on: .now) == theme, "manual selection")
            check(theme.moving(Theme.allCases.count) == theme && theme.moving(-1).next == theme, "theme cycle")
        }
        var timer = SessionTimer()
        check(timer.mode == .countdown && timer.seconds(1_000) == 1_500, "default timer")
        timer.reset(minutes: 1)
        timer.toggle(12.5)
        check(timer.seconds(12.9) == 60, "fractional start")
        check(timer.seconds(17.5) == 55, "synchronous clock")
        timer.toggle(23)
        check(timer.phase == .paused && timer.seconds(1500) == 50, "paused")
        timer.toggle(1500)
        check(timer.seconds(1549.49) == 1, "resume fractional")
        check(timer.tick(1549.5) && timer.phase == .finished, "exact completion")
        check(!timer.tick(3000), "event once")
        timer.toggle(4000)
        check(timer.phase == .running && timer.seconds(4000) == 60, "restart")
        check(timer.tick(7000) && timer.progress(7000) == 1, "sleep/wake")
        timer.reset(minutes: Int.max)
        check(timer.length == 10800, "duration bound")
        timer.reset(minutes: Int.min, mode: .stopwatch)
        timer.toggle(5)
        check(timer.seconds(60) == 55, "stopwatch")
        timer.toggle(60.5)
        timer.toggle(80)
        check(timer.seconds(85) == 60, "stopwatch resume")
        check(timer.tick(600000), "stopwatch ceiling")
        var active=SessionTimer()
        check(active.checkpoint(at:5)==nil,"No saved state for an idle timer")
        active.toggle(2)
        var resumed=SessionTimer()
        check(resumed.recover(active.checkpoint(at:3.4),minutes:25) && resumed.phase == .paused && resumed.seconds(99_000)==1499,"Paused after relaunch at 24:59")
        resumed.toggle(900)
        check(resumed.seconds(901)==1498,"Count only new elapsed time on resume")
        check(!resumed.recover(active.checkpoint(at:3.4),minutes:20) && resumed.phase == .running,"Reject an earlier duration without mutating state")
        check(active.checkpoint(at:1502)==nil && active.checkpoint(at:.nan)==nil,"An expired or non-finite timer is not stored")
        active.reset(minutes:7,mode:.stopwatch);active.toggle(0);active.toggle(8700)
        check(resumed.recover(active.checkpoint(at:8999),minutes:7) && resumed.seconds(0)==8700 && resumed.mode == .stopwatch && resumed.phase == .paused,"Stopwatch carries its own elapsed amount")
        let invalid:[SessionTimer.Checkpoint]=[
            .init(version:99,stopwatch:false,minutes:25,spent:3),
            .init(version:1,stopwatch:false,minutes:0,spent:0),
            .init(version:1,stopwatch:false,minutes:181,spent:2),
            .init(version:1,stopwatch:true,minutes:25,spent:359999),
            .init(version:1,stopwatch:false,minutes:25,spent:1500),
            .init(version:1,stopwatch:false,minutes:25,spent:-0.01)]
        for bad in invalid {check(!resumed.recover(try? JSONEncoder().encode(bad),minutes:bad.minutes),"Reject invalid checkpoint \(bad)")}
        check(!resumed.recover(Data(repeating:1,count:257),minutes:25),"Reject oversized checkpoint")
        check(SessionTimer.format(359999) == "99:59:59", "long time")
        check(SessionTimer.format(-1) == "00:00", "negative time")
        check(SessionTimer.format(59) == "00:59", "last minute")
        check(SessionTimer.format(3600) == "01:00:00", "hour")
        let first = ProcessorTicks(user: 1, system: 3, idle: 5, nice: 0)
        check(first.percent(since: first) == nil, "no CPU interval")
        let second = ProcessorTicks(user: 2, system: 4, idle: 7, nice: 0)
        check(second.percent(since: first) == 50, "CPU math")
        let wrap = ProcessorTicks(user: .max, system: 3, idle: 3, nice: 0)
        check(first.percent(since: wrap) == 50, "natural counter wrap")

        let plan = TryOn(prefs: base, now: 50)
        check(plan.proposed.pointer == .sparkles && plan.proposed.weather && plan.proposed.desktop, "preview effect set")
        check(plan.remaining(at: 50) == 20 && plan.remaining(at: 69.99) == 1, "preview timer")
        check(plan.remaining(at: 70) == 0 && plan.remaining(at: 500) == 0, "preview timeout")
        check(plan.restored(plan.proposed) == base, "preview rollback")
        var changed = plan.proposed
        changed.select(.sakura)
        changed.focusMinutes = 77
        let restored = plan.restored(changed)
        check(restored.selected == .sakura && restored.focusMinutes == 77 && !restored.desktop, "only roll back temporary effects")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let leapDay = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29)) else {
            fatalError("no date available")
        }
        let leap = MonthGrid(today: leapDay, offset: 0, zone: calendar.timeZone)
        check(leap.today == 29 && leap.dayNumbers[3] == 1 && leap.dayNumbers[31] == 29, "leap day and Monday origin")
        let common = MonthGrid(today: leapDay, offset: 12, zone: calendar.timeZone)
        check(common.year == 2025 && common.today == nil && common.dayNumbers.max() == 28, "non-leap February")
        for offset in -120...120 {
            let grid = MonthGrid(today: leapDay, offset: offset, zone: calendar.timeZone)
            let expected = calendar.range(of: .day, in: .month, for: grid.start)?.count ?? 0
            check(grid.dayNumbers.count == 42 && grid.dayNumbers.filter({$0 > 0}) == Array(1...expected), "complete month")
            let first = grid.dayNumbers.firstIndex(of: 1) ?? 100
            check((first + 1) % 7 + 1 == calendar.component(.weekday, from: grid.start), "calendar weekday")
        }

        var scenarios = 0
        for width in [800, 1280, 1440, 1512, 1728, 2560, 3840] {
            for x in [-width, 0, width] {
                for top in [0.0, 32, 38] {
                    let bounds = CGRect(x: x, y: -340, width: width, height: 900)
                    let geometry = DisplayGeometry(bounds: bounds, safeTop: top, menuHeight: max(24, top),
                                                   cameraGap: top == 0 ? 0 : 202, cameraX: bounds.midX)
                    for size in Scale.allCases {
                        for companion in [true, false] {
                            for position in Position.allCases {
                                let compact = geometry.layout(position: position, scale: size, expanded: false, companion: companion)
                                let open = geometry.layout(position: position, scale: size, expanded: true, companion: companion)
                                check(bounds.contains(compact.frame) && bounds.contains(open.frame), "inside screen")
                                check(open.frame.maxY == compact.frame.maxY, "fixed top")
                                check(open.frame.width >= compact.frame.width && open.frame.height > compact.frame.height, "expansion")
                                if top == 0 || (companion && position == .automatic) || position == .floating || position == .right {
                                    check(open.floating && open.frame.maxY < bounds.maxY - max(24, top), "avoid menu")
                                } else {
                                    check(!open.floating && open.frame.maxY == bounds.maxY, "attach to camera")
                                    check(compact.frame.width >= geometry.cameraGap + 150, "clear camera")
                                }
                                scenarios += 1
                            }
                        }
                    }
                }
            }
        }
        print("PASS Core: \(count) checks; \(scenarios) display configurations")
    }
}
