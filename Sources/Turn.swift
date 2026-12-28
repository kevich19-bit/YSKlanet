import AppKit
import SwiftUI
import QuartzCore

/// Only a key window owned by this app can run this filter. Memory ends at
/// editor changes and when focus leaves. No typed characters are accessed.
@MainActor
private final class LocalTyping {
    private var bounce=PressGuard()
    private weak var editor:NSTextView?
    private weak var field:AnyObject?
    private var zone=BounceGroup.printable
    private var threshold=0
    private var selected:[UInt16]=[]
    func reset() {bounce=PressGuard();editor=nil;field=nil;threshold=0;selected=[]}
    func reject(_ event:NSEvent,in window:NSWindow,controls:MacDesk?)->Bool {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {reset()}
        guard event.type == .keyDown else {return false}
        guard window.isKeyWindow,let controls,controls.choices.debounce>0,!event.isARepeat,
              event.modifierFlags.intersection([.command,.control,.option,.function]).isEmpty,
              controls.choices.group.includes(event.keyCode,selection:controls.choices.selectedKeys),
              let area=window.firstResponder as? NSTextView,area.isEditable,!area.hasMarkedText(),
              !(area.delegate is NSSecureTextField) else {reset();return false}
        let delegate=area.delegate as AnyObject?
        if editor !== area || field !== delegate || threshold != controls.choices.debounce ||
            zone != controls.choices.group || selected != controls.choices.selectedKeys {
            reset();editor=area;field=delegate;threshold=controls.choices.debounce;zone=controls.choices.group
            selected=controls.choices.selectedKeys
        }
        let shift:UInt64=event.modifierFlags.contains(.shift) ? 256:0
        guard bounce.reject(UInt64(event.keyCode)+shift,at:event.timestamp,milliseconds:threshold) else {return false}
        controls.rejectedRepeats=min(9999,controls.rejectedRepeats+1)
        return true
    }
}

@MainActor
final class MemoPanel:NSPanel {
    weak var controls:MacDesk?
    private let typing=LocalTyping()
    override func resignKey() {typing.reset();super.resignKey()}
    override func sendEvent(_ event:NSEvent) {
        if !typing.reject(event,in:self,controls:controls) {super.sendEvent(event)}
    }
}

@MainActor
final class StudioWindow: NSWindow {
    weak var feedback:TurnFeedback?
    weak var controls:MacDesk?
    weak var edge:EdgeModel?
    private let typing=LocalTyping()
    private var side=ModifierTap()
    override func resignKey() {typing.reset();side.cancel();super.resignKey()}
    private func localModifier(_ event:NSEvent)->Bool {
        guard isKeyWindow,let edge,edge.mac.sideTap != .none || edge.mac.sideFavorites,
              edge.running,!edge.mac.cleaning.active,edge.deskSheet==nil,
              attachedSheet==nil,!(firstResponder is NSTextView) else {side.cancel();return false}
        let key=edge.mac.sideKey
        let mods=event.modifierFlags.intersection([.command,.control,.shift,.option,.function])
        if event.type == .flagsChanged {
            guard event.keyCode==key.rawValue else {side.cancel();return false}
            if mods==key.flag {side.down(event.timestamp)}
            else if mods.isEmpty,side.finish(event.timestamp) {
                let action=edge.mac.sideTap
                DispatchQueue.main.async { [weak self,weak edge] in
                    guard let self,let edge,self.isKeyWindow,self.attachedSheet==nil,edge.mac.sideTap==action,
                          edge.mac.sideKey==key,!(self.firstResponder is NSTextView) else {return}
                    action.invoke(edge)
                }
            } else {side.cancel()}
        } else if event.type == .keyDown && edge.mac.sideFavorites && !event.isARepeat && mods==key.flag,
                  let digit=HyperLinks.digits.firstIndex(of:Int(event.keyCode)),edge.mac.favorites.indices.contains(digit),
                  side.acceptDigit(at:event.timestamp) {
            let item=edge.mac.favorites[digit]
            DispatchQueue.main.async { [weak self,weak edge] in
                guard let self,let edge,self.isKeyWindow,self.attachedSheet==nil,edge.running,
                      !(self.firstResponder is NSTextView),edge.mac.sideKey==key,edge.mac.sideFavorites,
                      edge.mac.favorites.indices.contains(digit),edge.mac.favorites[digit]==item else {return}
                edge.follow(item)
            }
            return true
        } else if [.keyDown,.keyUp,.leftMouseDown,.rightMouseDown,.otherMouseDown,.scrollWheel,.gesture].contains(event.type) {
            side.cancel()
        }
        return false
    }
    override func sendEvent(_ event:NSEvent) {
        if localModifier(event) {return}
        if typing.reject(event,in:self,controls:controls) {return}
        if event.type == .scrollWheel {feedback?.receive(event,external:false)}
        super.sendEvent(event)
    }
}

