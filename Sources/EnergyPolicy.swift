import Foundation

/// Frequency depends on what the user sees. This never changes the session clock,
/// export tracking, media capture, idle-sleep assertions, or alert delivery.
enum EnergyPolicy {
    struct Pointer: Equatable {
        let direct: Bool
        let detectsClicks: Bool

        func interval(resting: Bool) -> TimeInterval {
            if resting {
                if detectsClicks { return 0.030 }
                return direct ? 0.075 : 0.125
            }
            return direct ? 1.0 / 60 : 1.0 / 24
        }
        func tolerance(resting: Bool) -> TimeInterval {
            if !resting || detectsClicks { return 0.003 }
            return direct ? 0.015 : 0.025
        }
        var settle: TimeInterval { direct ? 0.25 : 0.15 }
    }
    static func shouldRefreshWindow(shown: Bool, occluded: Bool) -> Bool {
        shown && !occluded
    }
    // An inactive Home is a glanceable dashboard. Keep the menu, popover,
    // expanded island and explicit monitor on their own interactive schedules.
    static func passiveHome(visibleHome:Bool, active:Bool, quick:Bool, expanded:Bool) -> Bool {
        visibleHome && !active && !quick && !expanded
    }
    static func homeInterval(passive:Bool, menu:Bool, lowPower:Bool)->TimeInterval {
        guard passive else {return 2}
        if lowPower {return 10}
        return menu ? 4 : 6
    }
    static func routeInterval(passive:Bool, status:Bool, automatic:Bool, feedback:Bool)->TimeInterval {
        if feedback {return 0.6}
        guard status else {return 5}
        return passive && !automatic ? 6 : 2
    }
    static func meterInterval(overview: Bool, menu: Bool, island: Bool,
                              reduced: Bool, lowPower: Bool, passive:Bool=false) -> TimeInterval? {
        guard overview || menu || island else {return nil}
        if reduced {return 15}
        if overview {return homeInterval(passive:passive,menu:menu,lowPower:lowPower)}
        if menu && !lowPower {return 4}
        return 10
    }
}
