import AppKit
import QuartzCore
import SwiftUI

struct WeatherRecipe: Equatable {
    let kind: ParticleKind
    let theme: Theme
    let color: Accent
    let colored: Bool
    let customPalette: Palette?
    let wind: Wind
    let drift: Double
    let density: Double
    let size: Double
    let speed: Double
    let opacity: Double

    init(_ p: Preferences, _ theme: Theme) {
        let d = p.design
        self.theme = theme
        kind = d.particle.actual(theme)
        color = d.accent
        colored = d.colorParticles
        customPalette = theme.custom ? d.palette : nil
        wind = d.wind
        drift = d.drift
        density = p.density
        size = d.size
        speed = d.speed
        opacity = d.opacity
    }

    @MainActor
    func configure(_ layer: CAEmitterLayer, bounds: CGRect) {
        let v = wind.vector(size: bounds.size, drift: drift)
        layer.frame = bounds
        let radial = wind == .out || wind == .cursor
        layer.emitterShape = radial ? .point : (v.vertical ? .rectangle : .line)
        layer.emitterMode = v.vertical ? .volume : .surface
        layer.emitterPosition = v.source
        layer.emitterSize = v.vertical ? CGSize(width: 1, height: v.span) : CGSize(width: v.span, height: 1)
        layer.renderMode = .oldestFirst
        layer.opacity = Float(opacity)
        let short = min(bounds.height, bounds.width)
        let scale = min(1.7, max(0.53, short / 840))
        let count = min(wind == .cursor ? 140 : 730, max(46, bounds.width * bounds.height / 3900)) * density
        let rush = kind == .rain || kind == .meteors
        let lifetimeScale = radial ? 1.07 : 1.45
        var maxTime = 0.0
        layer.emitterCells = (0..<3).map { depth in
            let cell = CAEmitterCell()
            let pace = 18 + 147 * speed * speed + Double(depth)*17
            let velocity = pace * scale * (rush ? 3.2 : 1)
            let lifetime = min(wind == .cursor ? 2.8 : 95, (v.distance + 18) / velocity * lifetimeScale + 0.52)
            maxTime = max(maxTime, lifetime)
            cell.name = kind.rawValue + String(depth)
            cell.contents = sprite(depth: depth, angle: v.angle)
            cell.birthRate = Float(count / (lifetime * 2.15))
            cell.lifetime = Float(lifetime)
            cell.velocity = velocity
            cell.velocityRange = 0.20 * velocity
            cell.emissionLongitude = v.angle
            cell.emissionRange = radial ? .pi * 2 : (rush ? 0.09 : 0.42)
            cell.scale = (0.068 + 0.076 * Double(depth)) * (0.34 + 1.65 * size)
            cell.scaleRange = cell.scale * 0.36
            cell.alphaRange = 0.27
            cell.alphaSpeed = Float(-0.25 / lifetime)
            if !rush && kind != .bubbles {
                cell.spin = kind == .leaves ? 1.2 : 0.22
                cell.spinRange = 1.2
            }
            return cell
        }
        layer.beginTime = CACurrentMediaTime() - (wind == .cursor ? 0 : maxTime)
    }

