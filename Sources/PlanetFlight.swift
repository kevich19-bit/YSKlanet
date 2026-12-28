import Foundation
import CoreGraphics

/// Scene coordinates are y-up, like the unflipped window. Positions are local to the active
/// studio window. Only a direction and angular velocity survive the current event.
struct PlanetFlight {
    typealias Vector = SIMD2<Double>
    private(set) var position = Vector.zero
    private(set) var velocity = Vector.zero
    private(set) var target = Vector.zero
    var settled: Bool { position == target && velocity == .zero }

    static func bearing(point: CGPoint, center: CGPoint, in frame: CGRect) -> Vector {
        guard frame.width > 0,frame.height > 0,frame.width.isFinite,frame.height.isFinite,
              point.x.isFinite,point.y.isFinite,center.x.isFinite,center.y.isFinite,
              point.x >= frame.minX, point.x <= frame.maxX, point.y >= frame.minY, point.y <= frame.maxY else {return .zero}
        func axis(_ value: Double, _ origin: Double, _ low: Double, _ high: Double) -> Double {
            let reach = max(1,value < origin ? origin-low : high-origin)
            let slope = min(265,max(118,(high-low)*0.225))
            return min(1,max(-1,atan((value-origin)/slope)/atan(reach/slope)))
        }
        return Vector(axis(point.x,center.x,frame.minX,frame.maxX),axis(point.y,center.y,frame.minY,frame.maxY))
    }

    mutating func steer(_ aim: Vector) {
        guard aim.x.isFinite,aim.y.isFinite else { self = Self(); return }
        target = Vector(max(-1,min(1,aim.x)),max(-1,min(1,aim.y)))
    }

    /// Closed-form damped oscillator. Preserve both position and velocity on a sudden reversal.
    /// No numerical integration drift when the screen switches refresh rates.
    mutating func advance(_ dt: Double) {
        guard dt.isFinite,dt>0,!settled else {return}
        guard dt<0.7 else {land();return}
        let omega = 2*Double.pi/0.345
        let ratio = 0.815
        let a = omega*ratio
        let b = omega*sqrt(1-ratio*ratio)
        let e = exp(-a*dt)
        let c = cos(b*dt)
        let d = sin(b*dt)/b
        let x = position-target
        position = target + (x*(c+a*d) + velocity*d)*e
        velocity = (velocity*(c-a*d)-x*(omega*omega*d))*e
        if max(abs(position.x-target.x),abs(position.y-target.y)) < 0.0007,
           max(abs(velocity.x),abs(velocity.y)) < 0.014 {land()}
    }
    private mutating func land() {position=target;velocity = .zero}
}
