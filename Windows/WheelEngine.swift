import AppKit
import ApplicationServices
import Observation

enum WheelButtonAction:String, Identifiable, CaseIterable {
    case standard, back, forward, previousApp, cycle, left, right, maximize, minimizeApp, overview
    var id:String { rawValue }
    func label(_ ru:Bool)->String {
        switch self {
        case .standard: ru ? "Обычное нажатие":"Default click"
        case .back: ru ? "Назад":"Back"
        case .forward: ru ? "Вперёд":"Forward"
        case .previousApp: ru ? "Предыдущее приложение":"Previous app"
        case .cycle: ru ? "Следующее окно":"Next window"
        case .left: ru ? "Левая половина":"Left half"
        case .right: ru ? "Правая половина":"Right half"
        case .maximize: ru ? "Развернуть окно":"Fill display"
        case .minimizeApp: ru ? "Скрыть приложение":"Hide app"
        case .overview: ru ? "Обзор окон":"Window overview"
        }
    }
}

struct WheelProfile:Equatable {
    var policy = WheelPolicy()
    var bounce = 0
    var wheel = true
    var zoom = false
    var zoomRate=ZoomRate.regular
    var zoomChord=ZoomChord.option
    var zoomReversed=false
    var trackpadZoom=false
    var middleChord=MiddleChord.off
    var middle = WheelButtonAction.standard
    var back = WheelButtonAction.standard
    var forward = WheelButtonAction.standard
    var hasAdjustment:Bool { wheel && policy != WheelPolicy() || zoom || bounce>0 || hasButtons || middleChord != .off }
    var hasButtons:Bool { middle != .standard || back != .standard || forward != .standard }
    func action(_ button: Int64) -> WheelButtonAction {
        switch button {case 2:middle;case 3:back;case 4:forward;default:.standard}
    }
    var mask:CGEventMask {
        var events = [CGEventType]()
        if wheel || zoom { events.append(.scrollWheel) }
        if bounce > 0 || middleChord != .off { events += [.leftMouseDown,.leftMouseUp] }
        if middleChord != .off { events.append(.leftMouseDragged) }
        if hasButtons { events += [.otherMouseDown,.otherMouseUp] }
        return events.reduce(0) { $0 | (CGEventMask(1) << $1.rawValue) }
    }
}

/// A session lives only while the control window is open. The callback runs on
/// the main run loop. It has no keyboard mask and never initiates a key press.
@MainActor @Observable
final class WheelEngine {
    var profile = WheelProfile()
    var scope:NSRunningApplication?
    var exceptions=WheelExceptions()
    private(set) var running = false
    private(set) var failed = false
    private(set) var deadline:TimeInterval = 0
    private(set) var blockedZoom = false
    var blockedHistory=false
    @ObservationIgnored var onButton: ((WheelButtonAction,NSRunningApplication)->Void)?
    @ObservationIgnored private var installed = WheelProfile()
    @ObservationIgnored private var activeScope:NSRunningApplication?
    @ObservationIgnored private var ignored=Set<String>()
    @ObservationIgnored private var pairing=MiddlePair()
    @ObservationIgnored private var tap:CFMachPort?
    @ObservationIgnored private var source:CFRunLoopSource?
    @ObservationIgnored private var rejectedDown = false
    @ObservationIgnored private var swallowed = Set<Int64>()
    @ObservationIgnored private var clicks = PressGuard()
    @ObservationIgnored private var anchor = CGPoint.zero
    @ObservationIgnored private var clickPID:pid_t = 0
    @ObservationIgnored private var gate=ZoomMotion()
    @ObservationIgnored private var zoomOwner:NSRunningApplication?
    @ObservationIgnored private var zoomMenu=[Bool:AXUIElement]()
    @ObservationIgnored private var retryAt=0.0
    @ObservationIgnored private var generation:UInt64 = 0
    @ObservationIgnored private var tail:[Int32] = []
    @ObservationIgnored private var tailTimer:Timer?
    @ObservationIgnored private var tailOwner:NSRunningApplication?
    @ObservationIgnored private var tailPosition = CGPoint.zero
    @ObservationIgnored private var tailDeadline:TimeInterval = 0
    @ObservationIgnored private var lastStep:Int32 = 0
    @ObservationIgnored private var currentApp:NSRunningApplication?
    @ObservationIgnored private var lastApp:NSRunningApplication?
    private static let tag:Int64 = 0x59534b355748
    private static let modifiers:CGEventFlags = [.maskCommand,.maskShift,.maskControl,.maskAlternate]

