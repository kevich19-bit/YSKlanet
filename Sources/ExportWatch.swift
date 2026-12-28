import AppKit
import Observation

enum ExportPhase:Equatable {
    case waiting,baseline,growing,quiet,unavailable,expired
    func label(_ ru:Bool)->String {
        switch self {
        case .waiting:ru ? "Жду файл" : "Waiting for file"
        case .baseline:ru ? "Жду изменения" : "Waiting for change"
        case .growing:ru ? "Идёт запись" : "Writing"
        case .quiet:ru ? "Без изменений 15 с" : "Stable for 15 s"
        case .unavailable:ru ? "Нет файла или доступа" : "File or access lost"
        case .expired:ru ? "Наблюдение закончено" : "Watch ended"
        }
    }
}

struct ExportSignal:Equatable {
    private(set) var phase:ExportPhase = .waiting
    private(set) var stamp:FileStamp?
    private(set) var rate:Double?
    private(set) var lastWrite:Double?
    private(set) var lastRead:Double?
    let started:Double
    var expected:Int64?
    static let lifetime:Double = 6*3600
    var size:Int64 {stamp?.size ?? 0}
    var eta:Int? {
        guard let rate,rate.isFinite,rate>0,let expected,expected>size,phase == .growing else {return nil}
        let estimate=Double(expected-size)/rate
        guard estimate.isFinite,(0...86_400).contains(estimate) else {return nil}
        return Int(estimate.rounded(.up))
    }
    mutating func movedToFinal(at now:Double) {
        guard phase != .expired,now>=started else {return}
        phase = .growing;lastWrite=now;rate=nil
    }
    var share:Double? {
        guard let expected,expected>0,stamp != nil else {return nil}
        return min(1,max(0,Double(size)/Double(expected)))
    }
    init(existing:FileStamp?,now:Double) {
        started=now
        if let existing {stamp=existing;phase = .baseline;lastRead=now}
    }
    // A file that already exists must change before it can become quiet. Size alone
    // cannot establish a successful encode. A further write always reopens the watch.
    @discardableResult
    mutating func receive(_ state:FileStamp?,now:Double,restart:Bool=false)->Bool {
        guard now.isFinite,now>=started,now>=(lastRead ?? started),phase != .expired else {return false}
        let before=phase
        defer {lastRead=now}
        guard now-started<Self.lifetime else {phase = .expired; rate=nil;return false}
        guard let state else {
            if stamp != nil || phase == .unavailable {phase = .unavailable}
            stamp=nil; rate=nil;lastWrite=nil
            return false
        }
        let old=stamp
        stamp=state
        let priorRate=rate
        rate=nil
        if old != state {
            if let old,let lastRead,old.identity==state.identity,state.size>old.size,now>lastRead,!restart {
                let recent=Double(state.size-old.size)/(now-lastRead)
                rate=priorRate.map{$0*0.55+recent*0.45} ?? recent
            }
            lastWrite=now;phase = .growing
        } else if phase == .growing,!restart,let lastWrite,now-lastWrite<=3 {
            rate=priorRate
        } else if phase == .growing, restart || now-(lastRead ?? now)>6 {
            lastWrite=now
        } else if phase == .growing,let lastWrite,now-lastWrite>=15,state.size>0 {
            phase = .quiet
        }
        return phase == .quiet && before != .quiet
    }
}

