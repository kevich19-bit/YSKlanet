import Foundation
import Darwin
import Observation

enum NamingRule:String,CaseIterable,Identifiable,Sendable {
    case sequence, prefix, suffix, replace, unchanged
    var id:String {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .sequence:ru ? "Нумерация":"Number"
        case .prefix:ru ? "В начало":"Prefix"
        case .suffix:ru ? "В конец":"Suffix"
        case .replace:ru ? "Заменить":"Replace"
        case .unchanged:ru ? "Только перенос":"Only move"
        }
    }
    func apply(_ original:String,base:String,needle:String,index:Int)->String? {
        guard StudioFile.component(original,allowed:FileMove.allowed),base.utf8.count<=120,needle.utf8.count<=120,
              (1...99999).contains(index) else {return nil}
        let stem=(original as NSString).deletingPathExtension
        let ext=(original as NSString).pathExtension
        let head:String
        switch self {
        case .sequence:head=base+String(format:"%03d",index)
        case .prefix:head=base+stem
        case .suffix:head=stem+base
        case .replace:
            guard !needle.isEmpty,stem.contains(needle) else {return nil}
            head=stem.replacingOccurrences(of:needle,with:base)
        case .unchanged:head=stem
        }
        let leaf=head+"."+ext
        guard !head.isEmpty,StudioFile.component(leaf,allowed:[ext.lowercased()]) else {return nil}
        return leaf
    }
}

struct FolderInventory:Sendable {
    let source:FolderIdentity
    let entries:[AuditedFile]
    static func scan(_ source:FolderIdentity)->Self? {
        guard source.canClean,let iterator=FileManager.default.enumerator(at:source.root,includingPropertiesForKeys:nil,
            options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles,.skipsPackageDescendants],
            errorHandler:{_,_ in false}) else {return nil}
        var entries=[AuditedFile]()
        var count=0
        for case let file as URL in iterator {
            count+=1
            if Task.isCancelled || count>1200 {return nil}
            guard source.directChild(file),StudioFile.component(file.lastPathComponent,allowed:FileMove.allowed),
                  let node=LocalNode.at(file),node.safeDocument,node.volume==source.node.volume,
                  let traits=try? file.resourceValues(forKeys:[.isAliasFileKey,.isUbiquitousItemKey]),
                  traits.isAliasFile != true,traits.isUbiquitousItem != true else {continue}
            entries.append(AuditedFile(url:file,node:node))
        }
        guard source.valid else {return nil}
        return FolderInventory(source:source,entries:entries.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending})
    }
}

struct FileSeries:Identifiable,Sendable {
    static let maximum=64
    struct Step:Identifiable,Sendable {
        var id:UUID {item.id}
        let item:AuditedFile
        let target:URL
        var nextName:String {target.lastPathComponent}
    }
    enum Status {case done,blocked,rolledBack,partial}
    struct Result:Sendable {
        let status:Status
        let undo:FileSeries?
    }
    let id=UUID()
    let from:FolderIdentity
    let to:FolderIdentity
    let steps:[Step]
    init?(from:FolderIdentity,to:FolderIdentity,steps:[Step]) {
        guard (1...Self.maximum).contains(steps.count),from.node.volume==to.node.volume else {return nil}
        var names=Set<String>()
        var sources=Set<ino_t>()
        for step in steps {
            let item=step.item
            let key=step.nextName.precomposedStringWithCanonicalMapping.lowercased()
            guard from.directChild(item.url),to.directChild(step.target),item.node.safeDocument,
                  item.node.volume==from.node.volume,FileMove.allowedPair(item.url,step.target),
                  names.insert(key).inserted,sources.insert(item.node.inode).inserted else {return nil}
        }
        self.from=from;self.to=to;self.steps=steps
    }
    private func ready(_ step:Step)->Bool {
        from.canClean && to.canClean && step.item.fresh && LocalNode.at(step.target)==nil
    }
    private static func rename(_ source:URL,_ target:URL)->Bool {
        source.withUnsafeFileSystemRepresentation {a in
            target.withUnsafeFileSystemRepresentation {b in
                guard let a,let b else {return false}
                return renamex_np(a,b,UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY))==0
            }
        }
    }
    /// Renames are atomic per file. A batch has compensating moves, not a
    /// filesystem transaction. Never roll back over someone else's edits.
    func execute()->Result {
        guard steps.allSatisfy(ready) else {return Result(status:.blocked,undo:nil)}
        var reversed=[Step]()
        var uncertain=false
        for step in steps {
            guard !Task.isCancelled,ready(step),Self.rename(step.item.url,step.target) else {break}
            let prior=step.item.node
            guard let node=LocalNode.at(step.target),node.sameObject(prior),node.safeDocument,
                  node.bytes==prior.bytes,node.modified==prior.modified,node.modifiedNanos==prior.modifiedNanos else {
                uncertain=true;break
            }
            reversed.insert(Step(item:AuditedFile(url:step.target,node:node),target:step.item.url),at:0)
        }
        if reversed.count==steps.count,let back=FileSeries(from:to,to:from,steps:reversed) {
            return Result(status:.done,undo:back)
        }
        var residual=[Step]()
        for step in reversed {
            guard from.canClean,to.canClean,step.item.fresh,LocalNode.at(step.target)==nil,
                  Self.rename(step.item.url,step.target) else {residual.append(step);continue}
            if LocalNode.at(step.target)?.sameObject(step.item.node) != true {uncertain=true}
        }
        if uncertain || !residual.isEmpty {
            return Result(status:.partial,undo:FileSeries(from:to,to:from,steps:residual))
        }
        return Result(status:reversed.isEmpty ? .blocked:.rolledBack,undo:nil)
    }
}

