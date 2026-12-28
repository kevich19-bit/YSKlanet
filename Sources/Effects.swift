import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class GlassPanel: NSPanel {
    init(level: NSWindow.Level, acceptsInput: Bool, fullscreen: Bool = false) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isFloatingPanel = true
        isMovable = false
        isRestorable = false
        animationBehavior = .none
        ignoresMouseEvents = !acceptsInput
        acceptsMouseMovedEvents = acceptsInput
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if fullscreen { collectionBehavior.insert(.fullScreenAuxiliary) }
        self.level = level
    }

    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

// One layer view is shared by the real overlay and the in-app pointer playground.
// All coordinates here are local to the view, origin at the lower left.
@MainActor
final class ParticleField: NSView {
    private var pool = [CAShapeLayer]()
    private var cursor = 0
    private var lastPulse: Double = -100
    private var linePhase=0.0
    private var weather: CAEmitterLayer?
    private var recipe: WeatherRecipe?
    private var lastPoint: CGPoint?
    private var nearEdge = false
    private var lastBurst = -1.0
    private let follower = Follower()
    private var shake = ShakeMeter()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        if let recipe, weather?.bounds.size != bounds.size { renderWeather(recipe) }
    }

    func clearPointer() {
        lastPoint = nil
        linePhase=0
        nearEdge = false
        shake = ShakeMeter()
        follower.clear()
        for layer in pool { layer.removeAllAnimations(); layer.removeFromSuperlayer() }
        pool.removeAll(keepingCapacity: true)
        cursor = 0
    }

    func setWeather(_ next: WeatherRecipe?) {
        guard recipe != next else { return }
        recipe = next
        renderWeather(next)
    }

    func followWeather(_ point: CGPoint) {
        guard recipe?.wind == .cursor, let weather else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        weather.birthRate = bounds.contains(point) ? 1 : 0
        if bounds.contains(point) { weather.emitterPosition = point }
        CATransaction.commit()
    }

    private func renderWeather(_ next: WeatherRecipe?) {
        weather?.removeFromSuperlayer()
        weather = nil
        guard let next, bounds.width > 0, bounds.height > 0, let backing = layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let emitter = CAEmitterLayer()
        next.configure(emitter, bounds: bounds)
        backing.insertSublayer(emitter, at: 0)
        weather = emitter
        CATransaction.commit()
    }

    #if EDGE_TESTS
    var emitter: CAEmitterLayer? { weather }
    var pooledLayers: Int { pool.count }
    #endif

    private static func star(radius r: CGFloat, at c: CGPoint = .zero) -> CGPath {
        let path = CGMutablePath()
        for i in 0..<8 {
            let a = .pi * Double(i) / 4
            let distance = i.isMultiple(of: 2) ? r : r * 0.30
            let point = CGPoint(x: c.x + cos(a) * distance, y: c.y + sin(a) * distance)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private func particle(path: CGPath, color: NSColor, from: CGPoint, to: CGPoint,
                          seconds: Double, ring: Bool = false, rotation: Double = 0,
                          stroke: Double = 1.6, expand: Bool = true) {
        guard let backing = layer else { return }
        let dot: CAShapeLayer
        if pool.count < 168 {
            dot = CAShapeLayer()
            pool.append(dot)
            backing.addSublayer(dot)
        } else {
            dot = pool[cursor]
            cursor = (cursor + 1) % pool.count
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.removeAllAnimations()
        dot.path = path
        dot.position = .zero
        dot.bounds = .zero
        dot.opacity = 0
        dot.fillColor = ring ? nil : color.cgColor
        dot.strokeColor = ring ? color.cgColor : nil
        dot.lineWidth = stroke
        dot.lineCap = .round
        dot.contentsScale = window?.backingScaleFactor ?? 2
        let travel = CABasicAnimation(keyPath: "position")
        travel.fromValue = from
        travel.toValue = to
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.95
        fade.toValue = 0
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = ring && expand ? 0.45 : 1
        scale.toValue = expand ? (ring ? 1.4 : 0.2) : 1
        let turn = CABasicAnimation(keyPath: "transform.rotation")
        turn.fromValue = 0
        turn.toValue = rotation
        let group = CAAnimationGroup()
        group.animations = [travel, fade, scale, turn]
        group.duration = seconds
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        dot.add(group, forKey: "flight")
        CATransaction.commit()
    }

    private func circle(_ radius: Double) -> CGPath {
        CGPath(ellipseIn: .init(x:-radius,y:-radius,width:radius*2,height:radius*2), transform:nil)
    }

    func pulse(point: CGPoint, prefs: Preferences, theme: Theme, large: Bool = false) {
        guard bounds.contains(point) else { return }
        let r = (large ? 74.0 : 19) * (0.44 + prefs.design.pointerSize)
        let color = NSColor(prefs.tint(theme))
        if large || prefs.design.clickShape == .ring {
            particle(path:circle(r),color:color,from:point,to:point,seconds:0.52,ring:true)
            if large {particle(path:circle(r*1.6),color:color,from:point,to:point,seconds:0.77,ring:true)}
            return
        }
        let base=NSColor(theme.secondary)
        switch prefs.design.clickShape {
        case .ring:break
        case .brackets,.cross:
            let brackets=prefs.design.clickShape == .brackets
            let path=CGMutablePath()
            for sign in [-1.0,1.0] {
                if brackets {
                    for side in [-1.0,1.0] {
                        path.move(to:.init(x:sign*r,y:side*r*0.50))
                        path.addLine(to:.init(x:sign*r,y:side*r))
                        path.addLine(to:.init(x:sign*r*0.50,y:side*r))
                    }
                } else {
                    path.move(to:.init(x:sign*r*0.45,y:0))
                    path.addLine(to:.init(x:sign*r*1.3,y:0))
                    path.move(to:.init(x:0,y:sign*r*0.45))
                    path.addLine(to:.init(x:0,y:sign*r*1.3))
                }
            }
            particle(path:path,color:color,from:point,to:point,seconds:0.43,ring:true,stroke:2.4)
            if !brackets {particle(path:circle(r*0.67),color:base,from:point,to:point,seconds:0.33,ring:true)}
        case .petals:
            for n in 0..<8 {
                let t=Double(n)*Double.pi/4
                let stem=CGPoint(x:cos(t)*r,y:sin(t)*r)
                let tile=CGMutablePath()
                tile.move(to:.zero)
                tile.addQuadCurve(to:stem,control:.init(x:stem.x/2-stem.y*0.36,y:stem.y/2+stem.x*0.36))
                tile.addQuadCurve(to:.zero,control:.init(x:stem.x/2+stem.y*0.36,y:stem.y/2-stem.x*0.36))
                particle(path:tile,color:n.isMultiple(of:2) ? color:base,from:point,
                         to:CGPoint(x:point.x+stem.x*1.6,y:point.y+stem.y*1.6),seconds:0.54,rotation:t/3)
            }
        case .sonar:
            for n in 0..<3 {
                let scale=0.66+Double(n)*0.43
                particle(path:circle(r*scale),color:n==1 ? base:color,from:point,to:point,
                         seconds:0.31+Double(n)*0.16,ring:true,stroke:n==2 ? 2:1.55)
            }
        }
    }

    func trail(point: CGPoint, prefs: Preferences, theme: Theme, time: Double) {
        guard bounds.contains(point) else {
            lastPoint = nil
            nearEdge = false
            shake = ShakeMeter()
            follower.clear()
            return
        }
        let d = prefs.design
        if let layer {
            follower.follow(in: layer, point: point, prefs: prefs, theme: theme, bounds: bounds,
                            scale: Double(window?.backingScaleFactor ?? 2))
        }
        let old = lastPoint ?? point
        lastPoint = point
        let edge = !bounds.insetBy(dx: 4, dy: 4).contains(point)
        if prefs.flyout && edge && !nearEdge { burst(point: point, theme: theme, prefs: prefs) }
        nearEdge = edge
        let vx = point.x - old.x
        let vy = point.y - old.y
        let delta = hypot(vx,vy)
        guard delta > 0.8 && delta < 300 else { return }
        if d.shake && shake.detect(dx: vx, at: time) { pulse(point: point, prefs: prefs, theme: theme, large: true) }
        let strength = prefs.intensity
        let color = NSColor(prefs.tint(theme))
        let speed = d.adaptive ? min(1.7, 0.72 + delta/38) : 1.0
        let size = (0.28 + d.pointerSize*1.32) * speed
        let length = 0.33 + 1.38*d.trailLength
        let initial=linePhase
        linePhase=(linePhase+delta/14).truncatingRemainder(dividingBy:2*Double.pi)
        switch prefs.pointer {
        case .off: break
        case .braid:
            let blue=NSColor(srgbRed:0.25,green:0.58,blue:1,alpha:1)
            let orange=d.accent == .theme ? NSColor(Color.solar):color
            let side=CGPoint(x:-vy/delta,y:vx/delta)
            let span=delta/14
            let points=max(2,min(22,Int((delta/3).rounded(.up))))
            for strand in 0..<2 {
                let offset=Double(strand)*Double.pi
                let path=CGMutablePath()
                for n in 0...points {
                    let f=Double(n)/Double(points)
                    let wave=sin(initial+f*span+offset)*size*8.4
                    let pos=CGPoint(x:f*vx+wave*side.x,y:f*vy+wave*side.y)
                    if n==0 {path.move(to:pos)} else {path.addLine(to:pos)}
                }
                let tint=strand==0 ? orange:blue
                particle(path:path,color:tint,from:old,to:old,seconds:0.39*length,ring:true,
                         stroke:(1.6+cos(initial+offset)*0.65)*size,expand:false)
            }
        case .nib:
            let w=(1.05+strength*3.4)*size
            let normal=CGPoint(x:-0.39*w,y:0.94*w)
            let path=CGMutablePath()
            path.move(to:normal)
            path.addLine(to:CGPoint(x:vx+normal.x,y:vy+normal.y))
            path.addLine(to:CGPoint(x:vx-normal.x,y:vy-normal.y))
            path.addLine(to:CGPoint(x:-normal.x,y:-normal.y))
            path.closeSubpath()
            particle(path:path,color:color,from:old,to:old,seconds:0.31*length,expand:false)
        case .signal:
            let step=7.0
            let gap=max(1,Int(delta/step))
            let tint=NSColor(theme.secondary)
            let path=CGMutablePath()
            for n in 0..<min(24,gap) {
                let f=Double(n)/Double(gap)
                let h=(2+abs(sin(initial*2.9+f*delta/6))*min(14,delta*0.45))*size
                let x=f*vx,y=f*vy
                path.move(to:.init(x:x-vy/delta*h,y:y+vx/delta*h))
                path.addLine(to:.init(x:x+vy/delta*h,y:y-vx/delta*h))
            }
            particle(path:path,color:sin(initial)>0 ? color:tint,from:old,to:old,seconds:0.39*length,
                     ring:true,stroke:max(1.05,1.6*size),expand:false)
        case .satellites:
            let path=CGMutablePath()
            path.move(to:.zero)
            path.addLine(to:CGPoint(x:vx,y:vy))
            particle(path:path,color:color.withAlphaComponent(0.55),from:old,to:old,seconds:0.51*length,
                     ring:true,stroke:1.2*size,expand:false)
            if time-lastPulse>=0.058 {
                lastPulse=time
                let r=(3+3*strength)*size
                particle(path:Self.star(radius:r),color:color,from:old,to:old,seconds:0.56*length,rotation:0.65)
                particle(path:circle(r*0.32),color:.white,from:old,to:old,seconds:0.47*length)
            }
        case .ember:
            let warmth=NSColor(srgbRed:1,green:0.36,blue:0.08,alpha:1)
            let n=min(3,1+Int(delta/18))
            for lane in 0..<n {
                let f=Double(lane)/Double(n)
                let base=CGPoint(x:old.x+vx*f,y:old.y+vy*f)
                let wave=sin(time*67+Double(lane)*4.2)
                let end=CGPoint(x:base.x+wave*12*size,y:base.y+(25+12*abs(wave))*size)
                let radius=(1.6+strength*1.5+wave)*size
                particle(path:circle(radius),color:wave > 0.4 ? warmth:color,from:base,to:end,
                         seconds:(0.48+0.15*wave)*length)
            }
        case .comet, .prism, .laser:
            let laser = prefs.pointer == .laser
            let count = laser ? 1 : min(7, 1 + Int(delta/5))
            let radius = (1.5 + 2.5 * strength)*size
            for i in 0..<count {
                let t = Double(i)/Double(count)
                let p = CGPoint(x: old.x + vx*t, y: old.y + vy*t)
                let hue = (time * 0.45 + t*0.026).truncatingRemainder(dividingBy: 1)
                let tint = prefs.pointer == .prism ? NSColor(calibratedHue:hue, saturation:0.63, brightness:1, alpha:1) : color
                if laser {
                    let path = CGMutablePath()
                    path.move(to:.zero)
                    path.addLine(to:.init(x:vx,y:vy))
                    particle(path:path, color:tint, from:old, to:old, seconds:0.26*length, ring:true,
                             stroke:0.95+size*2.7*strength, expand:false)
                } else {
                    particle(path:circle(radius), color:tint, from:p, to:p, seconds:(0.14+0.19*strength)*length)
                }
            }
        case .silk:
            let path = CGMutablePath()
            let wave = sin(6*time)*size*4
            path.move(to:.zero)
            path.addQuadCurve(to:.init(x:vx,y:vy),control:.init(x:vx*0.5,y:vy*0.5+wave))
            for i in 0...2 {
                let dy = Double(i-1)*3*size
                particle(path:path,color:i == 1 ? color : NSColor(theme.secondary).withAlphaComponent(0.65),
                         from:.init(x:old.x,y:old.y+dy), to:.init(x:old.x,y:old.y+dy+wave),
                         seconds:0.42*length,ring:true,stroke:i == 1 ? size*2.6 : 1,expand:false)
            }
        case .sparkles, .frost:
            let end = CGPoint(x: point.x + .random(in:-14...14)*size, y: point.y - .random(in:7...37)*size)
            let radius = Double.random(in: 3...8) * (0.5 + strength)*size
            let frost = prefs.pointer == .frost
            particle(path: frost ? WeatherRecipe.snowflake(radius: radius*1.2) : Self.star(radius:radius),
                     color: Bool.random() ? color : (frost ? .white : NSColor(theme.secondary)),
                     from:old, to:end, seconds:(0.28+0.44*strength)*length, ring:frost, rotation:1.5,
                     stroke:1.15, expand:false)
        case .ring, .bubbles:
            let bubbles = prefs.pointer == .bubbles
            guard time - lastPulse >= (bubbles ? 0.032 : 0.09) else { return }
            lastPulse = time
            let end = bubbles ? CGPoint(x:point.x + .random(in:-17...17), y:point.y + .random(in:23...56)) : point
            let r = (bubbles ? Double.random(in:3...9) : 9+12*strength)*size
            particle(path:circle(r), color:color, from:point, to:end, seconds:(bubbles ? 0.73 : 0.42)*length, ring:true)
        case .orbit:
            for i in 0...1 {
                let angle = time*12 + Double(i)*Double.pi
                let r = 12*size
                let origin = CGPoint(x:point.x+r*cos(angle),y:point.y+r*sin(angle))
                particle(path:circle((1.5+1.9*strength)*size),color:i==0 ? color : NSColor(theme.secondary),
                         from:origin,to:origin,seconds:0.32*length)
            }
        }
    }

    func burst(point: CGPoint, theme: Theme, prefs: Preferences) {
        let time = CACurrentMediaTime()
        guard time - lastBurst > 0.32 else { return }
        lastBurst = time
        let strength = prefs.intensity
        let mode = prefs.design.flight
        let tint = NSColor(prefs.tint(theme))
        let count = 10 + Int(11 * strength)
        if mode == .ripple {
            pulse(point:point,prefs:prefs,theme:theme,large:true)
            return
        }
        if mode == .classic {
            let arrow = CGMutablePath()
            arrow.move(to:.zero)
            for (x,y) in [(2,-25),(8,-18),(13,-28),(17,-26),(12,-16),(21,-15)] {
                arrow.addLine(to:CGPoint(x:x,y:y))
            }
            arrow.closeSubpath()
            let aim = CGPoint(x:point.x + (point.x > bounds.midX ? -56 : 56), y:point.y + (point.y > bounds.midY ? -69 : 69))
            particle(path:arrow, color:tint, from:point, to:aim, seconds:0.52, rotation:-0.5)
        } else if mode == .nova {
            pulse(point:point,prefs:prefs,theme:theme)
        }
        for i in 0..<count {
            let angle = Double(i)*2*Double.pi/Double(count)
            let span = Double.random(in:37...93)*(0.5+strength)*(mode == .nova ? 1.4 : 1)
            let dest = CGPoint(x:point.x + cos(angle)*span, y:point.y + sin(angle)*span - 13)
            let piece = mode == .confetti
            let color = piece ? NSColor(calibratedHue:Double(i)/Double(count),saturation:0.7,brightness:1,alpha:1)
                              : (i.isMultiple(of:2) ? tint : NSColor(theme.secondary))
            let path = piece ? CGPath(rect:.init(x:-2,y:-5,width:4,height:10),transform:nil)
                             : Self.star(radius:.random(in:3...8))
            particle(path:path,color:color,from:point,to:dest,seconds:.random(in:0.42...0.8),
                     rotation:piece ? .pi*2.4 : .pi/2)
        }
    }
}

@MainActor
final class ScreenDecorations {
    let perimeter=EdgeScreen()
    private var backdrop: GlassPanel?
    private var weatherPanel: GlassPanel?
    private var pointerPanel: GlassPanel?
    private var burstCleanup: Task<Void,Never>?
    private var ticker: Timer?
    private var previous: CGPoint?
    private var moved = 0.0
    private var primaryDown = false
    private var slow = false
    private var cadence=EnergyPolicy.Pointer(direct:false,detectsClicks:false)
    private var lastPrefs: Preferences?
    private var lastTheme: Theme?
    private var lastBounds: CGRect?
    private weak var model: EdgeModel?

    private func overlay(for frame: CGRect, level: NSWindow.Level, fullscreen: Bool) -> GlassPanel {
        let panel = GlassPanel(level: level, acceptsInput: false, fullscreen:fullscreen)
        let field = ParticleField(frame: CGRect(origin: .zero, size: frame.size))
        field.autoresizingMask = [.width, .height]
        panel.contentView = field
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        return panel
    }

    func apply(_ model: EdgeModel, screen: NSScreen) {
        self.model = model
        let prefs = model.prefs
        let frame = screen.frame
        perimeter.apply(model,screen:screen)
        let sceneChanged = model.theme != lastTheme || frame != lastBounds
        let policy=EnergyPolicy.Pointer(direct:prefs.needsPointer || prefs.design.perimeter.usesCursor ||
            (prefs.weather && prefs.design.wind == .cursor),detectsClicks:prefs.design.clickPulse)
        let changeRate = policy != cadence
        cadence=policy
        let resample = prefs != lastPrefs || sceneChanged
        let modeChange = prefs.acrossFullScreen != lastPrefs?.acrossFullScreen

        if model.running && prefs.desktop {
            if backdrop == nil || frame != lastBounds {
                backdrop?.orderOut(nil)
                let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
                let panel = GlassPanel(level: level, acceptsInput: false)
                panel.isFloatingPanel = false
                // Changing isFloatingPanel can reset the window level. Assign it last.
                panel.level = level
                let content = NSHostingView(rootView: LiveBackdrop(model: model))
                content.sizingOptions = []
                panel.contentView = content
                panel.setFrame(frame, display: true)
                panel.orderFrontRegardless()
                backdrop = panel
            }
        } else { backdrop?.orderOut(nil); backdrop = nil }

        if model.animating && prefs.weather {
            if weatherPanel == nil || frame != lastBounds || modeChange || lastPrefs?.design.plane != prefs.design.plane {
                weatherPanel?.orderOut(nil)
                let background = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopWindow)) + 2)
                let behind = prefs.design.plane == .behind
                let panel = overlay(for:frame,level:behind ? background : .floating,fullscreen:!behind && prefs.acrossFullScreen)
                if behind { panel.isFloatingPanel = false; panel.level = background }
                weatherPanel = panel
            }
            (weatherPanel?.contentView as? ParticleField)?.setWeather(WeatherRecipe(prefs, model.theme))
        } else { weatherPanel?.orderOut(nil); weatherPanel = nil }

        if model.animating && prefs.needsPointer {
            burstCleanup?.cancel()
            burstCleanup = nil
            if pointerPanel == nil || sceneChanged || modeChange {
                pointerPanel?.orderOut(nil)
                pointerPanel = overlay(for: frame, level: .init(rawValue: NSWindow.Level.statusBar.rawValue + 2),
                                       fullscreen:prefs.acrossFullScreen)
            }
            if prefs.pointer != lastPrefs?.pointer || prefs.design != lastPrefs?.design || sceneChanged {
                (pointerPanel?.contentView as? ParticleField)?.clearPointer()
                previous = nil
            }
        } else if burstCleanup == nil || !model.animating || !prefs.flyout || !prefs.island || modeChange || sceneChanged {
            burstCleanup?.cancel()
            burstCleanup = nil
            pointerPanel?.orderOut(nil)
            pointerPanel = nil
        }
        lastPrefs = prefs
        lastTheme = model.theme
        lastBounds = frame
        if !model.animating || !prefs.followsGaze { model.gaze = CGPoint(x:0.5,y:0.5) }
        if model.animating && prefs.samplesPosition {
            if ticker == nil || changeRate {
                primaryDown = prefs.design.clickPulse && NSEvent.pressedMouseButtons & 1 != 0
                setRate(idle:true)
            }
            if resample { previous = nil }
            if previous == nil { draw() }
        } else { stopTimer() }
    }

    private func stopTimer() {
        ticker?.invalidate()
        ticker = nil
        previous = nil
        primaryDown = false
    }

    private func setRate(idle: Bool) {
        ticker?.invalidate()
        slow = idle
        let timer = Timer(timeInterval:cadence.interval(resting:idle), repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.draw() }
        }
        timer.tolerance = cadence.tolerance(resting:idle)
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func draw() {
        guard let model, model.animating, model.prefs.samplesPosition, let frame = lastBounds else {
            stopTimer()
            return
        }
        let mouse = NSEvent.mouseLocation
        let now = CACurrentMediaTime()
        let field = pointerPanel?.contentView as? ParticleField
        let point = CGPoint(x:mouse.x - frame.minX, y:mouse.y - frame.minY)
        if model.prefs.design.clickPulse {
            let down = NSEvent.pressedMouseButtons & 1 != 0
            if down && !primaryDown { field?.pulse(point:point,prefs:model.prefs,theme:model.theme) }
            primaryDown = down
        }
        if mouse == previous {
            if !slow && now - moved > cadence.settle { setRate(idle: true) }
            return
        }
        previous = mouse
        moved = now
        perimeter.follow(mouse)
        if slow { setRate(idle:false) }
        if model.prefs.followsGaze {
            let center = CGPoint(x:0.5,y:0.5)
            let aim = frame.contains(mouse) ? CGPoint(x:point.x / max(frame.width,1),y:point.y / max(frame.height,1)) : center
            // The pupil travels just five points. Do not animate sub-pixel jitter.
            let delta = model.prefs.desktop && model.prefs.design.parallax ? 0.003 : 0.024
            if abs(model.gaze.x-aim.x) > delta || abs(model.gaze.y-aim.y) > delta { model.gaze = aim }
        }
        if model.prefs.weather && model.prefs.design.wind == .cursor {
            (weatherPanel?.contentView as? ParticleField)?.followWeather(point)
        }
        if model.prefs.needsPointer {
            field?.trail(point:point,prefs:model.prefs,theme:model.theme,time:now)
        }
    }

    func flyout(at global: CGPoint) {
        guard let model, model.animating, model.prefs.flyout, model.prefs.island,
              let frame = lastBounds, frame.contains(global) else { return }
        // With only island bursts enabled, no full-screen cursor panel is kept at rest.
        if pointerPanel == nil {
            pointerPanel = overlay(for:frame,level:.init(rawValue:NSWindow.Level.statusBar.rawValue + 2),
                                   fullscreen:model.prefs.acrossFullScreen)
        }
        guard let panel = pointerPanel, let field = panel.contentView as? ParticleField else { return }
        field.burst(point:panel.convertPoint(fromScreen:global),theme:model.theme,prefs:model.prefs)
        if !model.prefs.needsPointer {
            burstCleanup?.cancel()
            burstCleanup = Task { [weak self] in
                try? await Task.sleep(for:.milliseconds(950))
                guard !Task.isCancelled, let self else { return }
                self.burstCleanup = nil
                guard self.model?.prefs.needsPointer != true else { return }
                self.pointerPanel?.orderOut(nil)
                self.pointerPanel = nil
            }
        }
    }

    func stop() {
        perimeter.stop()
        burstCleanup?.cancel()
        burstCleanup = nil
        stopTimer()
        for item in [backdrop, weatherPanel, pointerPanel] { item?.orderOut(nil) }
        backdrop = nil; weatherPanel = nil; pointerPanel = nil
    }

    #if EDGE_TESTS
    var visiblePanels: [NSPanel] { [backdrop, weatherPanel, pointerPanel].compactMap { $0 } + perimeter.windows }
    var samplesCursor: Bool { ticker != nil }
    #endif
}
