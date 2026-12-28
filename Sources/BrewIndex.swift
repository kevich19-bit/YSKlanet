import Foundation
import Darwin
import AppKit
import Observation

enum BoundedRead {
    static func bytes(_ url:URL,limit:Int)->Data? {
        guard limit>0,limit<=16_777_216,let expected=LocalNode.at(url),expected.regular,
              expected.bytes>0,expected.bytes<=limit,expected.flags & UInt32(SF_DATALESS)==0,
              let info=try? url.resourceValues(forKeys:[.volumeIsLocalKey,.isAliasFileKey,.isUbiquitousItemKey]),
              info.volumeIsLocal==true,info.isAliasFile != true,info.isUbiquitousItem != true else {return nil}
        let fd=url.withUnsafeFileSystemRepresentation {path -> Int32 in
            guard let path else {return -1}
            return Darwin.open(path,O_RDONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
        }
        guard fd>=0 else {return nil}
        defer {Darwin.close(fd)}
        guard LocalNode.openFile(fd)==expected else {return nil}
        var out=Data(count:Int(expected.bytes))
        let complete=out.withUnsafeMutableBytes {p in
            guard let base=p.baseAddress else {return false}
            var offset=0
            while offset<p.count {
                if Task.isCancelled {return false}
                let n=Darwin.read(fd,base.advanced(by:offset),p.count-offset)
                guard n>0 else {return false}
                offset+=n
            }
            return true
        }
        guard complete,LocalNode.openFile(fd)==expected,LocalNode.at(url)==expected else {return nil}
        return out
    }
}

enum BrewKind:String,CaseIterable,Sendable {
    case formula="Cellar", cask="Caskroom"
    var flag:String {self == .cask ? "--cask":"--formula"}
}
struct BrewEntry:Identifiable,Equatable,Sendable {
    let name:String
    let kind:BrewKind
    let versions:[String]
    let url:URL
    var id:String {kind.rawValue+"/"+name}
    var manualVersion:String?
    var pinned=false
    var namespaced=false
    var plannable:Bool {
        guard let manualVersion,!pinned,!namespaced,BrewIndex.token(name),
              BrewIndex.version(manualVersion),!versions.contains(manualVersion),manualVersion.lowercased() != "latest",
              (1...64).contains(versions.count),Set(versions).count==versions.count,versions.allSatisfy(BrewIndex.version)
        else {return false}
        return true
    }
}

enum BrewAction:String,Identifiable,CaseIterable {
    case info,upgrade,dependencies,dryRun,pin,unpin
    var id:String {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .info:ru ? "Информация":"Info"
        case .upgrade:ru ? "Обновление":"Upgrade"
        case .dependencies:ru ? "Зависимости":"Dependencies"
        case .dryRun:ru ? "Пробное обновление":"Dry run"
        case .pin:ru ? "Закрепить версию":"Pin"
        case .unpin:ru ? "Снять закрепление":"Unpin"
        }
    }
    func command(for item:BrewEntry)->String? {
        guard BrewIndex.token(item.name) else {return nil}
        if item.namespaced && ![.info,.dependencies].contains(self) {return nil}
        if item.pinned && [.upgrade,.dryRun,.pin].contains(self) {return nil}
        let verb=self == .dependencies ? "deps":self == .dryRun ? "upgrade --dry-run":rawValue
        return "brew \(verb) \(item.kind.flag) \(item.name)"
    }
}

struct BrewNotice:Decodable,Sendable {
    let name:String
    let installed_versions:[String]
    let current_version:String
    let pinned:Bool?
}
struct BrewOutdated:Decodable,Sendable {
    let formulae:[BrewNotice]
    let casks:[BrewNotice]
    static func parse(_ data:Data)->Self? {
        guard data.count<=2_097_152,let report=try? JSONDecoder().decode(Self.self,from:data),
              report.formulae.count+report.casks.count<=5000 else {return nil}
        for item in report.formulae+report.casks {
            let parts=item.name.components(separatedBy:"/")
            guard (parts.count==1 || parts.count==3),parts.allSatisfy(BrewIndex.token),
                  BrewIndex.version(item.current_version),(1...64).contains(item.installed_versions.count),
                  item.installed_versions.allSatisfy(BrewIndex.version) else {return nil}
        }
        return report
    }
}

