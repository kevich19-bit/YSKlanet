import AppKit
import SwiftUI
import QuartzCore

struct GaugeValue:Equatable {
    let title:String
    let fraction:Double
}

extension EdgeModel {
    /// Fixed source order avoids swapping quantities in the middle of a countdown.
    var edgeGauge:GaugeValue? {
        guard running,!prefs.hideIslandContent else {return nil}
        let source=prefs.design.perimeter.source
        let auto=source == .automatic
        if source == .pinned {
            guard let route=background.previewOnEdge ?? background.order else {return nil}
            return gauge(for:route)
        }
        if (auto || source == .timer),timer.mode == .countdown, timer.phase == .running || timer.phase == .paused {
            return GaugeValue(title:timerTitle,fraction:timer.progress(seconds))
        }
        let export=work.conversion
        if (auto || source == .conversion),export.active,export.progress.isFinite {
            return GaugeValue(title:l("Экспорт","Export"),fraction:export.progress.limited(0...1,fallback:0))
        }
        if (auto || source == .comparison),mac.choices.includes(.tools) {
            if let p=mac.cleanup.progress?.percent {
                return GaugeValue(title:l("Проверка файлов","File review"),fraction:Double(p)/100)
            }
            if mac.updates.active,let p=ReviewProgress(count:mac.updates.rows.count,total:mac.updates.total).percent {
                return GaugeValue(title:l("Сверка версий","Comparing versions"),fraction:Double(p)/100)
            }
        }
        guard auto || source == .jobs,!ai.unavailable,mac.choices.includes(.jobs) else {return nil}
        func eligible(_ job:AIJob) -> Bool {
            !job.inactive(date) && job.state == .running && job.progress != nil
        }
        let selected=ai.jobs.first(where:{$0.id==ai.selected && eligible($0)}) ?? ai.jobs.first(where:eligible)
        guard let job=selected,let p=job.progress,(0...99).contains(p) else {return nil}
        return GaugeValue(title:job.title,fraction:Double(p)/100)
    }
}

@MainActor
final class EdgeScreen {
    private var panels=[GlassPanel]()
    private var layers=[EdgeArtwork]()
    private var options:PerimeterOptions?
    private var workspace:CGRect = .zero
    private var display:CGRect = .zero
    private var across=false

    func apply(_ model:EdgeModel,screen:NSScreen) {
        let config=model.prefs.design.perimeter
        guard config.enabled,model.animating else {stop();return}
        let box=config.safeArea ? screen.visibleFrame:screen.frame
        let full=model.prefs.acrossFullScreen && !config.behind
        if options != config || box != workspace || screen.frame != display || full != across {
            stop()
            options=config
            workspace=box
            display=screen.frame
            across=full
            let behind=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopWindow))+2)
            let level:NSWindow.Level = config.behind ? behind : config.safeArea ? .floating:
                .init(rawValue:NSWindow.Level.statusBar.rawValue+1)
            for band in EdgeBand.layout(config,in:box) {
                let overlay=GlassPanel(level:level,acceptsInput:false,fullscreen:full)
                let view=NSView(frame:CGRect(origin:.zero,size:band.frame.size))
                view.wantsLayer=true
                view.layer?.masksToBounds=true
                let art=EdgeArtwork(band,style:config,moving:true)
                view.layer?.addSublayer(art.surface)
                overlay.contentView=view
                overlay.setFrame(band.frame,display:true)
                overlay.isFloatingPanel = !config.behind
                overlay.level=level
                #if EDGE_TESTS
                overlay.setFrameOrigin(NSPoint(x:screen.frame.maxX+7200,y:0))
                #endif
                overlay.orderFrontRegardless()
                panels.append(overlay)
                layers.append(art)
            }
        }
        tick(model)
    }
    func tick(_ model:EdgeModel) {
        guard options?.style == .progress else {return}
        guard model.animating else {stop();return}
        let value=model.edgeGauge?.fraction
        for item in layers {item.updateProgress(value)}
    }
    func follow(_ point:CGPoint) {
        guard options?.usesCursor==true else {return}
        let value=display.contains(point) ? point:nil
        for layer in layers {layer.follow(value)}
    }
    func turn(_ direction:Int,vertical:Bool,at position:CGPoint?) {
        guard let options,options.pulse else {return}
        let anchor:CGPoint
        if options.follow,let position,display.contains(position) {anchor=position}
        else {anchor=CGPoint(x:workspace.midX,y:workspace.midY)}
        let edge:EdgeSide=vertical ? (direction>0 ? .top:.bottom):(direction>0 ? .right:.left)
        let both=layers.allSatisfy{$0.band.edge != edge}
        for item in layers where item.band.edge==edge || both {
            item.pulse(direction:direction,vertical:vertical,near:anchor)
        }
    }
    func stop() {
        guard options != nil || !panels.isEmpty else {return}
        for item in layers {item.stop()}
        for overlay in panels {overlay.orderOut(nil);overlay.contentView=nil}
        panels=[]
        layers=[]
        options=nil
        workspace = .zero
        display = .zero
    }
    #if EDGE_TESTS
    var testLayers:[EdgeArtwork] {layers}
    var windows:[NSPanel] {panels}
    #endif
}