@MainActor
final class TurnFeedback {
    private var localGate = ScrollGate()
    private var externalGate = ScrollGate()
    private var outsideMonitor: Any?
    private var burst: GlassPanel?
    private var ticker: Timer?
    private weak var model: EdgeModel?
    var onPulse:((Int,Bool,CGPoint)->Void)?
    private var lastPlay = -10.0
    private var screenFrame = CGRect.zero
    #if EDGE_TESTS
    var monitoring: Bool { outsideMonitor != nil }
    var testPanel: NSPanel? { burst }
    #endif

    func apply(_ model: EdgeModel, screen: NSScreen) {
        self.model = model
        if screenFrame != screen.frame { finish() }
        screenFrame = screen.frame
        guard model.animating, model.prefs.design.turn != .off else { stop(); return }
        if model.prefs.externalScroll {
            if outsideMonitor == nil {
                outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    MainActor.assumeIsolated { self?.receive(event,external:true) }
                }
            }
        } else { removeMonitor() }
    }

    private func removeMonitor() {
        if let m = outsideMonitor { NSEvent.removeMonitor(m); outsideMonitor = nil }
        externalGate = ScrollGate()
    }

    func receive(_ event: NSEvent, external: Bool) {
        guard let model, model.animating, model.prefs.design.turn != .off, event.type == .scrollWheel,
              !external || model.prefs.externalScroll else { return }
        var gate = external ? externalGate : localGate
        let hit = gate.receive(dx:event.scrollingDeltaX,dy:event.scrollingDeltaY,now:event.timestamp,
                               precise:event.hasPreciseScrollingDeltas,began:event.phase.contains(.began),
                               momentum:!event.momentumPhase.isEmpty,cancelled:event.phase.contains(.cancelled))
        if external { externalGate = gate } else { localGate = gate }
        if let hit { play(hit.direction, vertical:hit.vertical) }
    }

    func play(_ direction: Int, vertical: Bool, at location: CGPoint = NSEvent.mouseLocation) {
        let start = CACurrentMediaTime()
        guard let model, model.animating, model.prefs.design.turn != .off, start - lastPlay >= 0.13,
              screenFrame.contains(location) else { return }
        lastPlay = start
        onPulse?(direction,vertical,location)
        finish()
        // The small non-activating panel exists only for the duration of this gesture.
        let panel = GlassPanel(level:.init(rawValue:NSWindow.Level.statusBar.rawValue + 3),
                               acceptsInput:false, fullscreen:model.prefs.acrossFullScreen)
        let area = CGRect(x:location.x-155,y:location.y-155,width:310,height:310).intersection(screenFrame)
        let view = TurnCanvas(frame:CGRect(origin:.zero,size:area.size))
        view.point = CGPoint(x:location.x-area.minX,y:location.y-area.minY)
        view.direction = direction
        view.vertical = vertical
        view.kind = model.prefs.design.turn
        view.amount = model.prefs.intensity
        view.tint = model.prefs.design.accent == .theme ? NSColor(Color.solar) : NSColor(model.prefs.tint(model.theme))
        panel.contentView = view
        panel.setFrame(area,display:true)
        panel.orderFrontRegardless()
        burst = panel
        let duration = 0.32 + model.prefs.design.trailLength * 0.31
        let timer = Timer(timeInterval:1.0/60.0,repeats:true) { [weak self,weak view] timer in
            let keep = MainActor.assumeIsolated { () -> Bool in
                let t = (CACurrentMediaTime() - start) / duration
                guard let self,let view,t < 1,self.model?.animating == true else {
                    self?.finish()
                    return false
                }
                view.progress = t
                view.needsDisplay = true
                return true
            }
            if !keep { timer.invalidate() }
        }
        ticker = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    private func finish() {
        ticker?.invalidate()
        ticker = nil
        burst?.orderOut(nil)
        burst = nil
    }
    func stop() { removeMonitor(); finish(); localGate = ScrollGate() }
}

@MainActor
final class TurnCanvas: NSView {
    var direction = 1
    var vertical = false
    var progress = 0.0
    var point = CGPoint.zero
    var kind = TurnEffect.orbit
    var amount = 0.65
    var tint = NSColor(Color.solar)
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override var isOpaque:Bool { false }

