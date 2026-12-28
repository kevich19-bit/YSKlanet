import Foundation
import CoreGraphics

@main
struct PlanetTests {
    static func main() {
        let rect = CGRect(x:14,y:8,width:1130,height:762)
        let middle = CGPoint(x:307,y:421)
        func aim(_ x: Double,_ y: Double) -> PlanetFlight.Vector {
            PlanetFlight.bearing(point:CGPoint(x:x,y:y),center:middle,in:rect)
        }
        precondition(aim(middle.x,middle.y) == .zero)
        precondition(aim(13,318) == .zero && aim(307,776) == .zero && aim(.infinity,.nan) == .zero)
        precondition(aim(rect.maxX,rect.maxY) == SIMD2(1,1))
        precondition(aim(rect.minX,rect.minY) == SIMD2(-1,-1))
        var previous = -Double.infinity
        var n = 0
        for x in 14...1144 {
            let value = aim(Double(x),442)
            precondition(value.x>previous && value.y>0)
            previous=value.x
        }
        var slow=PlanetFlight()
        slow.steer(aim(848,225))
        var fast=slow
        for _ in 0..<4 {slow.advance(1.0/30)}
        for _ in 0..<16 {fast.advance(1.0/120)}
        for i in 0...1 {
            precondition(abs(slow.position[i]-fast.position[i])<1.0e-12)
            precondition(abs(slow.velocity[i]-fast.velocity[i])<1.0e-12)
        }
        for hz in [24,30,48,60,90,120,144] {
            for release in 0..<60 {
                var flight = PlanetFlight()
                let step = 1.0 / Double(hz)
                for i in 0..<72 {
                    let before = flight
                    let angle = Double(i * (release+1)) * 0.125
                    let next = i==release ? SIMD2(1,-1) : SIMD2(cos(angle),sin(angle))
                    flight.steer(next)
                    precondition(before.position == flight.position && before.velocity == flight.velocity)
                    flight.advance(step)
                    precondition(max(abs(flight.position.x),abs(flight.position.y))<=1.075)
                    n+=1
                }
                flight.steer(.zero)
                for _ in 0..<hz {flight.advance(step)}
                precondition(flight.settled && flight.position == .zero)
            }
        }
        slow.advance(.nan)
        slow.advance(-1)
        slow.advance(7)
        precondition(slow.position==slow.target && slow.settled)
        slow.steer(SIMD2(.infinity,.nan))
        precondition(slow.settled && slow.position == .zero)
        print("PASS Planet: \(n) interrupted targets at 7 refresh rates, bounded overshoot, stops at rest")
    }
}