@Observable @MainActor
final class BatchDesk {
    enum Phase {case idle,reading,ready,writing,done,failed,blocked,partial,restored}
    private(set) var phase=Phase.idle
    private(set) var inventory:FolderInventory?
    private(set) var output:FolderIdentity?
    private(set) var selected=Set<UUID>()
    private(set) var undo:FileSeries?
    private(set) var receipt:FileSeries?
    var rule=NamingRule.sequence
    var base="Frame-"
    var find=""
    var first=1
    var query=""
    var writing:Bool {phase == .writing}
    var locked:Bool {writing || phase == .reading || receipt != nil}
    @ObservationIgnored private var inputAccess:LocalAccess?
    @ObservationIgnored private var outputAccess:LocalAccess?
    @ObservationIgnored private var task:Task<Void,Never>?
    var entries:[AuditedFile] {
        let input=inventory?.entries ?? []
        if query.isEmpty {return input}
        return input.filter{$0.name.localizedCaseInsensitiveContains(query)}
    }
    var plan:FileSeries? {
        guard let inventory,!selected.isEmpty,(1...99900).contains(first) else {return nil}
        let destination=output ?? inventory.source
        let marked=inventory.entries.filter{selected.contains($0.id)}
        let steps=marked.enumerated().compactMap {i,file -> FileSeries.Step? in
            guard let name=rule.apply(file.name,base:base,needle:find,index:first+i) else {return nil}
            return .init(item:file,target:destination.root.appendingPathComponent(name))
        }
        guard steps.count==selected.count else {return nil}
        return FileSeries(from:inventory.source,to:destination,steps:steps)
    }
    func choose(_ grant:LocalAccess,requested:Set<String>=[],move:Bool=false) {
        guard !locked else {grant.close();return}
        reset()
        guard grant.kind == .folder,!grant.closed,let identity=FolderIdentity(grant.url),identity.canClean else {
            grant.close();phase = .failed;return
        }
        inputAccess=grant
        phase = .reading
        task=Task { [weak self] in
            let worker=Task.detached(priority:.utility){FolderInventory.scan(identity)}
            let result=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard let self,!Task.isCancelled,inputAccess === grant else {return}
            inventory=result;task=nil
            guard let result else {reset();phase = .failed;return}
            if !requested.isEmpty {
                let hits=result.entries.filter{requested.contains($0.name.precomposedStringWithCanonicalMapping)}
                guard hits.count==requested.count,hits.count<=FileSeries.maximum,
                      Set(hits.map{$0.name.precomposedStringWithCanonicalMapping})==requested else {
                    reset();phase = .blocked;return
                }
                selected=Set(hits.map(\.id))
                if move {rule = .unchanged}
            }
            phase = .ready
        }
    }
    func destination(_ grant:LocalAccess?) {
        guard !locked,let inventory else {grant?.close();return}
        if let grant {
            guard grant.kind == .folder,!grant.closed,let dir=FolderIdentity(grant.url),dir.canClean,
                  dir.node.volume==inventory.source.node.volume else {grant.close();phase = .blocked;return}
            output=dir
        } else {output=nil}
        outputAccess?.close();outputAccess=grant;phase = .ready
    }
    func toggle(_ id:UUID) {
        guard !locked,inventory?.entries.contains(where:{$0.id==id})==true else {return}
        if selected.contains(id) {selected.remove(id)}
        else if selected.count<FileSeries.maximum {selected.insert(id)}
        phase = .ready
    }
    func markVisible(_ yes:Bool) {
        guard !locked else {return}
        selected=yes ? Set(entries.prefix(FileSeries.maximum).map(\.id)):[]
    }
    func apply(_ confirmed:FileSeries,backward:Bool) {
        guard !writing else {return}
        guard let current=backward ? undo:plan,inputAccess?.closed==false,
              current.from==confirmed.from,current.to==confirmed.to,current.steps.count==confirmed.steps.count,
              zip(current.steps,confirmed.steps).allSatisfy({$0.item==$1.item && $0.target==$1.target}),
              backward || receipt==nil else {phase = .blocked;return}
        phase = .writing
        task=Task { [weak self] in
            let attempt=await Task.detached(priority:.userInitiated){confirmed.execute()}.value
            guard let self else {return}
            task=nil
            switch attempt.status {
            case .done:
                if backward {phase = .restored;reset();phase = .restored}
                else {receipt=confirmed;undo=attempt.undo;phase = .done}
            case .blocked,.rolledBack:phase = .blocked
            case .partial:
                receipt=confirmed;undo=backward ? nil:attempt.undo;phase = .partial
            }
        }
    }
    func reset() {
        guard !writing else {return}
        task?.cancel();task=nil
        inputAccess?.close();inputAccess=nil
        outputAccess?.close();outputAccess=nil
        undo=nil;receipt=nil;selected=[];inventory=nil;output=nil
        base="Frame-";find="";first=1;query="";rule = .sequence;phase = .idle
    }
}
