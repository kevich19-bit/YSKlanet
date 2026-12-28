import SwiftUI
import AppKit
import Metal
import QuartzCore

struct OrbitArt: View {
    let model: EdgeModel
    var selection:StudioMark?=nil
    var reacts:Bool?=nil
    private var mark:StudioMark {selection ?? model.mark}
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Group {
            if mark == .quiet {
                EmptyView()
            } else if animate {
                LivePlanet(mark:mark).id(mark).aspectRatio(1,contentMode:.fit)
            } else {
                StudioEmblem(mark:mark)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
    private var animate: Bool {
        #if EDGE_PREVIEWS
        // Off-screen reference sheets use the exact neutral pose from the shared shader.
        false
        #else
        model.settingsExposed && model.animating && !reduced && (model.deskSheet == nil || (model.deskSheet == .identity && selection != nil)) && (reacts ?? model.prefs.globeFollows)
        #endif
    }
}

struct StudioEmblem:View {
    let mark:StudioMark
    var compact=false
    var body:some View {
        if mark == .quiet {
            EmptyView()
        } else {
            let resource=mark.asset+(compact && mark.isMatrix ? "Small":"")
            Image(nsImage:Images.image(resource)).resizable().scaledToFit().accessibilityHidden(true)
        }
    }
}

private struct LivePlanet: NSViewRepresentable {
    let mark:StudioMark
    func makeNSView(context: Context) -> PlanetViewport { PlanetViewport(frame:.zero,mark:mark) }
    func updateNSView(_ view: PlanetViewport, context: Context) {}
    static func dismantleNSView(_ view: PlanetViewport, coordinator: ()) {view.disconnect()}
}

@MainActor
final class PlanetViewport: NSView {
    // The expensive compile only runs once, off the UI thread, after first interaction.
    private static let renderer = Task.detached(priority: .userInitiated) { try? PlanetMetal() }
    private static let matrixRenderer = Task.detached(priority:.userInitiated){try? MatrixScene()}
    private var matrix:MatrixScene?
    private var depth:MTLTexture?
    private let mark:StudioMark
    private var ready:Bool {mark.isMatrix ? matrix != nil:engine != nil}
    private let still = CALayer()
    private var surface: CAMetalLayer?
    private var engine: PlanetMetal?
    private var pending: Task<Void,Never>?
    private var failed = false
    private var display: CADisplayLink?
    private var flight = PlanetFlight()
    private weak var content: NSView?
    private var area: NSTrackingArea?
    private var lastTime: CFTimeInterval = 0
    private let slots = DispatchSemaphore(value:2)

    init(frame:NSRect,mark:StudioMark = .orbit) {
        self.mark=mark
        super.init(frame:frame)
        wantsLayer = true
        layer?.masksToBounds = true
        still.contents = Images.image(mark.asset).cgImage(forProposedRect:nil,context:nil,hints:nil)
        still.contentsGravity = .resizeAspect
        layer?.addSublayer(still)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window {disconnect()}
        super.viewWillMove(toWindow:newWindow)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else {return}
        let center = NotificationCenter.default
        for n in [NSWindow.didResignKeyNotification,NSWindow.didBecomeKeyNotification,
                  NSWindow.didChangeOcclusionStateNotification,NSWindow.willCloseNotification,
                  NSWindow.didMiniaturizeNotification,NSWindow.didDeminiaturizeNotification] {
            center.addObserver(self,selector:#selector(changed(_:)),name:n,object:window)
        }
        attach()
    }
    override func layout() {
        super.layout()
        attach()
        let frame = square
        let changed = still.frame != frame
        instantly { still.frame = frame }
        if changed { resizeMetal(); refresh() }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resizeMetal()
        refresh()
    }
    private var square: CGRect {
        let n = min(bounds.width,bounds.height)
        return CGRect(x:bounds.midX-n/2,y:bounds.midY-n/2,width:n,height:n)
    }
    private func attach() {
        guard let host = window?.contentView, content !== host else { return }
        if let area {content?.removeTrackingArea(area)}
        let token = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseEnteredAndExited,.mouseMoved,
            .activeInKeyWindow,.enabledDuringMouseDrag],owner:self,userInfo:nil)
        host.addTrackingArea(token)
        area = token
        content = host
    }
    private var visibleHere: Bool {
        #if EDGE_TESTS
        if testKeyWindow {return window != nil && square.width >= 24}
        #endif
        guard let w = window else {return false}
        return w.isVisible && w.isKeyWindow && !w.isMiniaturized && w.occlusionState.contains(.visible)
            && !isHiddenOrHasHiddenAncestor && square.width >= 24
    }
    @objc private func changed(_ note: Notification) {
        if note.name == NSWindow.willCloseNotification || note.name == NSWindow.didResignKeyNotification {
            standDown()
        } else {refresh()}
    }
    private func refresh() {
        guard visibleHere,let window else {standDown();return}
        follow(window.mouseLocationOutsideOfEventStream)
    }
    override func mouseMoved(with event: NSEvent) { follow(event.locationInWindow) }
    override func mouseEntered(with event: NSEvent) { follow(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { steer(.zero) }
    private func follow(_ point: NSPoint) {
        guard visibleHere, let content else {return}
        let frame = content.convert(content.bounds,to:nil)
        let center = convert(NSPoint(x:bounds.midX,y:bounds.midY),to:nil)
        steer(PlanetFlight.bearing(point:point,center:center,in:frame))
    }
    private func steer(_ aim: PlanetFlight.Vector) {
        guard visibleHere, !failed else {return}
        flight.steer(aim)
        if ready {
            if display == nil && !flight.settled { start() }
        } else if pending == nil && !flight.settled {
            let useMatrix=mark.isMatrix
            pending = Task { [weak self] in
                let field = useMatrix ? await Self.matrixRenderer.value:nil
                let renderer = useMatrix ? nil:await Self.renderer.value
                guard !Task.isCancelled,let self else {return}
                self.pending = nil
                self.matrix=field
                self.engine = renderer
                self.failed = !self.ready
                if self.visibleHere, !self.failed, !self.flight.settled {self.start()}
            }
        }
    }
    private func start() {
        guard display == nil, ready, visibleHere else {return}
        let link = displayLink(target:self,selector:#selector(frameTick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum:30,maximum:60,preferred:60)
        lastTime = CACurrentMediaTime()
        display = link
        link.add(to:.main,forMode:.common)
    }
    private func stopClock() {
        display?.invalidate()
        display=nil
    }
    @objc private func frameTick(_ link: CADisplayLink) {
        guard display === link,visibleHere else {standDown();return}
        step(CACurrentMediaTime())
    }
    private func step(_ now: CFTimeInterval) {
        flight.advance(now-lastTime)
        lastTime=now
        if flight.settled && flight.position == .zero {standDown();return}
        if drawScene(), flight.settled {stopClock()}
    }
    private func instantly(_ perform: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        perform()
        CATransaction.commit()
    }
    private func resizeMetal() {
        guard let surface else {return}
        let side = min(720,max(48,ceil(square.width*(window?.backingScaleFactor ?? 1))))
        instantly {
            surface.frame=square
            surface.drawableSize=CGSize(width:side,height:side)
        }
        if visibleHere && display == nil && flight.position != .zero {start()}
    }
    private func drawScene() -> Bool {
        guard ready else {return false}
        if surface == nil {
            let metal = CAMetalLayer()
            guard let device=matrix?.device ?? engine?.device else {return false}
            metal.device = device
            metal.pixelFormat = .bgra8Unorm
            metal.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
            metal.framebufferOnly=mark.isMatrix
            metal.isOpaque=false
            metal.maximumDrawableCount=3
            metal.allowsNextDrawableTimeout = true
            metal.isHidden=true
            surface=metal
            layer?.addSublayer(metal)
            resizeMetal()
        }
        guard let surface, slots.wait(timeout:.now()) == .success else {return false}
        guard let drawable = surface.nextDrawable() else {
            slots.signal()
            standDown()
            return false
        }
        do {
            let buffer:MTLCommandBuffer
            let aim=SIMD2<Float>(flight.position)
            if let matrix,mark.isMatrix {
                if depth?.width != drawable.texture.width {
                    depth=try matrix.depthTexture(drawable.texture.width)
                }
                guard let depth else {throw MatrixScene.Failure.encode}
                buffer=try matrix.encode(to:drawable.texture,depthTexture:depth,mark:mark,aim:aim)
            } else if let engine {
                buffer=try engine.encode(to:drawable.texture,aim:aim,samples:2)
            } else {throw MatrixScene.Failure.encode}
            let limiter = slots
            buffer.addCompletedHandler { [weak self] command in
                limiter.signal()
                if command.status == .error {
                    Task { @MainActor [weak self] in self?.fallback() }
                }
            }
            buffer.present(drawable)
            buffer.commit()
            if surface.isHidden {
                instantly {surface.isHidden=false;still.isHidden=true}
            }
            return true
        } catch {slots.signal();fallback();return false}
    }
    private func fallback() {failed=true;standDown()}
    private func standDown() {
        stopClock()
        pending?.cancel()
        pending=nil
        depth=nil
        flight=PlanetFlight()
        if surface != nil {instantly {surface?.removeFromSuperlayer();surface=nil;still.isHidden=false}}
    }
    func disconnect() {
        standDown()
        NotificationCenter.default.removeObserver(self)
        if let area {content?.removeTrackingArea(area)}
        area=nil
        content=nil
    }
    #if EDGE_TESTS
    // The test window is always offscreen and never takes key status from another application.
    // Reproduce activation, a pointer event and elapsed time without posting OS input.
    var testKeyWindow = false
    func testHover(_ point: NSPoint) {follow(point)}
    func testLand() {
        guard display != nil else {return}
        step(lastTime+1)
    }
    var direction: PlanetFlight.Vector {flight.position}
    var hasLocalArea: Bool {area != nil && content === window?.contentView}
    var isStationary: Bool {display == nil && pending == nil}
    var hasLiveSurface: Bool {surface != nil && still.isHidden}
    #endif
}

@MainActor
func planetTemplate(_ mark:StudioMark = .orbit) -> NSImage {
    let image = NSImage(size:NSSize(width:22,height:18),flipped:false) { _ in
        NSColor.black.setStroke()
        NSColor.black.setFill()
        if mark != .orbit {
            let pen=NSBezierPath()
            pen.lineWidth=1.65
            pen.lineCapStyle = .round
            pen.lineJoinStyle = .round
            switch mark {
            case .layers:
                pen.move(to:NSPoint(x:11,y:16.5))
                for (x,y) in [(19.5,12.5),(11.0,8.5),(2.5,12.5)] {pen.line(to:NSPoint(x:x,y:y))}
                pen.close()
                for y in [9.0,5.5] {
                    pen.move(to:NSPoint(x:2.5,y:y));pen.line(to:NSPoint(x:11,y:y-4));pen.line(to:NSPoint(x:19.5,y:y))
                }
            case .fold:
                pen.move(to:NSPoint(x:4.0,y:8.5))
                pen.curve(to:NSPoint(x:16.2,y:14.5),controlPoint1:NSPoint(x:3,y:15),controlPoint2:NSPoint(x:7.8,y:15.7))
                pen.curve(to:NSPoint(x:17.2,y:7),controlPoint1:NSPoint(x:22,y:13.9),controlPoint2:NSPoint(x:20,y:10))
                pen.curve(to:NSPoint(x:4.0,y:8.5),controlPoint1:NSPoint(x:10,y:-1.3),controlPoint2:NSPoint(x:6.7,y:1.75))
                pen.move(to:NSPoint(x:8.7,y:2.7))
                pen.curve(to:NSPoint(x:17,y:14.3),controlPoint1:NSPoint(x:8.6,y:9.5),controlPoint2:NSPoint(x:12,y:14.6))
            case .knot:
                for k in 0...120 {
                    let t=Double(k)*Double.pi/60
                    let r=5.84+2.35*cos(3*t)
                    let p=NSPoint(x:11+r*sin(2*t),y:8+r*cos(2*t))
                    if k==0 {pen.move(to:p)} else {pen.line(to:p)}
                }
                pen.close()
            case .quiet,.orbit:
                for x in [4.5,11,17.5] {NSBezierPath(ovalIn:NSRect(x:x-1.6,y:7.4,width:3.2,height:3.2)).fill()}
            }
            pen.stroke()
            return true
        }
        let globe = NSBezierPath(ovalIn:NSRect(x:4.7,y:2.6,width:12.8,height:12.8))
        globe.lineWidth=1.48
        globe.stroke()
        var t = AffineTransform()
        t.translate(x:11,y:9)
        t.rotate(byDegrees:26)
        let ring = NSBezierPath(ovalIn:NSRect(x:-10.3,y:-3.1,width:20.6,height:6.2))
        ring.transform(using:t)
        ring.lineWidth=1.31
        ring.stroke()
        for (x,y,r) in [(16.9,9.3,1.9),(2.7,4.35,1.3),(6.1,16.3,1.15)] {
            NSBezierPath(ovalIn:NSRect(x:x-r,y:y-r,width:r*2,height:r*2)).fill()
        }
        return true
    }
    image.isTemplate=true
    image.accessibilityDescription="YSKlanet"
    return image
}
