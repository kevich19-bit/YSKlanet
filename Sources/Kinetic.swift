import SwiftUI
import AppKit
import QuartzCore

/// Only three planes move. Hand their transforms to the window server so a
/// static background doesn't keep SwiftUI on a per-frame animation clock.
struct KineticArt: View {
    let theme: Theme
    let moving: Bool
    let speed: Double

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<4) { index in
                    if moving && index != 0 {
                        DriftPlane(theme:theme, index:index, speed:speed)
                            .frame(width:geo.size.width,height:geo.size.height)
                    } else {
                        ArtPlane(theme:theme,index:index)
                    }
                }
            }
        }
        .clipped()
    }
}

private struct DriftPlane:NSViewRepresentable {
    let theme:Theme
    let index:Int
    let speed:Double
    func makeNSView(context:Context)->PlaneView { PlaneView(theme:theme,index:index,speed:speed) }
    func updateNSView(_ view:PlaneView,context:Context) {view.update(theme:theme,index:index,speed:speed)}
    static func dismantleNSView(_ view:PlaneView,coordinator:()) {view.stop()}
}

@MainActor private final class PlaneView:NSView {
    private let surface:NSHostingView<ArtPlane>
    private var speed:Double
    private var index:Int
    private var theme:Theme
    private var animatedSize:CGSize = .zero
    private static let key="studio.ysk.drift"
    init(theme:Theme,index:Int,speed:Double) {
        self.theme=theme;self.index=index;self.speed=speed
        surface=NSHostingView(rootView:ArtPlane(theme:theme,index:index))
        super.init(frame:.zero)
        wantsLayer=true
        surface.sizingOptions=[]
        surface.wantsLayer=true
        surface.layer?.masksToBounds=false
        addSubview(surface)
    }
    required init?(coder:NSCoder){nil}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override var isFlipped:Bool {true}

    func update(theme:Theme,index:Int,speed:Double) {
        guard theme != self.theme || index != self.index || speed != self.speed else {return}
        self.theme=theme;self.index=index;self.speed=speed
        surface.rootView=ArtPlane(theme:theme,index:index)
        stop();needsLayout=true
    }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow !== window {
            NotificationCenter.default.removeObserver(self,name:NSWindow.didChangeOcclusionStateNotification,object:window)
            stop()
        }
        super.viewWillMove(toWindow:newWindow)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            NotificationCenter.default.addObserver(self,selector:#selector(refresh),
                name:NSWindow.didChangeOcclusionStateNotification,object:window)
            refresh()
        }
    }
    override func viewDidHide() {super.viewDidHide();stop()}
    override func viewDidUnhide() {super.viewDidUnhide();refresh()}
    override func layout() {
        super.layout()
        if surface.frame != bounds {surface.frame=bounds}
        refresh()
    }
    func stop() {
        if animatedSize != .zero {surface.layer?.removeAnimation(forKey:Self.key)}
        animatedSize = .zero
    }
    @objc private func refresh() {
        guard let window,window.occlusionState.contains(.visible),!isHiddenOrHasHiddenAncestor,
              bounds.width>0,bounds.height>0,let layer=surface.layer else {stop();return}
        guard animatedSize != bounds.size || layer.animation(forKey:Self.key)==nil else {return}
        animatedSize=bounds.size
        let sign:CGFloat=index.isMultiple(of:2) ? 1 : -1
        let x=sign*bounds.width*(index==1 ? 0.044:0.029)
        let y=sign*bounds.height*(index==2 ? 0.043:0.018)
        let drift=CABasicAnimation(keyPath:"transform")
        // The plane must cover the viewport at both extrema.
        func pose(_ dx:CGFloat,_ dy:CGFloat)->NSValue {
            NSValue(caTransform3D:CATransform3DScale(CATransform3DMakeTranslation(dx,dy,0),1.115,1.105,1))
        }
        drift.fromValue=pose(-x,-y)
        drift.toValue=pose(x,y)
        drift.duration=(5+2.7*Double(index))/(speed*1.8+0.15)
        drift.autoreverses=true
        drift.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
        drift.repeatCount = .infinity
        layer.add(drift,forKey:Self.key)
    }
}

private struct ArtPlane: View {
    let theme: Theme
    let index: Int
    var body: some View {
        Canvas(opaque: index == 0) { ctx, s in
            switch theme {
            case .plasma: silk(&ctx, s)
            case .eclipse: eclipse(&ctx, s)
            case .tide: tides(&ctx, s)
            case .dune: dunes(&ctx, s)
            default: break
            }
        }
    }

