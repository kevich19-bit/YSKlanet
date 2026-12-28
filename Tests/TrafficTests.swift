import Foundation

// This executable is linked only to the pure monitor model. No application services.
@main @MainActor
enum TrafficTests {
    static func until(_ ready: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by:.seconds(3))
        while !ready() {
            precondition(ContinuousClock.now < deadline, "State transition timed out")
            try? await Task.sleep(for:.milliseconds(1))
        }
    }

    static func main() async {
        let a = TrafficCounts(tcp4:2, tcp6:1, udp4:1, udp6:3, links:["en0","lo0"], partial:false)
        let b = TrafficCounts(tcp4:0, tcp6:0, udp4:1, udp6:0, links:["—"], partial:true)
        let none = TrafficCounts(tcp4:0, tcp6:0, udp4:0, udp6:0, links:[], partial:false)
        let roster:[(Int32,String)] = [(100,"Alpha"),(200,"Beta"),(300,"Gamma"),(400,"Delta")]
        let mixed = TrafficSnapshot(roster:roster, readings:[100:b,200:none,300:a,500:a])
        precondition(mixed.complete == 2 && mixed.limited == 2 && mixed.skipped == 0)
        precondition(mixed.rows.map(\.id) == [100,300])
        precondition(mixed.rows[0].title == "Alpha *" && mixed.rows[0].spoken(true).contains("неполные"))
        precondition(mixed.rows[0].spoken(false).contains("partial") && mixed.rows[1].interfaces == "en0 · lo0")
        precondition(mixed.rows[1].counts.total == 7 && mixed.rows[1].title == "Gamma")
        let over = TrafficSnapshot(roster:(0..<60).map {(Int32($0), "App")}, readings:[46:a,47:a,48:a])
        precondition(over.rows.map(\.id) == [46,47] && over.skipped == 12 && over.limited == 46)
        let denied = TrafficSnapshot(roster:roster, readings:[:])
        precondition(denied.rows.isEmpty && denied.limited == 4 && denied.complete == 0)
        let quiet = TrafficSnapshot(roster:[(101,"Quiet")], readings:[101:none])
        precondition(quiet.rows.isEmpty && quiet.complete == 1 && quiet.limited == 0)

        let monitor = TrafficMonitor()
        precondition(!monitor.live && monitor.snapshot == nil)
        var pending: CheckedContinuation<TrafficSnapshot?,Never>?
        var resumed = false
        monitor.start {
            let result = await withCheckedContinuation {pending = $0}
            resumed = true
            return result
        }
        await until {pending != nil}
        monitor.start {preconditionFailure("Duplicate scan")}
        precondition(monitor.live && monitor.snapshot == nil)
        monitor.stop()
        precondition(!monitor.live && monitor.snapshot == nil)
        monitor.start {mixed}
        await until {monitor.snapshot == mixed}
        pending?.resume(returning:denied)
        await until {resumed}
        await Task.yield()
        precondition(monitor.live && monitor.snapshot == mixed, "Stale result overwrote current session")
        monitor.stop()
        monitor.stop()
        precondition(!monitor.live && monitor.snapshot == nil)
        monitor.start {nil}
        await until {!monitor.live}
        precondition(monitor.snapshot == nil)
        var cycles = 0
        monitor.start {
            cycles += 1
            return cycles == 1 ? mixed : denied
        }
        await until {monitor.snapshot == mixed}
        let next = ContinuousClock.now.advanced(by:.seconds(5))
        while monitor.snapshot != denied {
            precondition(ContinuousClock.now < next, "No automatic refresh")
            try? await Task.sleep(for:.milliseconds(50))
        }
        precondition(cycles == 2 && monitor.snapshot?.rows.isEmpty == true)
        monitor.stop()
        monitor.start {preconditionFailure("Cancelled before first read")}
        monitor.stop()
        await Task.yield()
        precondition(!monitor.live && monitor.snapshot == nil)
        print("PASS · traffic model · fixture-only visibility, limits, labels, cancellation and restart")
    }
}