@Observable @MainActor
final class ExportTask:Identifiable {
    nonisolated let id=UUID()
    let owner:UUID
    let grant:LocalAccess
    let target:URL
    private(set) var temporary:DownloadPlan.Candidate?
    private var directory:FolderIdentity?
    var signal:ExportSignal
    var title:String {target.lastPathComponent}
    init(_ grant:LocalAccess,url:URL,owner:UUID,now:Double) {
        self.owner=owner
        self.grant=grant
        self.target=url
        self.signal=ExportSignal(existing:FileStamp.read(url),now:now)
    }
    func follow(_ transfer:DownloadPlan.Candidate,in folder:FolderIdentity) {
        temporary=transfer;directory=folder
        signal=ExportSignal(existing:nil,now:signal.started)
    }
    var observedURL:URL {
        if let folder=directory,let temporary {return folder.root.appendingPathComponent(temporary.interim)}
        return target
    }
    func read(now:Double,resumed:Bool)->Bool {
        var next=signal
        var state=FileStamp.read(observedURL)
        if let temporary {
            if state==nil,let folder=directory,folder.valid,folder.directChild(target),
               let final=FileStamp.read(target),final.identity==temporary.inode,
               let node=LocalNode.at(target),node.safeDocument,node.volume==folder.node.volume {
                self.temporary=nil
                state=final
                next.movedToFinal(at:now)
            } else if directory?.valid != true || state?.identity != temporary.inode {state=nil}
        }
        let notify=next.receive(state,now:now,restart:resumed)
        if next != signal {signal=next}
        return notify && temporary==nil
    }
    func reveal() {
        guard signal.phase != .expired,FileStamp.read(observedURL) != nil else {return}
        NSWorkspace.shared.activateFileViewerSelecting([observedURL])
    }
}

@Observable @MainActor
final class ExportDesk {
    static let maximum=8
    let observer=DownloadArm()
    private(set) var items=[ExportTask]()
    private(set) var justSettled:UUID?
    var folder:LocalAccess?
    var filename=""
    var error=false
    @ObservationIgnored private var attentionUntil=0.0
    @ObservationIgnored private var resumed=false
    var live:Bool {observer.active || items.contains{$0.signal.phase != .expired}}
    var featured:ExportTask? {
        items.first{$0.id==justSettled} ?? items.first{$0.signal.phase == .growing} ??
        items.first{$0.signal.phase != .expired}
    }
    func arm(_ access:LocalAccess,owner:UUID) {
        guard items.count<Self.maximum else {access.close();error=true;return}
        observer.begin(access){ [weak self] grant,entry in
            guard let self,let dir=FolderIdentity(grant.url),dir.canClean else {grant.close();return}
            guard self.add(grant,name:entry.final,owner:owner),let task=self.items.first else {return}
            task.follow(entry,in:dir)
        }
    }
    @discardableResult
    func add(_ access:LocalAccess,name:String?=nil,owner:UUID,now:Double=ProcessInfo.processInfo.systemUptime)->Bool {
        guard items.count<Self.maximum,let target=access.watchTarget(name),
              StudioFile.component(target.lastPathComponent,allowed:StudioFile.watchable),
              !items.contains(where:{$0.target.standardizedFileURL==target.standardizedFileURL}) else {
            if !items.contains(where:{$0.grant === access}) {access.close()}
            error=true
            return false
        }
        let item=ExportTask(access,url:target,owner:owner,now:now)
        items.insert(item,at:0)
        error=false
        return true
    }
    func setFolder(_ file:LocalAccess?) {
        folder?.close()
        folder=file;filename="";error=false
    }
    func confirmFolder(owner:UUID) {
        guard let folder else {return}
        let value=filename
        self.folder=nil;filename=""
        add(folder,name:value,owner:owner)
    }
    func remove(_ id:UUID) {
        if let item=items.first(where:{$0.id==id}) {item.grant.close()}
        items.removeAll{$0.id==id}
        if justSettled==id {justSettled=nil}
    }
    func tick(now:Double)->Bool {
        var notify=false
        observer.tick(now)
        if now>=attentionUntil {justSettled=nil}
        for item in items where item.signal.phase != .expired {
            if item.read(now:now,resumed:resumed) {
                justSettled=item.id;attentionUntil=now+9;notify=true
            }
            if justSettled==item.id && item.signal.phase != .quiet {justSettled=nil}
            if item.signal.phase == .expired {item.grant.close()}
        }
        resumed=false
        return notify
    }
    func suspend() {resumed=true;justSettled=nil;observer.end()}
    func stop() {
        observer.end()
        for item in items {item.grant.close()}
        items=[];justSettled=nil;setFolder(nil)
    }
}