    private func fill(_ c: inout GraphicsContext, _ size: CGSize, _ colors: [Int]) {
        let gradient = Gradient(colors: colors.map { Color(hex: $0) })
        c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(gradient,
            startPoint: .zero, endPoint: .init(x: size.width * 0.18, y: size.height)))
    }

    private func light(_ c: inout GraphicsContext, _ p: CGPoint, _ r: Double, _ colors: [Color]) {
        let rect = CGRect(x: p.x-r, y: p.y-r, width: r*2, height: r*2)
        c.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: colors), center: p,
                                                          startRadius: 0, endRadius: r))
    }

    private func stars(_ c: inout GraphicsContext, _ s: CGSize, amount: Int) {
        for i in 1...amount {
            let f = Double(i)
            let x = (sin(18.47 * f) * 984.27).magnitude.truncatingRemainder(dividingBy: 1) * s.width
            let y = (cos(35.43 * f) * 1272.33).magnitude.truncatingRemainder(dividingBy: 1) * s.height
            let r = max(0.35, s.width * (i.isMultiple(of: 19) ? 0.0014 : 0.00055))
            let alpha = 0.28 + 0.59 * abs(cos(f * 3.125))
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(alpha)))
        }
    }

    private func silk(_ c: inout GraphicsContext, _ s: CGSize) {
        let w = s.width, h = s.height
        if index == 0 {
            fill(&c, s, [0x080d20,0x100b23,0x040411])
            light(&c, .init(x: w*0.70, y: h*0.47), w*0.62, [Color(hex: 0x392366), .clear])
            stars(&c, s, amount: 140)
            return
        }
        let palette = [[0x232768,0xb578ff,0xfb9bbe], [0xfe81ff,0x6235ff,0x53d9ff], [0x71fffc,0x9095ff,0xf5c1ff]][index-1]
        let z = Double(index) * 0.085
        for n in 0...46 {
            let a = Double(n) / 46
            var p = Path()
            p.move(to: .init(x: -w*0.04, y: h*(0.78-z + 0.33*a)))
            p.addCurve(to: .init(x: w*1.04, y: h*(0.07 + 0.61*a - z*0.25)),
                       control1: .init(x: w*(0.22+z), y: h*(-0.55 + 1.5*z + 0.75*a)),
                       control2: .init(x: w*(0.55+0.38*a), y: h*(1.73 - z - 1.21*a)))
            let opacity = (n.isMultiple(of: 12) ? 0.75 : 0.27) * (1 - 0.73*a)
            let gradient = Gradient(colors: palette.map { Color(hex: $0).opacity(opacity) })
            c.stroke(p, with: .linearGradient(gradient, startPoint: .zero, endPoint: .init(x: w, y: h*0.6)),
                     lineWidth: max(0.45, w * (n == 0 ? 0.0017 : 0.00067)))
        }
    }

    private func eclipse(_ c: inout GraphicsContext, _ s: CGSize) {
        let w = s.width, h = s.height
        let center = CGPoint(x: w*0.67, y: h*0.46)
        let r = min(w*0.22, h*0.35)
        switch index {
        case 0:
            fill(&c,s,[0x030617,0x161225,0x070b16])
            stars(&c, s, amount: 360)
        case 1:
            light(&c, center, r*2.7, [Color(hex: 0xffecb6), Color(hex: 0xfa682f).opacity(0.6), .clear])
            light(&c, .init(x: center.x+r*0.64, y: center.y-r*0.59), r*0.94,
                  [.white, Color(hex: 0xffcb71).opacity(0.76), .clear])
        case 2:
            let disk = Path(ellipseIn: .init(x: center.x-r, y: center.y-r, width: 2*r, height: 2*r))
            c.fill(disk, with: .linearGradient(Gradient(colors: [Color(hex: 0x311620),Color(hex: 0x060817), .black]),
                                             startPoint: .init(x: center.x+r, y: center.y-r),
                                             endPoint: .init(x: center.x, y: center.y+r)))
            c.stroke(disk, with: .linearGradient(Gradient(colors: [.white,Color(hex: 0xffad5d), .clear]),
                                               startPoint: .init(x: center.x+r*0.64, y: center.y-r*0.78),
                                               endPoint: .init(x: center.x-r*0.6, y: center.y+r*0.8)),
                     lineWidth: max(1,r*0.016))
        default:
            c.translateBy(x: center.x, y: center.y)
            c.rotate(by: .degrees(-21))
            for n in 0...6 {
                let v = 1.42 + Double(n)*0.065
                let orbit = Path(ellipseIn: .init(x: -r*v, y: -r*0.23*v, width: r*v*2, height: r*0.46*v))
                c.stroke(orbit, with: .color(Color(hex: 0xffdbac).opacity(n == 2 ? 0.62 : 0.19)),
                         lineWidth: max(0.5,r*0.003))
            }
            light(&c, .init(x: r*1.55, y: 0), r*0.12, [.white,Color(hex: 0xff8e43),.clear])
        }
    }

    private func tides(_ c: inout GraphicsContext, _ s: CGSize) {
        let w = s.width, h = s.height
        if index == 0 {
            fill(&c, s, [0x030e22,0x165578,0x8af7ec])
            light(&c, .init(x: w*0.74, y: h*0.21), h*0.64, [Color(hex: 0x81edff).opacity(0.8),.clear])
            stars(&c, s, amount: 70)
            return
        }
        let y = h * (0.25 + 0.135*Double(index))
        let hues = [[0x38f5ea,0x106589],[0x00b8c5,0x05244c],[0x067392,0x00091b]][index-1]
        for n in 0..<18 {
            let depth = Double(n) / 18
            var p = Path()
            p.move(to: .init(x: 0, y: y - 0.04*h + depth*h*0.22))
            p.addCurve(to: .init(x: w, y: y + depth*h*0.18),
                       control1: .init(x: w*0.44, y: y+h*(0.53 - depth*0.33)),
                       control2: .init(x: w*(0.57+0.1*depth), y: y+h*(-0.52 + depth*0.7)))
            if n == 0 {
                p.addLine(to: .init(x: w, y: h))
                p.addLine(to: .init(x: 0, y: h))
                p.closeSubpath()
                c.fill(p, with: .linearGradient(Gradient(colors: hues.map { Color(hex: $0) }),
                        startPoint: .init(x: w*0.5,y:y-h*0.16), endPoint: .init(x: w*0.6,y:h)))
            }
            c.stroke(p, with: .color(.white.opacity(n == 0 ? 0.62 : 0.18*(1-depth))), lineWidth: max(0.45,w*0.00068))
        }
    }

    private func dunes(_ c: inout GraphicsContext, _ s: CGSize) {
        let w = s.width, h = s.height
        if index == 0 {
            fill(&c,s,[0x563652,0xfe8561,0xffcf88,0x88274b])
            let p = CGPoint(x:w*0.74,y:h*0.38)
            let r = min(w*0.14,h*0.20)
            light(&c,p,r*2.6,[.white,.yellow.opacity(0.3),.clear])
            c.fill(Path(ellipseIn: .init(x:p.x-r,y:p.y-r,width:2*r,height:2*r)), with: .color(Color(hex:0xffe6ac)))
            return
        }
        let hues = [[0xffb05e,0xb03337],[0xe56438,0x5b1739],[0x7d293a,0x190f27]][index-1]
        let y = 0.36 + Double(index)*0.12
        let a = index == 2 ? -0.37 : 0.29
        var p = Path()
        p.move(to: .init(x: 0, y: h*(y-a*0.38)))
        p.addCurve(to: .init(x: w, y: h*(y+a*0.10)),
                   control1: .init(x: w*0.28, y: h*(y+a*1.68)),
                   control2: .init(x: w*0.6, y: h*(y-a*1.16)))
        p.addLine(to: .init(x: w, y: h))
        p.addLine(to: .init(x: 0, y: h))
        p.closeSubpath()
        c.fill(p, with: .linearGradient(Gradient(colors: hues.map { Color(hex:$0) }),
               startPoint: .init(x: w*0.72,y:h*(y-0.1)), endPoint: .init(x:w*0.64,y:h*(y+0.25))))
        c.stroke(p, with: .color(Color(hex:0xffcd86).opacity(0.83)), lineWidth: max(0.7,w*0.0012))
    }
}