    override func draw(_ dirtyRect:NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(bounds)
        guard kind != .off else { return }
        let t = max(0,min(1,progress))
        let ease = 1 - pow(1-t,2.4)
        let alpha = min(1,t*13) * min(1,(1-t)*2.1)
        let scale = 0.68 + amount * 0.54
        let ice = NSColor(srgbRed:0.32,green:0.69,blue:1,alpha:1)
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x:point.x,y:point.y)
        if vertical { c.rotate(by:-Double.pi/2) }
        c.scaleBy(x:scale * (direction < 0 ? -1 : 1), y:scale)
        c.setAlpha(alpha)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        func dot(_ x:Double,_ y:Double,_ size:Double,_ color:NSColor,_ opacity:Double = 1) {
            c.setFillColor(color.withAlphaComponent(opacity).cgColor)
            c.fillEllipse(in:CGRect(x:x-size,y:y-size,width:2*size,height:2*size))
        }
        func arrow(_ x: Double,_ y:Double,_ width:Double,_ color:NSColor,_ opacity:Double = 1) {
            c.setLineWidth(2.4)
            c.setStrokeColor(color.withAlphaComponent(opacity).cgColor)
            c.move(to:CGPoint(x:x-width,y:y+width))
            c.addLine(to:CGPoint(x:x,y:y))
            c.addLine(to:CGPoint(x:x-width,y:y-width))
            c.strokePath()
        }
        switch kind {
        case .orbit:
            for lane in 0...1 {
                let color = lane == 0 ? tint : ice
                let angle = (lane == 0 ? 0.46 : -0.46) + 0.24*t
                let r = 17 + 27*ease
                let w = 9+10*ease
                for n in 0...57 {
                    let f = Double(n)/57.0
                    let a = Double.pi * (1.3*f + ease*2.35 + Double(lane))
                    let x = cos(a)*r
                    let y = sin(a)*w
                    dot(x*cos(angle)-y*sin(angle)+ease*20,x*sin(angle)+y*cos(angle),
                        0.5+f*1.35,color,0.12+0.88*f)
                }
            }
            arrow(16+62*ease,0,6.6,tint)
        case .comet:
            for lane in -2...2 {
                for n in 0...26 {
                    let f = Double(n)/26.0
                    let x = max(0,104*ease - (1-f)*63)
                    let y = (1-f) * Double(lane) * (4 + 8*t) + sin(f*3.1+t*4) * Double(lane)
                    dot(x,y,0.7+f*1.25, lane == 0 ? .white : (lane < 0 ? ice : tint), f*f)
                }
            }
            dot(104*ease,0,4,.white)
        case .fold:
            for i in 0..<4 {
                let x = (19+72*ease) - Double(i)*7
                let h = (16+22*sin(t*Double.pi)) - Double(i)*3
                let curl = 12*sin(t*Double.pi)
                let path = CGMutablePath()
                path.move(to:CGPoint(x:x-24,y:h*0.52))
                path.addQuadCurve(to:CGPoint(x:x,y:h),control:CGPoint(x:x-5,y:h*0.4+curl))
                path.addCurve(to:CGPoint(x:x-3,y:-h),control1:CGPoint(x:x+curl,y:h/2),control2:CGPoint(x:x+curl,y:-h*0.65))
                path.addQuadCurve(to:CGPoint(x:x-25,y:-h*0.57),control:CGPoint(x:x-14,y:-h+curl))
                path.closeSubpath()
                c.setFillColor((i.isMultiple(of:2) ? tint : ice).withAlphaComponent(0.39-Double(i)*0.075).cgColor)
                c.setStrokeColor(NSColor.white.withAlphaComponent(0.92-Double(i)*0.22).cgColor)
                c.setLineWidth(1)
                c.addPath(path); c.drawPath(using:.fillStroke)
            }
        case .ripples:
            for i in 0..<4 {
                let delay = Double(i)*0.095
                let span = max(0,(t-delay)/(1-delay))
                guard span > 0 else { continue }
                let radius = 15 + (2*span - span*span)*73
                c.setStrokeColor((i.isMultiple(of:2) ? tint : ice).withAlphaComponent(1-span).cgColor)
                c.setLineWidth(3.2-span)
                c.addArc(center:.zero,radius:radius,startAngle:-0.9,endAngle:0.9,clockwise:false)
                c.strokePath()
            }
        case .prism:
            for i in 0..<5 {
                let f = Double(i)/4
                arrow(17 + ease*82 - 14*Double(i),0, 7+f*8,
                      [tint,.white,ice,tint,ice][i], 1 - f*0.63)
            }
        case .weave:
            for lane in 0..<7 {
                let fraction=Double(lane)/6
                let color=lane.isMultiple(of:2) ? tint:ice
                let phi=(fraction-0.5)*1.7 + 0.22*sin(4*t)
                let radius=(15+32*ease)*(1+0.14*cos(5*fraction))
                let centerX=4+ease*40
                for n in 0..<56 {
                    let f=Double(n)/56
                    let a=(f+t*0.52)*2*Double.pi+fraction*1.35
                    let x=cos(a)*radius
                    let y=sin(a)*radius*(0.30+0.21*sin(t*Double.pi))
                    let depth=0.5+0.5*sin(a)
                    dot(centerX+x*cos(phi)-y*sin(phi),x*sin(phi)+y*cos(phi),
                        0.4+depth*0.75,color,0.2+0.7*depth)
                }
            }
        case .reel:
            let distance=80*ease
            for i in 0..<5 {
                let u=Double(i)
                let x=distance-u*24
                let amplitude=sin(Double.pi*t)
                let h=14+amplitude*(4+2*(4-u))
                let y=sin(t*5+u*0.89)*8*amplitude
                let strength=max(0.055,(1-u/5)*min(1,max(0,(x+55)/32)))
                c.saveGState()
                c.translateBy(x:x,y:y)
                c.rotate(by:amplitude*cos(t*5+u*0.89)*0.25)
                c.setAlpha(alpha*strength)
                let tile=CGPath(roundedRect:CGRect(x:-11,y:-h,width:22,height:h*2),cornerWidth:3,cornerHeight:3,transform:nil)
                let pigment=i==0 ? tint:ice
                c.setFillColor(pigment.withAlphaComponent(0.32).cgColor)
                c.setStrokeColor(pigment.cgColor);c.setLineWidth(1.25)
                c.addPath(tile);c.drawPath(using:.fillStroke)
                for n in -2...2 {
                    dot(Double(n)*3.6,h-3,0.79,.white,0.85)
                    dot(Double(n)*3.6,-h+3,0.79,.white,0.85)
                }
                if i==0 {arrow(3,0,5,.white)}
                c.restoreGState()
            }
        case .snowfall:
            for n in 0..<21 {
                let phase=Double(n)*2.39996323
                let fraction=Double((n*13)%21)/21
                let x=6+ease*(22+fraction*79)+sin(phase+t*4)*(1-t)*12
                let y=(cos(phase)*46+fraction*13)*sin(t*2.35) + t*t*19
                let r=(1.9+3.1*pow(fraction,2))*min(1,1.3-t)
                c.saveGState()
                c.translateBy(x:x,y:y);c.rotate(by:phase+t*1.9)
                c.setLineWidth(n.isMultiple(of:4) ? 1.4:1.0)
                c.setStrokeColor((n.isMultiple(of:5) ? tint:(n.isMultiple(of:2) ? ice:.white)).cgColor)
                for spoke in 0..<3 {
                    let a=Double(spoke)*Double.pi/3
                    let dx=r*cos(a),dy=r*sin(a)
                    c.move(to:CGPoint(x:-dx,y:-dy));c.addLine(to:CGPoint(x:dx,y:dy))
                }
                c.strokePath()
                c.restoreGState()
            }
        case .sonar:
            let end=17+75*ease
            let tail=max(9,end-29*(1-t))
            c.setLineWidth(1.8)
            c.setStrokeColor(tint.cgColor)
            c.move(to:CGPoint(x:tail,y:0))
            c.addLine(to:CGPoint(x:end,y:0));c.strokePath()
            let angle=sin(t*Double.pi)
            for direction in [-1.0,1.0] {
                c.setStrokeColor(tint.withAlphaComponent(0.7).cgColor)
                c.move(to:CGPoint(x:end-16*angle,y:direction*angle*3))
                c.addLine(to:CGPoint(x:end-16*angle,y:direction*angle*11));c.strokePath()
            }
            dot(end,0,2.4,.white)
        case .eclipses:
            let span=sin(Double.pi*t)
            for lane in 0..<5 {
                let i=Double(lane)
                let x=16+ease*66-i*(12+6*span)
                let y=cos(t*3.4+i*0.55)*span*9
                let r=(1.0-i*0.12)*(12+14*span)
                let color=lane.isMultiple(of:2) ? tint:ice
                c.setStrokeColor(color.withAlphaComponent(1-i*0.13).cgColor)
                c.setLineWidth(1.9-i*0.22)
                let arc=0.82+span*1.76
                c.addArc(center:CGPoint(x:x,y:y),radius:r,startAngle:-arc,endAngle:arc,clockwise:false)
                c.strokePath()
                dot(x+cos(arc)*r,y+sin(arc)*r,1.8,color)
            }
        case .off: break
        }
    }
}
