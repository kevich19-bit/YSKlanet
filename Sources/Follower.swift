import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class Follower {
    private let ring = CAShapeLayer()
    private let glow = CAGradientLayer()
    private let shade = CAShapeLayer()
    private var last: DesignOptions?
    private var lastTheme: Theme?
    private var lastSize: CGSize?

    func clear() {
        for layer in [ring as CALayer, glow, shade] {
            layer.removeAllAnimations()
            layer.removeFromSuperlayer()
        }
        last = nil
        lastSize = nil
    }

    private func assemble(_ container: CALayer, _ p: Preferences, _ theme: Theme, _ rect: CGRect, _ resolution: Double) {
        clear()
        let d = p.design
        last = d
        lastTheme = theme
        lastSize = rect.size
        let color = NSColor(p.tint(theme))
        let r = 9 + d.radius*38
        if d.spotlight {
            let outer = max(rect.width, rect.height) + 32
            let hole = min(min(rect.width,rect.height)*0.46, 42 + d.spotSize*206)
            let path = CGMutablePath()
            path.addRect(CGRect(x:-outer,y:-outer,width:outer*2,height:outer*2))
            path.addEllipse(in:.init(x:-hole,y:-hole,width:hole*2,height:hole*2))
            shade.path = path
            shade.fillRule = .evenOdd
            shade.fillColor = NSColor.black.withAlphaComponent(d.shade).cgColor
            shade.contentsScale = resolution
            container.insertSublayer(shade, at: 0)
        }

        guard d.halo != .off else { return }
        if d.halo == .glow {
            let width = r*3
            glow.bounds = CGRect(x:0,y:0,width:width,height:width)
            glow.type = .radial
            glow.startPoint = CGPoint(x:0.5,y:0.5)
            glow.endPoint = CGPoint(x:1,y:1)
            glow.colors = [color.withAlphaComponent(0.09).cgColor, color.withAlphaComponent(0.5).cgColor,
                           color.withAlphaComponent(0).cgColor]
            glow.locations = [0,0.42,1]
            container.addSublayer(glow)
            return
        }

        let path = CGMutablePath()
        ring.fillColor = nil
        ring.strokeColor = color.withAlphaComponent(0.94).cgColor
        ring.lineWidth = 1.8
        ring.lineCap = .round
        ring.lineJoin = .round
        ring.contentsScale = resolution
        ring.shadowColor = NSColor.black.cgColor
        ring.shadowOpacity = 0.6
        ring.shadowRadius = 1.5
        ring.shadowOffset = .init(width:0,height:-1)

        switch d.halo {
        case .ring:
            path.addEllipse(in: .init(x:-r,y:-r,width:r*2,height:r*2))
        case .crosshair:
            for i in 0..<4 {
                let a = Double(i)*Double.pi/2
                path.move(to:.init(x:r*cos(a)*0.46,y:r*sin(a)*0.46))
                path.addLine(to:.init(x:r*1.3*cos(a),y:r*1.3*sin(a)))
            }
            path.addEllipse(in:.init(x:-r*0.68,y:-r*0.68,width:r*1.36,height:r*1.36))
        case .focus:
            for x in [-r,r] {
                for y in [-r,r] {
                    path.move(to:.init(x:x*0.43,y:y))
                    path.addLine(to:.init(x:x,y:y))
                    path.addLine(to:.init(x:x,y:y*0.43))
                }
            }
        case .satellite:
            for k in 0..<3 {
                let a = Double(k)*2*Double.pi/3
                let t = 2.4 + Double(k)*0.68
                path.addEllipse(in:.init(x:r*cos(a)-t,y:r*sin(a)-t,width:2*t,height:2*t))
            }
            ring.fillColor = color.cgColor
            let spin = CABasicAnimation(keyPath:"transform.rotation")
            spin.fromValue = 0
            spin.toValue = Double.pi*2
            spin.duration = 4
            spin.repeatCount = .infinity
            ring.add(spin, forKey:"orbit")
        case .off, .glow: break
        }
        ring.path = path
        container.addSublayer(ring)
    }

    func follow(in container: CALayer, point: CGPoint, prefs: Preferences, theme: Theme, bounds: CGRect, scale: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if last != prefs.design || theme != lastTheme || bounds.size != lastSize {
            assemble(container, prefs, theme, bounds, scale)
        }
        if shade.superlayer != nil { shade.position = point }
        if ring.superlayer != nil { ring.position = point }
        if glow.superlayer != nil { glow.position = point }
    }
}