    @MainActor
    func sprite(depth: Int, angle: Double) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let base = NSColor(color.rgb.map { Color(hex: $0) } ?? customPalette?.accent ?? theme.accent)
        let tint: NSColor
        if colored { tint = base }
        else {
            switch kind {
            case .snow, .rain: tint = depth == 0 ? NSColor(Color(hex: 0xb9e8ff)) : .white
            case .leaves: tint = NSColor(Color(hex: [0xff87a2,0xffd0db,0xffb3ce][depth]))
            case .hearts: tint = NSColor(Color(hex: [0xff5d7a,0xffb5c9,0xff99a6][depth]))
            case .glow: tint = NSColor(Color(hex: [0xffd791,0xfff0cc,0xffbf5c][depth]))
            default: tint = depth == 1 ? NSColor(theme.secondary) : base
            }
        }
        ctx.translateBy(x: 32, y: 32)
        ctx.setFillColor(tint.cgColor)
        ctx.setStrokeColor(tint.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(3.2)
        func circle(_ r: Double) -> CGRect { CGRect(x: -r, y: -r, width: 2*r, height: 2*r) }
        switch kind {
        case .snow:
            if depth == 0 { ctx.fillEllipse(in: circle(16)); break }
            ctx.setLineWidth(3.6)
            ctx.addPath(Self.snowflake(radius: 29))
            ctx.strokePath()
        case .glow, .dust, .automatic:
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                 colors: [tint.cgColor, tint.withAlphaComponent(0.64).cgColor, tint.withAlphaComponent(0).cgColor] as CFArray,
                 locations: [0,0.26,1]) {
                ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                       endRadius: 32, options: [])
            }
            ctx.fillEllipse(in: circle(kind == .dust ? 4 : 9))
        case .leaves:
            ctx.move(to: .init(x: -27,y:-15))
            ctx.addCurve(to: .init(x: 24,y:16), control1: .init(x:-29,y:14), control2:.init(x:9,y:34))
            ctx.addLine(to: .init(x: 17,y:8))
            ctx.addLine(to: .init(x: 29,y:7))
            ctx.addCurve(to: .init(x:-27,y:-15), control1:.init(x:24,y:-23), control2:.init(x:-1,y:-28))
            ctx.fillPath()
        case .stars:
            for i in 0..<8 {
                let a = Double(i)*Double.pi/4
                let r = i.isMultiple(of:2) ? 30.0 : 7.0
                let p = CGPoint(x: r*cos(a), y: r*sin(a))
                if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
            }
            ctx.fillPath()
        case .rain, .meteors:
            ctx.rotate(by: angle)
            ctx.setLineWidth(kind == .rain ? 2.8 : 4)
            for i in 0..<12 {
                let t = Double(i)
                ctx.setStrokeColor(tint.withAlphaComponent((t+1)/12).cgColor)
                ctx.move(to: .init(x: t*4-26,y:0))
                ctx.addLine(to: .init(x: t*4-22,y:0))
                ctx.strokePath()
            }
            if kind == .meteors { ctx.fillEllipse(in: .init(x:16,y:-6,width:12,height:12)) }
        case .bubbles:
            ctx.setFillColor(tint.withAlphaComponent(0.18).cgColor)
            ctx.fillEllipse(in: circle(27))
            ctx.strokeEllipse(in: circle(27))
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.86).cgColor)
            ctx.addArc(center:.zero, radius:20, startAngle:1.75, endAngle:2.79, clockwise:false)
            ctx.strokePath()
        case .ribbons:
            ctx.setLineWidth(11)
            ctx.move(to:.init(x:-18,y:-25))
            ctx.addCurve(to:.init(x:18,y:25), control1:.init(x:33,y:-17), control2:.init(x:-39,y:17))
            ctx.strokePath()
        case .hearts:
            ctx.move(to:.init(x:0,y:-27))
            ctx.addCurve(to:.init(x:0,y:14), control1:.init(x:-58,y:12), control2:.init(x:-17,y:42))
            ctx.addCurve(to:.init(x:0,y:-27), control1:.init(x:17,y:42), control2:.init(x:58,y:12))
            ctx.fillPath()
        }
        return ctx.makeImage()
    }

    static func snowflake(radius r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for i in 0..<6 {
            let a = Double(i)*Double.pi/3
            func p(_ x: Double, _ y: Double) -> CGPoint {
                .init(x: (x*cos(a) - y*sin(a))*r, y: (x*sin(a) + y*cos(a))*r)
            }
            path.move(to:.zero)
            path.addLine(to:p(1,0))
            path.move(to:p(0.86,-0.23))
            path.addLine(to:p(0.59,0))
            path.addLine(to:p(0.86,0.23))
        }
        return path
    }
}

struct WeatherSample: NSViewRepresentable {
    let model: EdgeModel
    func makeNSView(context: Context) -> ParticleField { ParticleField(frame:.zero) }
    func updateNSView(_ field: ParticleField, context: Context) {
        field.setWeather(model.animating && model.settingsExposed ? WeatherRecipe(model.prefs,model.theme) : nil)
    }
    static func dismantleNSView(_ view: ParticleField, coordinator: ()) { view.setWeather(nil) }
}

// A small, deterministic projection of the same particle sprites and vectors.
// It lets people preview a direction without enabling a full-screen window.
struct WeatherStage: View {
    let model: EdgeModel
    @State private var anchor:CGPoint?
    @State private var origin = Date()

    var body: some View {
        let recipe = WeatherRecipe(model.prefs,model.theme)
        let angle = recipe.wind.vector(size:.init(width:640,height:190),drift:recipe.drift).angle
        let images = (0..<3).compactMap { recipe.sprite(depth:$0,angle:angle) }
        let play = model.animating && model.settingsExposed
        #if EDGE_PREVIEWS
        let fixed: Double? = model.previewTime
        #else
        let fixed: Double? = nil
        #endif
        TimelineView(.animation(minimumInterval:1.0/24.0,paused:!play || fixed != nil)) { time in
            let now = fixed ?? (play ? time.date.timeIntervalSince(origin) : 0)
            Canvas { c,s in
                guard images.count == 3 else { return }
                let sprites = images.map { c.resolve(Image(decorative:$0, scale:1)) }
                let count = max(10,Int(130*recipe.density))
                for i in 0..<count {
                    let p = ParticlePreview.point(index:i,time:now,in:s,wind:recipe.wind,drift:recipe.drift,
                                                  speed:recipe.speed,anchor:anchor)
                    let depth = i % 3
                    let r = (2.9 + Double(depth)*3.1)*(0.33 + 1.15*recipe.size)
                    c.opacity = recipe.opacity * (depth == 0 ? 0.62 : 0.98)
                    c.draw(sprites[depth],in:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
                }
            }
        }
        .onContinuousHover { phase in
            guard recipe.wind == .cursor else { return }
            if case .active(let point) = phase { anchor = point } else { anchor = nil }
        }
        .accessibilityHidden(true)
    }
}