struct BrewIndex:Sendable {
    let directory:FolderIdentity
    let kind:BrewKind
    var entries:[BrewEntry]
    var partial=false
    var updates:Int {entries.filter{$0.manualVersion != nil}.count}
    // Package names are untrusted filesystem data. Only bare, non-option
    // ASCII package tokens can ever enter a copyable command.
    static func token(_ name:String)->Bool {
        guard let first=name.utf8.first,name.utf8.count<=90,
              (97...122).contains(first) || (48...57).contains(first),!name.contains("..") else {return false}
        return name.utf8.allSatisfy{(97...122).contains($0) || (48...57).contains($0) || [43,45,46,64,95].contains($0)}
    }
    static func version(_ value:String)->Bool {
        !value.isEmpty && value.utf8.count<=110 && !value.hasPrefix(".") &&
        value.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) ||
            (48...57).contains($0) || [43,44,45,46,58,95,126].contains($0) }
    }
    static func scan(_ url:URL)->Self? {
        guard let dir=FolderIdentity(url),let kind=BrewKind(rawValue:dir.root.lastPathComponent),
              let iterator=FileManager.default.enumerator(at:dir.root,includingPropertiesForKeys:nil,
                options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles,.skipsPackageDescendants]) else {return nil}
        var entries=[BrewEntry]()
        var partial=false
        var children=0
        for (i,candidate) in iterator.enumerated() {
            if Task.isCancelled {return nil}
            if i>=3000 || children>=12_000 {partial=true;break}
            guard let child=candidate as? URL,dir.directChild(child),token(child.lastPathComponent),
                  let node=LocalNode.at(child),node.volume==dir.node.volume,node.folder,
                  let versions=FileManager.default.enumerator(at:child,includingPropertiesForKeys:nil,
                    options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles,.skipsPackageDescendants]) else {continue}
            var found=[String]()
            for (j,element) in versions.enumerated() {
                if j>=64 || children>=12_000 {partial=true;break}
                children+=1
                guard let item=element as? URL,item.deletingLastPathComponent().path==child.path,
                      let file=LocalNode.at(item),file.volume==dir.node.volume,file.folder,
                      version(item.lastPathComponent) else {continue}
                found.append(item.lastPathComponent)
            }
            guard !found.isEmpty,LocalNode.at(child)==node else {continue}
            let ordered=found.sorted{$0.localizedStandardCompare($1) == .orderedDescending}
            entries.append(BrewEntry(name:child.lastPathComponent,kind:kind,versions:ordered,url:child))
        }
        guard dir.valid,!Task.isCancelled else {return nil}
        return BrewIndex(directory:dir,kind:kind,entries:entries.sorted{$0.name<$1.name},partial:partial)
    }
    mutating func apply(_ report:BrewOutdated) {
        let options=kind == .formula ? report.formulae:report.casks
        let grouped=Dictionary(grouping:options){String($0.name.split(separator:"/").last ?? "")}
        for i in entries.indices {
            entries[i].manualVersion=nil;entries[i].pinned=false
            entries[i].namespaced=false
            guard let list=grouped[entries[i].name],list.count==1,let item=list.first,
                  !Set(entries[i].versions).isDisjoint(with:item.installed_versions) else {continue}
            entries[i].namespaced=item.name != entries[i].name
            entries[i].manualVersion=item.current_version
            entries[i].pinned=item.pinned ?? false
        }
    }
    var markdown:String {
        let rows=entries.map { item in
            "- "+item.name+" · "+item.versions.joined(separator:", ")+(item.manualVersion.map{" → "+$0} ?? "")
        }
        return "# Homebrew · "+kind.rawValue+"\n\n"+rows.joined(separator:"\n")+"\n"
    }
}

