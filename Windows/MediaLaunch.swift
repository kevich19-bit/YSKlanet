import AppKit

enum MusicPolicy:Int,CaseIterable,Identifiable {
    case play,background,anyLaunch
    var id:Int {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .play:ru ? "После ▶︎ в фоне":"After ▶︎ in background"
        case .background:ru ? "Только в фоне":"Background only"
        case .anyLaunch:ru ? "Любой запуск":"Every launch"
        }
    }
    func accepts(active:Bool,correlated:Bool)->Bool {
        switch self {
        case .play:!active && correlated
        case .background:!active
        case .anyLaunch:true
        }
    }
}

/// Keep only one monotonic instant. The elapsed time is only a hint, never a
/// reliable attribution of launch cause. Treat unsupported events as absence.
struct PlaySignal {
    private(set) var instant:TimeInterval?
    private static let range:TimeInterval=2.0
    mutating func record(subtype:Int,data:Int,stamp:TimeInterval,now:TimeInterval,started:TimeInterval) {
        // NX_SUBTYPE_AUX_CONTROL_BUTTONS, NX_KEYTYPE_PLAY, NX_KEYDOWN without repeat.
        guard subtype==8,data==((16 << 16) | (10 << 8)),
              stamp.isFinite,stamp>=started,stamp<=now,now-stamp<=0.35 else {return}
        instant=stamp
    }
    mutating func expire(at now:TimeInterval) {
        if let instant,!(0...Self.range).contains(now-instant) {self.instant=nil}
    }
    mutating func take(now:TimeInterval,launchAge:TimeInterval)->Bool {
        defer {instant=nil}
        guard let instant,launchAge.isFinite,launchAge>=0,now.isFinite else {return false}
        let delta=now-instant
        return (0...Self.range).contains(delta) && launchAge<=delta+0.12
    }
}

@MainActor
final class PlayObserver {
    private var token:Any?
    private var started=0.0
    private var signal=PlaySignal()
    var recentlyPressed:Bool {signal.instant != nil}
    func start()->Bool {
        stop()
        started=ProcessInfo.processInfo.systemUptime
        #if !CONTROL_TESTS
        token=NSEvent.addGlobalMonitorForEvents(matching:.systemDefined) { [weak self] event in
            guard event.type == .systemDefined,event.subtype.rawValue==8 else {return}
            let raw=event.data1
            guard raw==((16 << 16) | (10 << 8)) else {return}
            let stamp=event.timestamp
            MainActor.assumeIsolated {
                guard let self,self.token != nil else {return}
                self.signal.record(subtype:8,data:raw,stamp:stamp,now:ProcessInfo.processInfo.systemUptime,started:self.started)
            }
        }
        #endif
        return token != nil
    }
    func stop() {
        if let token {NSEvent.removeMonitor(token)}
        token=nil;signal=PlaySignal()
    }
    func expire(_ uptime:TimeInterval) {signal.expire(at:uptime)}
    func take(_ launchDate:Date)->Bool {
        signal.take(now:ProcessInfo.processInfo.systemUptime,launchAge:Date().timeIntervalSince(launchDate))
    }
    isolated deinit {stop()}
}
