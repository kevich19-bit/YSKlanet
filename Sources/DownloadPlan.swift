import Foundation
import Darwin
import Observation

/// An optional, short-lived watch for a single new local browser transfer.
/// Only direct directory entries are inspected, no file contents or recursion.
struct DownloadPlan:Sendable {
    static let maximum=1500
    static let timeout:Double=900
    static let suffixes=["crdownload","part","download"]
    struct Candidate:Hashable,Sendable {
        let interim:String
        let final:String
        let inode:ino_t
    }
    static func finalName(_ input:String)->String? {
        guard StudioFile.component(input,allowed:Set(suffixes)) else {return nil}
        let base=(input as NSString).deletingPathExtension
        guard StudioFile.component(base,allowed:StudioFile.watchable.subtracting(suffixes)),
              !["tmp","dmg","part"].contains((base as NSString).pathExtension.lowercased()) else {return nil}
        return base
    }
    struct Snapshot:Sendable {
        var entries=Set<Candidate>()
        func new(since previous:Self)->[Candidate] {
            entries.subtracting(previous.entries).sorted{$0.interim<$1.interim}
        }
    }
    static func scan(_ folder:FolderIdentity)->Snapshot? {
        guard folder.canClean,let iterator=FileManager.default.enumerator(at:folder.root,includingPropertiesForKeys:nil,
            options:[.skipsSubdirectoryDescendants,.skipsPackageDescendants,.skipsHiddenFiles],
            errorHandler:{_,_ in false}) else {return nil}
        var snapshot=Snapshot()
        var count=0
        for case let file as URL in iterator {
            count+=1
            if Task.isCancelled || count>maximum {return nil}
            guard let final=finalName(file.lastPathComponent),folder.directChild(file),
                  LocalNode.at(folder.root.appendingPathComponent(final))==nil,
                  let node=LocalNode.at(file),node.regular,node.owner==getuid(),node.links==1,
                  node.mode & 0o111==0,node.volume==folder.node.volume,node.flags & UInt32(SF_DATALESS)==0
            else {continue}
            snapshot.entries.insert(Candidate(interim:file.lastPathComponent,final:final,inode:node.inode))
        }
        guard folder.valid else {return nil}
        return snapshot
    }
}

@Observable @MainActor
final class DownloadArm {
    enum Phase {case idle,preparing,armed,ambiguous,unavailable,expired}
    private(set) var phase=Phase.idle
    private(set) var remaining=0
    private(set) var folder=""
    var active:Bool {phase == .preparing || phase == .armed}
    @ObservationIgnored private var grant:LocalAccess?
    @ObservationIgnored private var identity:FolderIdentity?
    @ObservationIgnored private var baseline:DownloadPlan.Snapshot?
    @ObservationIgnored private var source:(any DispatchSourceFileSystemObject)?
    @ObservationIgnored private var pending:Task<Void,Never>?
    @ObservationIgnored private var finish:((LocalAccess,DownloadPlan.Candidate)->Void)?
    @ObservationIgnored private var dirty=false
    @ObservationIgnored private var expiry=0.0
    @ObservationIgnored private var nextScan=0.0
    @ObservationIgnored private var epoch=UUID()
    func begin(_ access:LocalAccess,attach:@escaping (LocalAccess,DownloadPlan.Candidate)->Void) {
        end()
        guard !access.closed,access.kind == .folder,let dir=FolderIdentity(access.url),dir.canClean else {
            access.close();phase = .unavailable;return
        }
        let fd=dir.root.withUnsafeFileSystemRepresentation{p->Int32 in
            guard let p else {return -1}
            return Darwin.open(p,O_EVTONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY)
        }
        guard fd>=0 else {access.close();phase = .unavailable;return}
        guard LocalNode.openFile(fd)?.sameObject(dir.node)==true else {
            Darwin.close(fd);access.close();phase = .unavailable;return
        }
        phase = .preparing
        grant=access;folder=dir.root.lastPathComponent
        identity=dir;finish=attach;remaining=900
        expiry=ProcessInfo.processInfo.systemUptime+DownloadPlan.timeout
        let monitor=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,
            eventMask:[.write,.rename,.delete,.revoke],queue:.main)
        let token=epoch
        monitor.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                if let self,self.epoch==token {self.dirty=true}
            }
        }
        monitor.setCancelHandler{Darwin.close(fd)}
        source=monitor
        monitor.resume()
        scan(dir)
    }
    func tick(_ now:Double) {
        guard active else {return}
        guard expiry>now else {end(.expired);return}
        remaining=Int(ceil(expiry-now))
        if dirty,now>=nextScan,pending==nil,let identity {nextScan=now+1;scan(identity)}
    }
    private func scan(_ dir:FolderIdentity) {
        dirty=false
        let token=epoch
        pending=Task { [weak self] in
            let worker=Task.detached(priority:.utility){DownloadPlan.scan(dir)}
            let snapshot=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard let self,epoch==token,!Task.isCancelled else {return}
            pending=nil
            guard let snapshot,dir.valid,let access=grant,!access.closed else {end(.unavailable);return}
            guard let prior=baseline else {baseline=snapshot;phase = .armed;return}
            let new=snapshot.new(since:prior)
            guard new.count<=1 else {end(.ambiguous);return}
            guard let item=new.first else {return}
            let callback=finish
            grant=nil
            end()
            if let callback {callback(access,item)} else {access.close()}
        }
    }
    func end(_ next:Phase = .idle) {
        epoch=UUID()
        pending?.cancel();pending=nil
        source?.cancel();source=nil
        grant?.close();grant=nil
        folder="";identity=nil;baseline=nil;finish=nil
        phase=next;dirty=false;remaining=0;expiry=0;nextScan=0
    }
}