struct BrewPlan:Encodable,Sendable {
    struct Line:Encodable,Equatable,Sendable {
        let name:String
        let installed:[String]
        let reported:String
    }
    static let maxItems=12
    let format="ysklanet.brew.1"
    let kind:String
    let entries:[Line]
    init?(_ items:[BrewEntry]) {
        guard let first=items.first,items.count<=Self.maxItems,
              items.allSatisfy({$0.kind==first.kind && $0.plannable}),
              Set(items.map(\.name)).count==items.count else {return nil}
        kind=first.kind.rawValue
        entries=items.sorted{$0.name<$1.name}.map{Line(name:$0.name,installed:$0.versions.sorted(),reported:$0.manualVersion ?? "")}
    }
    var preview:String {
        let flag=kind==BrewKind.formula.rawValue ? "--formula":"--cask"
        return "brew upgrade --dry-run "+flag+" "+entries.map(\.name).joined(separator:" ")
    }
    var data:Data? {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        return try? encoder.encode(self)
    }
    var brewfile:String {
        let verb=kind==BrewKind.formula.rawValue ? "brew":"cask"
        return entries.map{verb+" \""+$0.name+"\""}.joined(separator:"\n")+"\n"
    }
}

@Observable @MainActor
final class BrewDesk {
    private(set) var index:BrewIndex?
    private(set) var grant:LocalAccess?
    private(set) var scanning=false
    private(set) var error=false
    private(set) var hasReport=false
    private(set) var chosen=Set<String>()
    var plan:BrewPlan? {
        guard let index,!chosen.isEmpty else {return nil}
        return BrewPlan(index.entries.filter{chosen.contains($0.id)})
    }
    func toggle(_ item:BrewEntry) {
        guard !scanning,item.plannable,index?.entries.contains(item)==true else {return}
        if chosen.contains(item.id) {chosen.remove(item.id)}
        else if chosen.count<BrewPlan.maxItems {chosen.insert(item.id)}
    }
    func deselect() {chosen=[]}
    var command:BrewEntry?
    var action=BrewAction.info
    @ObservationIgnored private var current:Task<Void,Never>?
    @ObservationIgnored private var generation:UInt64=0
    func start(_ access:LocalAccess) {
        reset()
        guard access.kind == .folder else {access.close();error=true;return}
        grant=access
        let url=access.url
        let ticket=generation
        scanning=true
        current=Task { [weak self] in
            let job=Task.detached(priority:.utility){BrewIndex.scan(url)}
            let result=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
            guard let self,!Task.isCancelled,generation==ticket else {return}
            index=result;error=result==nil;scanning=false;current=nil
        }
    }
    func importReport(_ file:SessionSelection) {
        guard !scanning,index != nil else {file.close();return}
        let url=file.url
        let ticket=generation
        scanning=true
        current=Task { [weak self] in
            defer {file.close()}
            let result=await Task.detached(priority:.utility){ ()->BrewOutdated? in
                guard let data=BoundedRead.bytes(url,limit:2_097_152) else {return nil}
                return BrewOutdated.parse(data)
            }.value
            guard let self,generation==ticket,!Task.isCancelled else {return}
            chosen=[]
            command=nil
            if let result {index?.apply(result);hasReport=true}
            else {index?.apply(BrewOutdated(formulae:[],casks:[]));hasReport=false}
            error=result==nil;scanning=false;current=nil
        }
    }
    func reset() {
        generation &+= 1
        current?.cancel();current=nil
        grant?.close();grant=nil
        index=nil;scanning=false;error=false;hasReport=false;command=nil;chosen=[];action = .info
    }
}