private struct Aperture: AnimatableModifier {
    nonisolated var progress: Double
    let radial: Bool
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let d = hypot(w, h) * progress
                if radial {
                    Circle().frame(width: d, height: d).position(x: w/2, y: h/2)
                } else {
                    Rectangle().frame(width: w * progress, height: h)
                }
            }
        }
    }
}

extension SceneTransition {
    var effect: AnyTransition {
        switch self {
        case .instant: return .identity
        case .dissolve: return .opacity
        case .slide: return .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
        case .reveal, .iris:
            return .asymmetric(insertion: .modifier(active: Aperture(progress: 0, radial: self == .iris),
                                                     identity: Aperture(progress: 1, radial: self == .iris)),
                               removal: .opacity)
        }
    }
}

struct SceneArt: View {
    let theme: Theme
    let design: DesignOptions
    var motion = false
    var body: some View {
        Landscape(theme: theme, motion: motion, speed: design.liveSpeed, palette:design.palette)
            .saturation(design.finish == .noir ? 0 : 1)
            .overlay {
                switch design.finish {
                case .warm: Color(hex:0xff973d).opacity(0.21).blendMode(.overlay)
                case .cool: Color(hex:0x57b8ff).opacity(0.24).blendMode(.overlay)
                default: EmptyView()
                }
            }
            .overlay(Color.black.opacity(design.dim))
    }
}

struct LiveBackdrop: View {
    let model: EdgeModel
    var preview = false
    var body: some View {
        let d = model.prefs.design
        let motion = model.animating && (!preview || model.settingsExposed)
        let transition: SceneTransition = motion ? d.transition : .instant
        ZStack {
            GeometryReader { geo in
                let depth = motion && d.parallax && !preview ? 0.07 * d.depth : 0
                let gaze = depth == 0 ? CGPoint(x:0.5,y:0.5) : model.gaze
                ZStack {
                    SceneArt(theme:model.theme,design:d,motion:motion)
                        .scaleEffect(1+depth)
                        .offset(x:(0.5-gaze.x)*geo.size.width*depth,y:(gaze.y-0.5)*geo.size.height*depth)
                        .animation(depth > 0 ? .easeOut(duration:0.26) : nil,value:gaze)
                        .id(model.theme)
                        .transition(transition.effect)
                }
            }
        }
        .clipped()
        .animation(transition == .instant ? nil : .easeInOut(duration: d.transitionTime), value: model.theme)
    }
}
