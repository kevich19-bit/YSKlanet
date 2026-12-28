import AppKit
import QuartzCore

/// Core Animation moves a bounded, deterministic set of vector layers. Model positions provide
/// a still for previews and Reduce Motion. The resting pointer creates no animations of its own.
@MainActor
final class EdgeArtwork {
    let band:EdgeBand
    let options:PerimeterOptions
    let surface=CALayer()
    private let animated:Bool
    private var cursor:CALayer?
    private var cue:CALayer?
    private var track:CALayer?
    private var cap:CALayer?
    private var lastProgress:Double?
    private var palette:[CGColor] {options.style.colors.map{Self.rgb($0)}}
    private var span:CGFloat {band.length}
    private var depth:CGFloat {band.breadth}
    private var reverse:Bool {
        let start=band.edge == .left || band.edge == .bottom
        return options.style == .frost && band.edge.vertical ? !options.reverse:start != options.reverse
    }

    init(_ band:EdgeBand,style:PerimeterOptions,moving:Bool) {
        self.band=band
        self.options=style
        self.animated=moving
        surface.frame=CGRect(origin:.zero,size:band.frame.size)
        surface.masksToBounds=true
        surface.backgroundColor=NSColor.clear.cgColor
        surface.opacity=Float(style.intensity)
        surface.allowsGroupOpacity=false
        configure()
    }
    private static func rgb(_ hex:Int,_ alpha:Double=1)->CGColor {
        NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,
                blue:CGFloat(hex&255)/255,alpha:alpha).cgColor
    }
    private static func dim(_ color:CGColor,_ amount:Double)->CGColor {color.copy(alpha:amount) ?? color}
    private static func fixed(_ action:()->Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        action()
        CATransaction.commit()
    }
    private func tone(_ i:Int)->CGColor {palette[i%5]}
    private func random(_ i:Int,_ salt:Int)->Double {
        let value=sin(Double(i*17+salt*13+band.edge.rawValue*131)*19.317)*11867.038
        return value-floor(value)
    }
    private func gradient(in box: CGRect,colors:[CGColor],across:Bool=false)->CAGradientLayer {
        let light=CAGradientLayer()
        light.frame=box
        light.colors=colors
        if across {
            let v=band.edge.insetDirection
            light.startPoint=CGPoint(x:0.5-v.x/2,y:0.5-v.y/2)
            light.endPoint=CGPoint(x:0.5+v.x/2,y:0.5+v.y/2)
        } else {
            light.startPoint=band.edge.vertical ? CGPoint(x:0.5,y:0):CGPoint(x:0,y:0.5)
            light.endPoint=CGPoint(x:1-light.startPoint.x,y:1-light.startPoint.y)
        }
        return light
    }
    private func falloff(_ box:CGRect,power:Double) -> CAGradientLayer {
        let opacities=[1.0,0.65,0.29,0.08,0.0]
        let mask=gradient(in:box,colors:opacities.map{Self.rgb(0xffffff,power*$0)},across:true)
        mask.locations=[0,0.17,0.4,0.69,1]
        return mask
    }
    private func bead(_ size:CGFloat,color:CGColor,point:CGPoint,halo:CGFloat=0)->CALayer {
        let element=CALayer()
        element.bounds=CGRect(x:0,y:0,width:size,height:size)
        element.position=point
        element.cornerRadius=size*0.5
        element.backgroundColor=color
        if halo>0 {
            element.shadowPath=CGPath(ellipseIn:element.bounds,transform:nil)
            element.shadowColor=color
            element.shadowOffset = .zero
            element.shadowRadius=halo
            element.shadowOpacity=0.95
        }
        return element
    }
    private func loop(_ node:CALayer,key:String,from:Any,to:Any,duration:Double,
                      phase:Double=0,alternating:Bool=true) {
        guard animated else {return}
        let a=CABasicAnimation(keyPath:key)
        a.fromValue=from
        a.toValue=to
        a.duration=duration
        a.autoreverses=alternating
        a.timeOffset=phase*duration
        a.repeatCount = .infinity
        a.timingFunction=CAMediaTimingFunction(name:alternating ? .easeInEaseOut:.linear)
        node.add(a,forKey:key)
    }
    private func configure() {
        let style=options.style
        let hues=palette
        if style != .progress && style != .meteors {
            let core=style == .aurora ? 0.79:style == .frost ? 0.35:style == .garland ? 0.19:0.31
            let field=gradient(in:surface.bounds,colors:hues)
            field.mask=falloff(field.bounds,power:core)
            surface.addSublayer(field)
            loop(field,key:"colors",from:hues,to:Array(hues.reversed()),duration:12-6*options.speed,
                 phase:Double(band.edge.rawValue)*0.46)
        }
        switch style {
        case .copper:
            let inlay=gradient(in:band.rect(0,0,span,2.1),colors:hues)
            surface.addSublayer(inlay)
            loop(inlay,key:"colors",from:hues,to:[hues[2],hues[1],hues[0],hues[1],hues[3]],duration:9-4*options.speed)
            let satin=gradient(in:band.rect(0,3.8,span,0.65),colors:hues)
            satin.opacity=0.43
            surface.addSublayer(satin)
        case .aurora:
            flowingVeils()
        case .frost:
            crystals()
        case .garland:
            lights()
        case .meteors:
            meteors()
        case .progress:
            meter()
        }
        if options.follow {
            let bloom=sheen(strong:false)
            bloom.opacity=0
            surface.addSublayer(bloom)
            cursor=bloom
        }
        if options.pulse {
            let beam=sheen(strong:true)
            beam.opacity=0
            surface.addSublayer(beam)
            cue=beam
        }
    }

    private func flowingVeils() {
        let shades=palette
        for i in 0..<4 {
            let size=span*(0.29+0.20*random(i,2))
            let color=shades[1+i%3]
            let faded=Self.dim(color,0)
            let glow=gradient(in:band.rect(0,0,size,depth),colors:[faded,color,faded])
            glow.mask=falloff(glow.bounds,power:0.67)
            glow.position=band.xy(span*(Double(i)+0.4)/4,depth/2)
            surface.addSublayer(glow)
            let sign=(i%2==0) != reverse ? 1.0:-1
            let point=span*(Double(i)+0.5)/4
            loop(glow,key:"position",from:band.xy(point-sign*size*0.52,depth/2),
                 to:band.xy(point+sign*size*0.52,depth/2),duration:(7+Double(i)*1.6)/(0.52+options.speed),phase:random(i,1))
        }
    }
    private func sheen(strong:Bool)->CALayer {
        let style=options.style
        let hue=style == .garland ? Self.rgb(0xFFDE9C):tone(2)
        let size=min(span*0.77,max(94,depth*(strong ? 6.8:8.6)))
        let root=CALayer()
        root.bounds=CGRect(origin:.zero,size:band.size(size,depth))
        root.position=band.xy(span/2,depth/2)
        let colors=[Self.dim(hue,0),Self.dim(hue,0.19),hue,Self.dim(hue,0.19),Self.dim(hue,0)]
        let glow=gradient(in:root.bounds,colors:colors)
        glow.mask=falloff(glow.bounds,power:strong ? 1:0.84)
        root.addSublayer(glow)
        let stripe=gradient(in:band.rect(0,0.8,size,strong ? 3.2:1.55),
                            colors:[Self.dim(hue,0),Self.rgb(0xFFFFFF),Self.dim(hue,0)])
        root.addSublayer(stripe)
        if !strong {
            let pin=bead(min(6,depth*0.23),color:Self.rgb(0xFFFFF8),point:band.xy(size/2,4.2),halo:4)
            root.addSublayer(pin)
        }
        return root
    }
    private func crystal(radius r:CGFloat,kind:Int,tone:CGColor)->CAShapeLayer {
        let path=CGMutablePath()
        let center=CGPoint(x:r+1,y:r+1)
        func point(_ angle:Double,_ scale:Double)->CGPoint {
            CGPoint(x:center.x+cos(angle)*r*scale,y:center.y+sin(angle)*r*scale)
        }
        for i in 0..<6 {
            let a=Double(i)*Double.pi/3
            path.move(to:center)
            path.addLine(to:point(a,1))
            for scale in (kind==2 ? [0.42,0.68]:[0.54]) {
                let base=point(a,scale)
                for side in [-1.0,1.0] {
                    let angle=a+side*0.86
                    let size=r*(kind==2 ? 0.255:0.31)
                    path.move(to:base)
                    path.addLine(to:CGPoint(x:base.x+cos(angle)*size,y:base.y+sin(angle)*size))
                }
            }
            if kind>0 {
                path.move(to:point(a,0.34))
                path.addLine(to:point(a+Double.pi/3,0.34))
            }
        }
        let flake=CAShapeLayer()
        flake.bounds=CGRect(x:0,y:0,width:2*r+2,height:2*r+2)
        // A two-tone rim stays visible over a white document without sampling its pixels.
        let line=min(1.54,max(0.90,r*0.147))
        let ice=CAShapeLayer()
        ice.frame=flake.bounds
        for layer in [flake,ice] {
            layer.path=path
            layer.fillColor=nil
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.contentsScale=2
        }
        flake.strokeColor=Self.rgb(0x225C9E,0.63)
        flake.lineWidth=line+1.12
        ice.strokeColor=tone
        ice.lineWidth=line
        flake.addSublayer(ice)
        flake.shadowColor=Self.rgb(0x498ECC)
        flake.shadowRadius=2.15
        flake.shadowOpacity=0.65
        flake.shadowOffset = .zero
        flake.shadowPath=path.copy(strokingWithWidth:1,lineCap:.round,lineJoin:.round,miterLimit:2)
        return flake
    }
    private func crystals() {
        let count=min(54,max(4,Int(span/47)))
        for i in 0..<count {
            let phase=(Double(i)+0.13+0.74*random(i,3))/Double(count)
            let radius=min(depth*0.31,4.2+random(i,4)*6.8)
            let shift=depth*0.19
            let inset=radius+1+(depth-2*radius-2)*random(i,5)
            let color=Self.rgb(i%4==0 ? 0x92C6FF:0xF5FCFF)
            let flake=crystal(radius:radius,kind:i%3,tone:color)
            flake.opacity=Float(0.64+random(i,6)*0.36)
            flake.position=band.xy(phase*span,inset)
            let speed=18+options.speed*34
            let time=(span+2*radius+6)/(speed*(0.66+random(i,7)*0.74))
            let u = reverse ? 1-phase:phase
            let sway=CAKeyframeAnimation(keyPath:"position")
            let turns=min(32,max(6,Int(span/56)))
            sway.values=(0...turns).map {index in
                let t=Double(index)/Double(turns)
                let v=sin(t*Double.pi*6+phase*5)*shift
                let s=(reverse ? 1-t:t)*(span+2*radius+6)-radius-3
                return NSValue(point:band.xy(s,min(depth-radius,max(radius,inset+v))))
            }
            sway.calculationMode = .cubic
            sway.duration=time
            sway.repeatCount = .infinity
            sway.timeOffset=time*u
            if animated {flake.add(sway,forKey:"drift")}
            loop(flake,key:"transform.rotation.z",from:0,to:Double.pi*(i.isMultiple(of:2) ? 2:-2),
                 duration:9+random(i,6)*13,phase:phase,alternating:false)
            surface.addSublayer(flake)
        }
        for i in 0..<min(68,count*2) {
            let t=random(i,10)
            let inset=3+(depth-6)*random(i,11)
            let frost=bead(0.9+random(i,9)*2,color:Self.rgb(0xD6EEFF,0.76),point:band.xy(t*span,inset))
            surface.addSublayer(frost)
            loop(frost,key:"position",from:band.xy(reverse ? span+3:-3,inset),to:band.xy(reverse ? -3:span+3,inset),
                 duration:(span+6)/(15+options.speed*24),phase:t,alternating:false)
        }
    }

    private func lights() {
        let count=min(64,max(3,Int(span/47)))
        let step=span/Double(count)
        let path=CGMutablePath()
        let hang=min(12,depth*0.35)
        let inset=max(1.75,depth*0.08)
        let bulbs=palette
        path.move(to:band.xy(0,inset))
        for i in 0..<count {
            let x=(Double(i)+0.5)*step
            let down=hang*(0.74+0.25*random(i,8))
            path.addQuadCurve(to:band.xy(x+step*0.5,inset),control:band.xy(x,inset+2*down))
            let base=band.xy(x,inset+down)
            let stem=band.xy(x,inset+down+3)
            path.move(to:base);path.addLine(to:stem);path.move(to:band.xy(x+step*0.5,inset))
            let col=bulbs[(i+2*band.edge.rawValue)%5]
            let point=band.xy(x,min(depth-3,inset+down+4.2))
            let dia=min(7.5,max(4.6,depth*0.24))
            let light=bead(dia,color:col,point:point,halo:dia*0.97)
            let core=bead(dia*0.45,color:Self.rgb(0xFFFFE6,0.86),point:.init(x:dia*0.42,y:dia*0.45))
            light.addSublayer(core)
            light.opacity=Float(0.83+0.16*sin(Double(i)))
            let phase=Double((reverse ? count-1-i:i)%11)/5.5
            loop(light,key:"opacity",from:0.42,to:1.0,duration:3.6-2.18*options.speed,phase:phase)
            surface.addSublayer(light)
        }
        let wire=CAShapeLayer()
        wire.frame=surface.bounds
        wire.path=path
        wire.fillColor=nil
        wire.strokeColor=Self.rgb(0x54968F,0.71)
        wire.lineWidth=1.05
        wire.contentsScale=2
        surface.insertSublayer(wire,at:0)
    }
    private func meteors() {
        let count=min(18,max(2,Int(span/207)))
        for i in 0..<count {
            let at=(Double(i)+0.4)/Double(count)
            let size=min(span*0.32,58+43*random(i,2))
            let inset=2+random(i,4)*(depth*0.7)
            let color=tone(i%3==0 ? 3:1)
            let strip=[Self.dim(color,0),Self.dim(color,0.22),color,Self.rgb(0xFFFFFF)]
            let comet=gradient(in:band.rect(at*span-size/2,inset,size,1.8),colors:reverse ? Array(strip.reversed()):strip)
            let point=band.edge.vertical ? CGPoint(x:0.9,y:reverse ? 0:size):CGPoint(x:reverse ? 0:size,y:0.9)
            comet.addSublayer(bead(3.1,color:Self.rgb(0xFFFFFF),point:point,halo:3))
            surface.addSublayer(comet)
            let speed=(0.62+random(i,5))*(60+140*options.speed)
            loop(comet,key:"position",from:band.xy(reverse ? span+size:-size,inset),
                 to:band.xy(reverse ? -size:span+size,inset),duration:(span+2*size)/speed,phase:at,alternating:false)
        }
        for i in 0..<min(96,Int(span/19)) {
            let dust=bead(0.9+random(i,4)*2,color:tone(i%3),point:band.xy(random(i,7)*span,random(i,11)*depth))
            dust.opacity=0.5
            surface.addSublayer(dust)
        }
    }

    private func meter() {
        let thickness=min(6,max(2,depth*0.125))
        let base=CALayer()
        base.frame=band.rect(0,0,span,thickness)
        base.backgroundColor=Self.rgb(0x5478A3,0.38)
        surface.addSublayer(base)
        let bar=gradient(in:base.frame,colors:palette)
        bar.isHidden=true
        surface.addSublayer(bar)
        track=bar
        let head=bead(thickness*1.65,color:Self.rgb(0xFFE9C9),point:band.xy(0,thickness),halo:4)
        head.isHidden=true
        surface.addSublayer(head)
        cap=head
    }
    func updateProgress(_ fraction:Double?) {
        guard let track,let cap else {return}
        let value=fraction.flatMap{$0.isFinite && (0...1).contains($0) ? $0:nil}
        guard lastProgress != value else {return}
        lastProgress=value
        Self.fixed {
            let fill=(value ?? 0)*span
            track.isHidden=fill<=0
            cap.isHidden=fill<=0
            let thickness=min(6,max(2,depth*0.125))
            let origin=options.reverse ? span-fill:0
            track.frame=band.rect(origin,0,fill,thickness)
            cap.position=band.xy(options.reverse ? origin:fill,thickness*0.76)
        }
    }
    func follow(_ point:CGPoint?,snap:Bool=false) {
        guard let cursor else {return}
        Self.fixed {
            guard let point else {cursor.removeAllAnimations();cursor.opacity=0;return}
            let location=band.xy(band.projection(point),depth/2)
            let visible=cursor.opacity>0
            let from=cursor.presentation()?.position ?? cursor.position
            cursor.position=location
            cursor.opacity=1
            if !snap,animated,visible,from != location {
                let move=CABasicAnimation(keyPath:"position")
                move.fromValue=from
                move.toValue=location
                move.duration=0.15-0.065*options.speed
                move.timingFunction=CAMediaTimingFunction(name:.easeOut)
                cursor.add(move,forKey:"follow")
            }
        }
    }
    func pulse(direction:Int,vertical:Bool,near location:CGPoint) {
        guard animated,let cue else {return}
        let sign=direction<0 ? -1.0:1.0
        let delta=min(90,span*0.18)*sign
        let offset=band.projection(location)
        let along=vertical==band.edge.vertical
        let center=band.xy(offset,depth*0.5)
        let travel=CABasicAnimation(keyPath:"position")
        travel.fromValue=along ? band.xy(offset-delta,depth*0.5):center
        travel.toValue=along ? band.xy(offset+delta,depth*0.5):center
        travel.duration=0.34
        travel.timingFunction=CAMediaTimingFunction(name:.easeOut)
        let light=CAKeyframeAnimation(keyPath:"opacity")
        light.values=[0,0.95,0.48,0]
        light.keyTimes=[0,0.16,0.49,1]
        light.duration=0.34
        let group=CAAnimationGroup()
        group.animations=[travel,light]
        group.duration=0.34
        cue.add(group,forKey:"page")
    }
    func stop() {
        surface.sublayers?.forEach{$0.removeAllAnimations()}
        surface.removeAllAnimations()
        surface.removeFromSuperlayer()
    }
    #if EDGE_TESTS
    var reacts:Bool {cursor?.opacity==1}
    var visibleProgress:Double? {lastProgress}
    var cueCount:Int {cue?.animationKeys()?.count ?? 0}
    #endif
}
