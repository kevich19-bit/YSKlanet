import AppKit
import Observation

enum DockClickChoice:String,CaseIterable,Identifiable {
    case standard, hide, next
    var id:String { rawValue }
    func name(_ ru:Bool)->String {
        switch self {
        case .standard: ru ? "Обычно":"Default"
        case .hide: ru ? "Скрыть":"Hide app"
        case .next: ru ? "Следующее окно":"Cycle windows"
        }
    }
}

@Observable @MainActor
final class HoverDesk {
    var focus=false
    var peek=true
    var click = DockClickChoice.standard
    var delay=0.65
    var photoApp:NSRunningApplication?
    var focusApp:NSRunningApplication?
    var ru=true
    private(set) var deadline:TimeInterval=0
    private(set) var running=false
    private(set) var failed=false
    let gallery=DockGallery()
    @ObservationIgnored private var tracker:Any?
    @ObservationIgnored private var lastActive:NSRunningApplication?
    @ObservationIgnored private var epoch:UInt64=0
    @ObservationIgnored private var dwell=HoverDwell()
    @ObservationIgnored private var lastInside:TimeInterval=0
    @ObservationIgnored private var lastRaised:AXUIElement?
    @ObservationIgnored private var lastMove:CGPoint = .zero
    @ObservationIgnored private var untilMoved=false
    @ObservationIgnored private var peekStart:TimeInterval=0

    var canStart:Bool { focus || peek || click != .standard }
    func start(seconds:Int) {
        stop()
        guard AXIsProcessTrusted(), canStart,focusApp?.isTerminated != true,
              photoApp?.isTerminated != true else { failed=true;return }
        if click != .standard {
            tracker=NSEvent.addGlobalMonitorForEvents(matching:.leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard event.modifierFlags.intersection([.command,.option,.shift,.control]).isEmpty else {return}
                    self?.didClickDock()
                }
            }
            if tracker==nil {failed=true;return}
        }
        lastActive=NSWorkspace.shared.frontmostApplication
        running=true
        deadline=ProcessInfo.processInfo.systemUptime+Double(min(3600,max(1,seconds)))
    }
    private func didClickDock() {
        let now=ProcessInfo.processInfo.systemUptime
        let p=NSEvent.mouseLocation
        guard running,now<deadline,click != .standard,!gallery.occupies(p),
              let screen=NSScreen.screens.first(where:{$0.frame.contains(p)}),
              PeekGeometry.nearDock(p,frame:screen.frame,visible:screen.visibleFrame),
              let active=lastActive,!active.isTerminated,
              let el=WindowIndex.hit(p),WindowIndex.dockItem(el)==active else {return}
        gallery.clear()
        untilMoved=true;lastMove=p
        let ticket=epoch
        DispatchQueue.main.asyncAfter(deadline:.now()+0.16) { [weak self] in
            guard let self, self.running, self.epoch==ticket,active.isActive,!active.isTerminated,
                  AXIsProcessTrusted(), NSEvent.pressedMouseButtons==0,
                  ProcessInfo.processInfo.systemUptime<self.deadline else {return}
            let point=NSEvent.mouseLocation
            guard hypot(p.x-point.x,p.y-point.y)<8 else {return}
            if self.click == .hide {_=active.hide()}
            if self.click == .next {_=WindowIndex.cycle(active)}
        }
    }
    func overview(_ app:NSRunningApplication) {
        let p=NSEvent.mouseLocation
        guard let screen=NSScreen.screens.first(where:{$0.frame.contains(p)}) else {return}
        display(app,p,screen,ProcessInfo.processInfo.systemUptime)
    }
    private func display(_ app:NSRunningApplication,_ point:CGPoint,_ screen:NSScreen,_ now:TimeInterval) {
        gallery.show(app,point:point,screen:screen,ru:ru,photos:running && peek && photoApp==app)
        lastInside=now;peekStart=now
        dwell=HoverDwell();untilMoved=true;lastMove=point
    }
    func tick(_ now:TimeInterval) {
        guard running || gallery.shown else {return}
        if (running && now>=deadline) || !AXIsProcessTrusted() {stop();return}
        let p=NSEvent.mouseLocation
        if gallery.shown {
            if gallery.app?.isTerminated != false || now-peekStart>25 {
                gallery.clear()
            } else if gallery.occupies(p) || hypot(p.x-gallery.origin.x,p.y-gallery.origin.y)<18 {
                lastInside=now
                return
            } else if now-lastInside>0.38 { gallery.clear() }
            else {return}
        }
        guard running else {return}
        let front=NSWorkspace.shared.frontmostApplication
        if lastActive != front {lastActive=front;lastRaised=nil}
        if untilMoved {
            guard hypot(p.x-lastMove.x,p.y-lastMove.y)>9 else {return}
            untilMoved=false
        }
        guard focus || peek,let screen=NSScreen.screens.first(where:{$0.frame.contains(p)}) else {return}
        let nearDock=PeekGeometry.nearDock(p,frame:screen.frame,visible:screen.visibleFrame)
        if !focus && !nearDock { dwell=HoverDwell();return }
        let blocked=NSEvent.pressedMouseButtons != 0 ||
            !NSEvent.modifierFlags.intersection([.command,.option,.shift,.control]).isEmpty
        guard dwell.ready(at:p,now:now,delay:delay,blocked:blocked),let element=WindowIndex.hit(p) else {return}
        if peek && nearDock,let owner=WindowIndex.dockItem(element) {
            display(owner,p,screen,now)
            return
        }
        guard focus,screen.visibleFrame.contains(p),
              let entry=WindowIndex.underPointer(element),focusApp==nil || entry.app==focusApp else {return}
        let current=NSEvent.mouseLocation
        guard NSEvent.pressedMouseButtons==0,hypot(current.x-p.x,current.y-p.y)<=5 else {return}
        if let lastRaised,CFEqual(lastRaised,entry.element),entry.app.isActive {return}
        if entry.app.isActive {
            let proc=AXUIElementCreateApplication(entry.app.processIdentifier)
            AXUIElementSetMessagingTimeout(proc,0.10)
            if let current=WindowIndex.element(proc,kAXFocusedWindowAttribute),CFEqual(current,entry.element) {return}
        }
        if WindowIndex.raise(entry) {lastRaised=entry.element}
    }
    func stop() {
        epoch &+= 1
        running=false
        if let tracker {NSEvent.removeMonitor(tracker)}
        tracker=nil;lastActive=nil;deadline=0;failed=false
        lastRaised=nil;dwell=HoverDwell();untilMoved=false
        gallery.clear()
    }
    isolated deinit {stop()}
}