    func start(seconds:Int) {
        stop()
        let spec = profile
        guard spec.hasAdjustment,spec.mask != 0, AXIsProcessTrusted(), scope?.isTerminated != true else { failed=true;return }
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.tailAppendEventTap,
            options:.defaultTap,eventsOfInterest:spec.mask,callback:{ _,type,event,ptr in
                guard let ptr else { return Unmanaged.passUnretained(event) }
                let keep = MainActor.assumeIsolated {
                    let engine = Unmanaged<WheelEngine>.fromOpaque(ptr).takeUnretainedValue()
                    return engine.handle(type,event) != nil
                }
                return keep ? Unmanaged.passUnretained(event) : nil
            },userInfo:Unmanaged.passUnretained(self).toOpaque()) else { failed=true;return }
        guard let runSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault,port,0) else {
            CFMachPortInvalidate(port);failed=true;return
        }
        activeScope = scope
        ignored=scope==nil ? exceptions.ids:[]
        installed = spec
        tap = port
        source = runSource
        CFRunLoopAddSource(CFRunLoopGetMain(),runSource,.commonModes)
        deadline = ProcessInfo.processInfo.systemUptime + Double(max(1,min(3600,seconds)))
        CGEvent.tapEnable(tap:port,enable:true)
        running = CGEvent.tapIsEnabled(tap:port)
        if !running {stop();failed=true}
        else {monitor(ProcessInfo.processInfo.systemUptime)}
    }
    func monitor(_ now:TimeInterval) {
        guard running else {return}
        guard let tap,CGEvent.tapIsEnabled(tap:tap),AXIsProcessTrusted(),now<deadline,
              activeScope?.isTerminated != true else {stop();return}
        if installed.zoom {prepareZoom(now)}
        if installed.hasButtons,let front=front(),currentApp != front {
            lastApp=currentApp
            currentApp=front
        }
    }
    // Discovery runs outside the event callback. Pass native scroll through until
    // we see a matching menu. Revalidate each command before every single press.
    private func prepareZoom(_ now:TimeInterval) {
        let active=applicable()
        let next=active.flatMap {ZoomMenu.supports($0) ? $0:nil}
        if next != zoomOwner {
            gate=ZoomMotion()
            zoomOwner=next;zoomMenu.removeAll();retryAt=0;blockedZoom=false
        }
        guard let next,now>=retryAt else {return}
        zoomMenu=ZoomMenu.commands(in:next)
        blockedZoom=zoomMenu.isEmpty
        retryAt=now+(zoomMenu.count==2 ? 30:6)
    }
    private func stepZoom(_ increase:Bool,app:NSRunningApplication) {
        let epoch=generation
        DispatchQueue.main.async { [weak self] in
            guard let self,self.running,self.generation==epoch,
                  ProcessInfo.processInfo.systemUptime<self.deadline,self.applicable()==app,self.zoomOwner==app,
                  let item=self.zoomMenu[increase] else {return}
            self.blockedZoom = !ZoomMenu.perform(item,in:app,increase:increase)
            if self.blockedZoom {
                self.zoomMenu[increase]=nil
                self.retryAt=ProcessInfo.processInfo.systemUptime+2
            }
        }
    }
    func previous(_ app:NSRunningApplication) -> NSRunningApplication? {
        [currentApp,lastApp].compactMap{$0}.first{$0 != app && !$0.isTerminated && $0.activationPolicy == .regular}
    }
    private func front()->NSRunningApplication? {
        guard let app=NSWorkspace.shared.frontmostApplication, app != .current,
              !app.isTerminated, app.activationPolicy == .regular,app.processIdentifier>1 else {return nil}
        return app
    }
    private func applicable()->NSRunningApplication? {
        guard let app=front(),activeScope == nil || activeScope == app,
              WheelExceptions.accepts(app.bundleIdentifier,omitting:ignored) else {return nil}
        return app
    }
    private func handle(_ type:CGEventType,_ event:CGEvent) -> Unmanaged<CGEvent>? {
        let original = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let epoch=generation
            DispatchQueue.main.async { [weak self] in
                guard let self, epoch==self.generation else {return}
                self.stop();self.failed=true
            }
            return original
        }
        let now=ProcessInfo.processInfo.systemUptime
        if pairing.down && (type == .leftMouseDragged || type == .leftMouseUp) {
            _=pairing.convert(event)
            return original
        }
        guard running,now < deadline else {return original}
        if type == .leftMouseUp {
            defer {rejectedDown=false}
            return rejectedDown ? nil : original
        }
        if type == .otherMouseUp {
            let index = event.getIntegerValueField(.mouseEventButtonNumber)
            return swallowed.remove(index) != nil ? nil : original
        }
        let flags=event.flags.intersection(Self.modifiers)
        let target=event.getIntegerValueField(.eventTargetUnixProcessID)
        // Unrouted events have target 0. If macOS provides a different owner, pass through.
        func currentTarget()->NSRunningApplication? {
            guard let app=applicable(),WheelExceptions.matchesTarget(target,front:app.processIdentifier) else {return nil}
            return app
        }
        if type == .leftMouseDown {
            rejectedDown=false
            pairing=MiddlePair()
            let chosen=installed.middleChord
            if chosen.matches(flags),currentTarget() != nil,pairing.begin(chosen,flags:flags) {
                _=pairing.convert(event)
                clicks=PressGuard()
                return original
            }
            guard installed.bounce>0, flags.isEmpty,let app=currentTarget() else { clicks=PressGuard();return original }
            let point = event.location
            if clickPID != app.processIdentifier || hypot(point.x-anchor.x,point.y-anchor.y)>3 { clicks=PressGuard() }
            rejectedDown = clicks.reject(1,at:now,milliseconds:installed.bounce)
            if !rejectedDown { anchor = point;clickPID=app.processIdentifier }
            return rejectedDown ? nil : original
        }
        if type == .otherMouseDown {
            let index=event.getIntegerValueField(.mouseEventButtonNumber)
            let action=installed.action(index)
            guard flags.isEmpty,action != .standard,let app=currentTarget() else {return original}
            if action == .back || action == .forward {
                guard HistoryMenu.supports(app.bundleIdentifier) else {return original}
            }
            swallowed.insert(index)
            let epoch=generation
            DispatchQueue.main.async { [weak self] in
                guard let self,self.running,self.generation==epoch,ProcessInfo.processInfo.systemUptime<self.deadline,self.applicable()==app else {return}
                self.onButton?(action,app)
            }
            return nil
        }
        guard type == .scrollWheel,event.getIntegerValueField(.eventSourceUserData) != Self.tag else {return original}
        guard let app=currentTarget() else {cancelTail();gate=ZoomMotion();return original}
        let continuous=event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let phase=event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentum=event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        let ticks=event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let points=event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let xPoints=event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        let xTicks=event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        if installed.zoom,zoomOwner==app {
            let y=continuous ? points:ticks
            let direction=(y>0) != installed.zoomReversed
            let route=gate.route(pid:app.processIdentifier,time:now,flags:flags,continuous:continuous,
                                 phase:phase,momentum:momentum,x:xPoints != 0 ? xPoints:xTicks,y:y,
                                 profile:installed,permitted:zoomMenu[direction] != nil)
            switch route {
            case .absorb:cancelTail();return nil
            case .step(let increase):cancelTail();stepZoom(increase,app:app);return nil
            case .pass:break
            }
        }
        guard !continuous,phase==0,momentum==0,xPoints==0,xTicks==0 else {cancelTail();return original}
        guard flags.isEmpty,installed.wheel,installed.policy != WheelPolicy() else {cancelTail();return original}
        let steps=installed.policy.steps(ticks:ticks,points:points)
        guard let first=steps.first else {return original}
        let position=event.location
        if let prior=tailOwner, (prior != app || (lastStep<0) != (first<0)
           || hypot(position.x-tailPosition.x,position.y-tailPosition.y)>6) { cancelTail() }
        write(event,points:first,horizontal:installed.policy.horizontal)
        if steps.count>1 {
            lastStep=first
            tailPosition=position;tailOwner=app;tailDeadline=now+0.091
            for (i,p) in steps.dropFirst().enumerated() {
                if i < tail.count { tail[i]=max(-480,min(480,tail[i]+p)) }
                else { tail.append(p) }
            }
            if tailTimer==nil {
                let t=Timer(timeInterval:0.012,repeats:true){[weak self] _ in
                    MainActor.assumeIsolated {self?.advance()}
                }
                tailTimer=t;RunLoop.main.add(t,forMode:.common)
            }
        }
        return original
    }
    private func write(_ event:CGEvent,points:Int32,horizontal:Bool) {
        event.setIntegerValueField(.scrollWheelEventIsContinuous,value:1)
        for (vertical,line,fixed,pixel) in Self.axes {
            let amount = vertical != horizontal ? points : 0
            let lines = amount == 0 ? 0 : (amount < 0 ? -1 : 1) * max(1,abs(Int(amount))/10)
            event.setIntegerValueField(line,value:Int64(lines))
            event.setDoubleValueField(fixed,value:Double(amount)/10)
            event.setIntegerValueField(pixel,value:Int64(amount))
        }
    }
    private static let axes:[(Bool,CGEventField,CGEventField,CGEventField)]=[
        (true,.scrollWheelEventDeltaAxis1,.scrollWheelEventFixedPtDeltaAxis1,.scrollWheelEventPointDeltaAxis1),
        (false,.scrollWheelEventDeltaAxis2,.scrollWheelEventFixedPtDeltaAxis2,.scrollWheelEventPointDeltaAxis2)
    ]
    private func advance() {
        let now=ProcessInfo.processInfo.systemUptime
        guard running,now < min(tailDeadline,deadline),!tail.isEmpty,
              let app=tailOwner,applicable()==app,
              CGEventSource.flagsState(.combinedSessionState).intersection(Self.modifiers).isEmpty,
              NSEvent.pressedMouseButtons == 0, let current=CGEvent(source:nil)?.location,
              hypot(current.x-tailPosition.x,current.y-tailPosition.y)<=6 else {cancelTail();return}
        let amount=tail.removeFirst()
        let horizontal=installed.policy.horizontal
        if let step=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,
                            wheel1:horizontal ? 0:amount,wheel2:horizontal ? amount:0,wheel3:0) {
            step.location=current
            step.setIntegerValueField(.eventSourceUserData,value:Self.tag)
            step.post(tap:.cgSessionEventTap)
        }
        if tail.isEmpty {cancelTail()}
    }
    private func cancelTail() {
        tailTimer?.invalidate();tailTimer=nil;tail.removeAll(keepingCapacity:true);tailOwner=nil
    }
    func stop() {
        running=false;generation &+= 1
        cancelTail()
        if let tap {CGEvent.tapEnable(tap:tap,enable:false)}
        if let source {CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes)}
        if let tap {CFMachPortInvalidate(tap)}
        source=nil;tap=nil;deadline=0
        gate=ZoomMotion();zoomOwner=nil;zoomMenu.removeAll();retryAt=0
        pairing=MiddlePair();ignored=[]
        activeScope=nil;swallowed.removeAll();clicks=PressGuard();rejectedDown=false
        lastApp=nil;currentApp=nil;clickPID=0;anchor = .zero
        failed=false;blockedZoom=false;blockedHistory=false
    }
    isolated deinit {stop()}
}
