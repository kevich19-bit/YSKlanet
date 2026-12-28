import Foundation

// Only a direction and a short-lived accumulator. No event, key, location, or app history.
struct ScrollGate {
    private var last = -10.0
    private var fired = -10.0
    private var x = 0.0
    private var y = 0.0
    private var consumed = false

    mutating func receive(dx: Double, dy: Double, now: Double, precise: Bool, began: Bool,
                          momentum: Bool, cancelled: Bool) -> (direction: Int, vertical: Bool)? {
        guard !momentum, !cancelled, now.isFinite, dx.isFinite, dy.isFinite else { return nil }
        if began || now < last || now - last > 0.25 {
            x = 0
            y = 0
            consumed = false
        }
        last = now
        guard !consumed, now - fired >= 0.32 else { return nil }
        x += max(-300,min(300,dx))
        y += max(-300,min(300,dy))
        let vertical = abs(y) > abs(x)
        let d = vertical ? y : x
        guard abs(d) >= (precise ? 18 : 1) else { return nil }
        consumed = true
        fired = now
        return (d < 0 ? 1 : -1,vertical)
    }
}