/// The preview uses the same drawing commands as the strips. Reference sheets and motion-reduced
/// displays render the neutral model layer without asking WindowServer for a screenshot.
struct PerimeterPreview:NSViewRepresentable {
    let options:PerimeterOptions
    let moving:Bool
    let progress:Double?
    func makeNSView(context:Context)->EdgeSurface { EdgeSurface(frame:.zero) }
    func updateNSView(_ canvas:EdgeSurface,context:Context) {
        canvas.update(options:options,moving:moving,progress:progress)
    }
    static func dismantleNSView(_ canvas:EdgeSurface,coordinator:()) {canvas.discard()}
}

@MainActor
final class EdgeSurface:NSView {
    private var artwork=[EdgeArtwork]()
    private var token:NSTrackingArea?
    private var lastSize:CGSize = .zero
    private var options=PerimeterOptions()
    private var motion=false
    private var progress:Double?
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.masksToBounds=true
    }
    required init?(coder:NSCoder){nil}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func layout() {super.layout();rebuild()}
    func update(options config:PerimeterOptions,moving:Bool,progress fraction:Double?) {
        #if EDGE_PREVIEWS
        let animate=false
        #else
        let animate=moving
        #endif
        if config != options || motion != animate {
            lastSize = .zero
            options=config
            motion=animate
            progress=fraction
            rebuild()
        } else if fraction != progress {
            progress=fraction
            for item in artwork {item.updateProgress(progress)}
            needsDisplay=true
        }
    }
    private func rebuild() {
        guard bounds.width>=96,bounds.height>=96,bounds.size != lastSize else {return}
        discard()
        lastSize=bounds.size
        var sample=options
        sample.enabled=true
        let at=CGPoint(x:bounds.width*0.68,y:bounds.height*0.68)
        for channel in EdgeBand.layout(sample,in:bounds) {
            let item=EdgeArtwork(channel,style:sample,moving:motion)
            item.surface.frame=channel.frame
            item.follow(at,snap:true)
            item.updateProgress(progress)
            if motion {layer?.addSublayer(item.surface)}
            artwork.append(item)
        }
        if motion && sample.follow {
            let area=NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseEnteredAndExited,.mouseMoved,.activeInKeyWindow],
                                    owner:self,userInfo:nil)
            addTrackingArea(area)
            token=area
        }
        needsDisplay=true
    }
    override func mouseMoved(with event:NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        for item in artwork {item.follow(point)}
    }
    override func mouseEntered(with event:NSEvent) {mouseMoved(with:event)}
    override func mouseExited(with event:NSEvent) {
        for item in artwork {item.follow(nil)}
    }
    override func draw(_ dirtyRect:NSRect) {
        guard !motion,let c=NSGraphicsContext.current?.cgContext else {return}
        for item in artwork {
            c.saveGState()
            c.translateBy(x:item.band.frame.minX,y:item.band.frame.minY)
            item.surface.render(in:c)
            c.restoreGState()
        }
    }
    func discard() {
        for item in artwork {item.stop()}
        artwork=[]
        if let token {removeTrackingArea(token)}
        token=nil
        lastSize = .zero
    }
}
