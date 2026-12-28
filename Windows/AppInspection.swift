import AppKit
import Observation

@MainActor
struct LocalApplication:Identifiable,Hashable {
    let owner:NSRunningApplication
    let id:pid_t
    let bundle:String
    let launched:Date?
    let url:URL
    let label:String
    init?(_ app:NSRunningApplication) {
        guard app.activationPolicy == .regular,app != .current,!app.isTerminated,
              app.processIdentifier>1, let bundle=app.bundleIdentifier,!bundle.isEmpty,
              let url=app.bundleURL,url.isFileURL,url.pathExtension=="app",
              let label=app.localizedName,!label.isEmpty else {return nil}
        let safe=String(label.unicodeScalars.filter{
            ![.control,.format,.lineSeparator,.paragraphSeparator].contains($0.properties.generalCategory)
        }.prefix(100)).trimmingCharacters(in:.whitespaces)
        guard !safe.isEmpty else {return nil}
        self.owner=app;self.bundle=bundle;self.label=safe
        self.id=app.processIdentifier;self.launched=app.launchDate;self.url=url
    }
    var available:Bool {
        guard !owner.isTerminated,owner.activationPolicy == .regular,
              owner.processIdentifier==id,owner.bundleIdentifier==bundle,owner.launchDate==launched,
              owner.bundleURL==url,owner != .current,NSRunningApplication(processIdentifier:id)==owner,
              planetOwnedApp(id)==1 else {return false}
        return true
    }
    var canQuit:Bool {available && !bundle.lowercased().hasPrefix("com.apple.") && !bundle.lowercased().hasPrefix("studio.ysk.")
                    && !url.path.hasPrefix("/System/") && launched != nil}
    var isMusic:Bool {available && bundle == "com.apple.Music" &&
        url.standardizedFileURL.path == "/System/Applications/Music.app"}
    static func choices()->[LocalApplication] {
        NSWorkspace.shared.runningApplications.compactMap{LocalApplication($0)}
            .sorted{$0.label.localizedStandardCompare($1.label) == .orderedAscending}
    }
    struct Usage {
        var memory:UInt64?
        var threads:Int32?
        var ports:[BoundPort]?
        var measured=Date()
    }
    func inspect() -> Usage? {
        guard available else {return nil}
        var snapshot=Usage()
        var bytes:UInt64 = 0
        var threads:Int32 = 0
        if planetAppUsage(id,&bytes,&threads)==1 {
            snapshot.memory=bytes
            snapshot.threads=threads
        }
        var ports=[YSKBoundPort](repeating:YSKBoundPort(),count:128)
        let count=ports.withUnsafeMutableBufferPointer{planetListeningPorts(id,$0.baseAddress,UInt32($0.count))}
        if count>=0 {
            snapshot.ports=BoundPort.list(ports.prefix(Int(count)))
        }
        guard available else {return nil}
        return snapshot
    }
}

@Observable @MainActor
final class AppInspector {
    enum Result {case none, gone, denied, sent, closed}
    var selection:LocalApplication?
    private(set) var usage:LocalApplication.Usage?
    private(set) var reference:LocalApplication.Usage?
    var filter=""
    var family=PortDelta.Family.both
    var changesOnly=false
    func mark() {
        guard let usage,usage.ports != nil else {return}
        reference=usage
    }
    func resetMarker() {reference=nil;filter="";family = .both;changesOnly=false}
    var comparisons:[PortDelta] {
        guard let ports=usage?.ports else {return []}
        return PortDelta.compare(reference?.ports,to:ports,filter:filter,family:family,changesOnly:changesOnly)
    }
    var result=Result.none
    var exitRequest:TimeInterval?
    var confirmPID=""
    private(set) var now:TimeInterval=0
    var canForce:Bool {
        guard let exitRequest,now-exitRequest>=8,now-exitRequest<60,selection?.canQuit==true else {return false}
        return true
    }
    func select(_ app:LocalApplication?) {
        resetMarker()
        selection=app;usage=nil;confirmPID="";exitRequest=nil;result = .none
    }
    func refresh() {
        usage=selection?.inspect()
        result=usage==nil ? .denied : .none
    }
    func quit(_ intended:LocalApplication,force:Bool) {
        defer {confirmPID=""}
        guard intended==selection,intended.canQuit else {result = .denied;return}
        let sent:Bool
        if force {
            guard canForce,confirmPID==String(intended.id),let exitRequest,
                  (8..<60).contains(ProcessInfo.processInfo.systemUptime-exitRequest) else {result = .denied;return}
            sent=intended.owner.forceTerminate()
            self.exitRequest=nil
        } else {
            sent=intended.owner.terminate()
            exitRequest=sent ? ProcessInfo.processInfo.systemUptime:nil
        }
        result=sent ? .sent : .denied
    }
    func update(_ time:TimeInterval) {
        guard let selection else {return}
        if selection.owner.isTerminated {
            if result != .closed && result != .gone {result = result == .sent ? .closed : .gone}
            resetMarker()
            usage=nil;exitRequest=nil;confirmPID=""
        } else if let exitRequest {
            now=time
            if time-exitRequest>=60 {self.exitRequest=nil;confirmPID=""}
        }
    }
}

/// Session-only rules send a normal quit request. They never force a process
/// to exit and are discarded on sleep, locking or closing this helper.
@Observable @MainActor
final class ExitRules {
    private(set) var musicDeadline:TimeInterval=0
    private(set) var policy=MusicPolicy.play
    private(set) var sawPlay=false
    private(set) var musicSkipped=false
    @ObservationIgnored private let media=PlayObserver()
    private(set) var idleDeadline:TimeInterval=0
    private(set) var idle:LocalApplication?
    private(set) var pending:LocalApplication?
    private(set) var seconds=0
    private(set) var sent=false
    private(set) var refused=false
    var ru=true
    @ObservationIgnored private var startMusic=Date.distantFuture
    @ObservationIgnored private var emptySince:TimeInterval?
    @ObservationIgnored private var lastProbe:TimeInterval=0
    @ObservationIgnored private var due:TimeInterval=0
    @ObservationIgnored private var panel:NSPanel?

    func armMusic(seconds:Int,policy:MusicPolicy) {
        guard seconds>0,musicDeadline==0 else {return}
        if policy == .play && !media.start() {sent=false;refused=true;return}
        self.policy=policy
        sawPlay=false;musicSkipped=false
        startMusic=Date()
        musicDeadline=ProcessInfo.processInfo.systemUptime+Double(min(3600,seconds))
        sent=false;refused=false
    }
    func newApplication(_ app:NSRunningApplication) {
        guard musicDeadline>ProcessInfo.processInfo.systemUptime,pending==nil,
              let target=LocalApplication(app),target.isMusic,
              let date=target.launched,date>=startMusic else {return}
        let correlated=media.take(date)
        guard policy.accepts(active:app.isActive,correlated:correlated) else {musicSkipped=true;return}
        musicSkipped=false
        present(target)
    }
    /// One target only. A brief focus change can fall entirely between ticks.
    /// The observer may only cancel, and expires with this particular countdown.
    @ObservationIgnored private var focus:NSKeyValueObservation?
    @ObservationIgnored private var generation=UUID()
    private func watchFocus(_ item:LocalApplication) {
        guard item==idle || policy != .anyLaunch else {return}
        let current=generation
        focus=item.owner.observe(\.isActive,options:[.new]) { [weak self] _,change in
            guard change.newValue==true else {return}
            Task { @MainActor in self?.becameActive(current) }
        }
        if item.owner.isActive {becameActive(current)}
    }
    private func becameActive(_ current:UUID) {
        guard current==generation,let pending else {return}
        if pending==idle {stopIdle()}
        else if policy != .anyLaunch {
            dismiss()
            musicSkipped=true
        }
    }
    func armIdle(_ target:LocalApplication,seconds:Int) {
        guard target.canQuit,seconds>0,let count=windowCount(target),count>0 else {refused=true;return}
        idle=target;sent=false;refused=false
        emptySince=nil
        idleDeadline=ProcessInfo.processInfo.systemUptime+Double(min(3600,seconds))
    }
    private func windowCount(_ target:LocalApplication)->Int? {
        guard AXIsProcessTrusted(),target.canQuit,!target.owner.isHidden else {return nil}
        let proc=AXUIElementCreateApplication(target.id)
        AXUIElementSetMessagingTimeout(proc,0.12)
        var count:CFIndex=0
        return AXUIElementGetAttributeValueCount(proc,kAXWindowsAttribute as CFString,&count) == .success ? count:nil
    }
    private func present(_ item:LocalApplication) {
        guard let screen=NSScreen.main,pending==nil else {return}
        let area=screen.visibleFrame
        let box=NSRect(x:area.maxX-388,y:area.maxY-120,width:370,height:102)
        let panel=NSPanel(contentRect:box,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.isFloatingPanel=true;panel.becomesKeyOnlyIfNeeded=true
        panel.isOpaque=false;panel.backgroundColor = .clear
        panel.hasShadow=true;panel.hidesOnDeactivate=false;panel.isReleasedWhenClosed=false
        panel.level = .popUpMenu
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        pending=item;seconds=10;due=ProcessInfo.processInfo.systemUptime+10
        panel.contentView=NSHostingView(rootView:PendingQuit(rules:self).frame(width:box.width,height:box.height)
            .preferredColorScheme(.dark))
        panel.setFrame(box,display:false)
        self.panel=panel
        panel.orderFrontRegardless()
        watchFocus(item)
    }
    private func dismiss() {
        generation=UUID()
        focus?.invalidate()
        focus=nil
        pending=nil;seconds=0
        panel?.orderOut(nil);panel?.contentView=nil;panel=nil
    }
    func stopMusic() {
        if pending?.bundle=="com.apple.Music" {dismiss()}
        media.stop();sawPlay=false;musicSkipped=false
        musicDeadline=0;startMusic = .distantFuture
    }
    func stopIdle() {
        if pending != nil,pending==idle {dismiss()}
        idle=nil;idleDeadline=0;emptySince=nil
    }
    func cancel() {
        if pending==idle {stopIdle()} else {stopMusic()}
    }
    func tick(_ now:TimeInterval) {
        if musicDeadline>0 {
            if now>=musicDeadline {stopMusic()}
            else if policy == .play {
                media.expire(now)
                if sawPlay != media.recentlyPressed {sawPlay=media.recentlyPressed}
            }
        }
        if let idle,now>=idleDeadline || !idle.canQuit || !AXIsProcessTrusted() {stopIdle()}
        if let pending {
            guard pending.available,panel?.isVisible==true,now-due<1.6 else {cancel();return}
            seconds=max(0,Int(ceil(due-now)))
            if pending==idle, (pending.owner.isActive || windowCount(pending) != 0) {stopIdle();return}
            if pending.isMusic && policy != .anyLaunch && pending.owner.isActive {
                dismiss();musicSkipped=true;return
            }
            if now>=due {
                let allowed=(pending==idle && pending.canQuit && !pending.owner.isActive && windowCount(pending)==0)
                    || (pending.isMusic && now<musicDeadline && policy.accepts(active:pending.owner.isActive,correlated:true))
                if allowed {sent=pending.owner.terminate();refused = !sent}
                if pending==idle {stopIdle()} else {dismiss()}
            }
        } else if let idle,now-lastProbe>=2 {
            lastProbe=now
            guard !idle.owner.isActive,windowCount(idle)==0 else {emptySince=nil;return}
            if let emptySince {
                if now-emptySince>=6 {present(idle)}
            } else {emptySince=now}
        }
    }
    func stop() {stopIdle();stopMusic();dismiss();refused=false;sent=false}
    isolated deinit {stop()}
}

import SwiftUI

struct PendingQuit:View {
    let rules:ExitRules
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(rules.pending?.label ?? "App").font(.planet(16,725)).lineLimit(1)
                Spacer()
                Text("\(rules.seconds) "+(rules.ru ? "с":"s")).font(.figures(16)).foregroundStyle(Color.ember)
            }
            HStack {
                Text(rules.ru ? "До запроса выхода":"Before quit request").font(.planet(12)).foregroundStyle(.secondary)
                Spacer()
                Button(rules.ru ? "Оставить открытым":"Keep open") {rules.cancel()}
                    .buttonStyle(.borderedProminent).tint(Color.ember)
            }
        }.padding(16).background(Color(red:0.065,green:0.105,blue:0.165),in:RoundedRectangle(cornerRadius:16))
    }
}
