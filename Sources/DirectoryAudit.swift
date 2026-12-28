import Foundation
import CryptoKit
import Darwin

/// Identity checks are repeated for queued work. Never follow the final link.
struct LocalNode:Equatable,Hashable,Sendable {
    let volume:dev_t
    let inode:ino_t
    let owner:uid_t
    let mode:mode_t
    let links:UInt16
    let bytes:Int64
    let modified:Int
    let modifiedNanos:Int
    let changed:Int
    let changedNanos:Int
    let flags:UInt32
    init(_ state:stat) {
        volume=state.st_dev;inode=state.st_ino;owner=state.st_uid
        mode=state.st_mode;links=state.st_nlink;bytes=state.st_size
        modified=state.st_mtimespec.tv_sec;modifiedNanos=state.st_mtimespec.tv_nsec
        changed=state.st_ctimespec.tv_sec;changedNanos=state.st_ctimespec.tv_nsec;flags=state.st_flags
    }
    static func at(_ item:URL)->Self? {
        var info=stat()
        guard item.isFileURL,(item.host ?? "").isEmpty,!item.path.hasPrefix("/Network/"),
              item.withUnsafeFileSystemRepresentation({lstat($0,&info)})==0 else {return nil}
        return Self(info)
    }
    static func openFile(_ file:Int32)->Self? {
        var info=stat()
        guard fstat(file,&info)==0 else {return nil}
        return Self(info)
    }
    var folder:Bool {mode & S_IFMT == S_IFDIR}
    var regular:Bool {mode & S_IFMT == S_IFREG}
    var safeDocument:Bool {
        regular && mode & 0o111==0 && owner==getuid() && links==1 && bytes>0 &&
        flags & UInt32(SF_DATALESS | SF_IMMUTABLE | UF_IMMUTABLE | UF_HIDDEN)==0
    }
    func sameObject(_ previous:LocalNode)->Bool {
        inode==previous.inode && volume==previous.volume && owner==previous.owner && mode==previous.mode
    }
}

struct FolderIdentity:Sendable,Equatable {
    let root:URL
    let node:LocalNode
    init?(_ url:URL) {
        let path=url.standardizedFileURL
        guard let info=LocalNode.at(path),info.folder,
              let resources=try? path.resourceValues(forKeys:[.volumeIsLocalKey,.isAliasFileKey,.isUbiquitousItemKey]),
              resources.volumeIsLocal==true,resources.isAliasFile != true,resources.isUbiquitousItem != true else {return nil}
        let resolved=path.resolvingSymlinksInPath()
        guard LocalNode.at(resolved)==info else {return nil}
        root=resolved;node=info
    }
    var valid:Bool {LocalNode.at(root)?.sameObject(node)==true}
    var canClean:Bool {
        let temporary=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().pathComponents
        let actual=root.pathComponents
        // Inside our container the temporary root is itself under Library.
        // Permit its children only. A /Library directory elsewhere remains ineligible.
        let parts=(actual.starts(with:temporary) ? ["/","tmp"] + actual.dropFirst(temporary.count) : actual)
            .map{$0.lowercased()}
        guard parts.count>=3,!parts.contains("library"),!parts.contains("applications"),
              !parts.contains(where:{$0.hasPrefix(".") || $0.hasSuffix(".app") || $0.hasSuffix(".bundle")}),
              !["system","bin","sbin","usr","etc","dev","network","cores"].contains(parts[1])
        else {return false}
        if parts[1]=="users" && parts.count<4 {return false}
        return valid && node.owner==getuid()
    }
    func directChild(_ url:URL)->Bool {
        url.isFileURL && (url.host ?? "").isEmpty &&
            url.deletingLastPathComponent().standardizedFileURL.path==root.path
    }
}

struct AuditedFile:Identifiable,Sendable,Equatable {
    let id=UUID()
    let url:URL
    let node:LocalNode
    var trail:[FolderIdentity]=[]
    var name:String {url.lastPathComponent}
    var relative:String {(trail.map{$0.root.lastPathComponent}+[name]).joined(separator:"/")}
    func contained(in root:FolderIdentity)->Bool {
        guard root.canClean,trail.count<=FileReview.maxDepth else {return false}
        var parent=root
        for item in trail {
            guard item.canClean,parent.directChild(item.root),item.node.volume==root.node.volume,
                  item.root.resolvingSymlinksInPath().path==item.root.path else {return false}
            parent=item
        }
        return parent.directChild(url) && url.standardizedFileURL.path==url.path &&
              StudioFile.component(name,allowed:FileReview.allowed) && node.volume==root.node.volume
    }
    var size:Int64 {node.bytes}
    var readableSize:String {StudioFile.byteString(size)}
    var fresh:Bool {LocalNode.at(url)==node}
}

struct DuplicateSet:Identifiable,Sendable {
    let id=UUID()
    let fingerprint:Data
    var items:[AuditedFile]
    var space:Int64 {items.dropFirst().reduce(Int64(0)){$0+$1.size}}
}

struct FolderReport:Sendable {
    let directory:FolderIdentity
    var checked=0
    var ignored=0
    var partial=false
    var bytesRead:Int64=0
    var protectedCount=0
    var folderCount=0
    var files=[AuditedFile]()
    var duplicates=[DuplicateSet]()
    var redundant:Int64 {duplicates.reduce(0){$0+$1.space}}
}

/// Counts only. The progress channel never receives names, hashes or URLs.
/// During enumeration there is no denominator. Once the comparison list is
/// fixed, every inspected candidate consumes exactly one unit of work.
struct ReviewProgress:Equatable,Sendable {
    let count:Int
    let total:Int?
    var percent:Int? {
        guard let total,(1...FileReview.maxEntries).contains(total),(0...total).contains(count) else {return nil}
        return count*100/total
    }
    func label(_ ru:Bool)->String {
        if let total,percent != nil {return String(count)+" / "+String(total)}
        return (ru ? "Просмотрено · ":"Seen · ")+String(count)
    }
}

enum FileReview {
    static let maxEntries=3000
    static let maxDepth=4
    static let maxFolders=160
    static let maxHashSize:Int64=512*1024*1024
    static let readLimit:Int64=2*1024*1024*1024
    static let allowed=FileMove.allowed.union(["pptx","wav","flac","aac","mov","docx","xlsx","key","webp","aiff","heic"])
    // Identical data forks need not be interchangeable on macOS. Check
    // attribute sizes only. A nonempty fork, tag, Finder comment or an
    // uncertain answer keeps this file out of duplicate actions entirely.
    static let protectedAttributes=["com.apple.ResourceFork","com.apple.metadata:_kMDItemUserTags",
                                    "com.apple.metadata:kMDItemFinderComment"]
    private static func plainData(_ fd:Int32)->Bool {
        for key in protectedAttributes {
            let count=fgetxattr(fd,key,nil,0,0,0)
            guard count==0 || (count<0 && errno==ENOATTR) else {return false}
        }
        return true
    }
    static func digest(_ item:AuditedFile,in dir:FolderIdentity)->Data? {
        var excluded=false
        return digest(item,in:dir,excluded:&excluded)
    }
    private static func digest(_ item:AuditedFile,in dir:FolderIdentity,excluded:inout Bool)->Data? {
        guard item.contained(in:dir),item.node.safeDocument,item.size<=maxHashSize,
              item.node.volume==dir.node.volume,item.fresh,!Task.isCancelled else {return nil}
        let fd=item.url.withUnsafeFileSystemRepresentation {path -> Int32 in
            guard let path else {return -1}
            return Darwin.open(path,O_RDONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
        }
        guard fd>=0 else {return nil}
        defer {Darwin.close(fd)}
        guard LocalNode.openFile(fd)==item.node else {return nil}
        guard plainData(fd) else {excluded=true;return nil}
        var hash=SHA256()
        var bytes=[UInt8](repeating:0,count:262144)
        var remaining=item.size
        while remaining>0 {
            if Task.isCancelled {return nil}
            let amount=min(Int(remaining),bytes.count)
            let count=bytes.withUnsafeMutableBytes{data in Darwin.read(fd,data.baseAddress,amount)}
            guard count>0 else {return nil}
            bytes.withUnsafeBytes {buf in hash.update(bufferPointer:UnsafeRawBufferPointer(rebasing:buf.prefix(count)))}
            remaining-=Int64(count)
        }
        guard item.contained(in:dir),item.fresh,plainData(fd),LocalNode.openFile(fd)==item.node else {return nil}
        return Data(hash.finalize())
    }

    /// Enumerate one level at a time. Never ask Foundation to recurse into
    /// aliases, hidden trees, packages, foreign mounts or reserved folders.
    static func scan(_ url:URL,recursive:Bool=false,
                     progress:@Sendable (ReviewProgress)->Void={_ in})->FolderReport? {
        guard let dir=FolderIdentity(url),dir.canClean else {return nil}
        var out=FolderReport(directory:dir)
        var pending:[[FolderIdentity]]=[[]]
        var cursor=0
        var seen=Set<LocalNode>()
        var directories=Set<ino_t>([dir.node.inode])
        outer: while cursor<pending.count {
            let trail=pending[cursor]
            cursor+=1
            let parent=trail.last ?? dir
            guard dir.canClean,parent.valid,trail.allSatisfy(\.valid),!Task.isCancelled else {return nil}
            var failed=false
            guard let enumerator=FileManager.default.enumerator(at:parent.root,includingPropertiesForKeys:nil,
                options:[.skipsSubdirectoryDescendants,.skipsPackageDescendants,.skipsHiddenFiles],
                errorHandler:{_,_ in failed=true;return false}) else {
                if trail.isEmpty {return nil}
                out.partial=true;continue
            }
            out.folderCount+=1
            for case let file as URL in enumerator {
                if Task.isCancelled {return nil}
                if out.checked>=maxEntries {out.partial=true;break outer}
                out.checked+=1
                if out.checked==1 || out.checked.isMultiple(of:64) {
                    progress(ReviewProgress(count:out.checked,total:nil))
                }
                guard parent.directChild(file),let node=LocalNode.at(file),
                      (node.regular || node.folder),node.owner==getuid(),node.volume==dir.node.volume,
                      node.flags & UInt32(SF_DATALESS | UF_HIDDEN)==0,
                      let values=try? file.resourceValues(forKeys:[.isAliasFileKey,.isUbiquitousItemKey,.isPackageKey,.isHiddenKey]),
                      values.isAliasFile != true,values.isUbiquitousItem != true,values.isPackage != true,values.isHidden != true
                      else {out.ignored+=1;continue}
                if node.folder {
                    guard recursive,SoftwareReview.plain(file.lastPathComponent,limit:255),
                          let child=FolderIdentity(file),child.root.path==file.path,child.node==node,
                          child.canClean,directories.insert(node.inode).inserted else {out.ignored+=1;continue}
                    guard trail.count<maxDepth,pending.count<maxFolders else {out.partial=true;out.ignored+=1;continue}
                    pending.append(trail+[child])
                    continue
                }
                guard node.safeDocument,StudioFile.component(file.lastPathComponent,allowed:allowed),
                      seen.insert(node).inserted else {out.ignored+=1;continue}
                out.files.append(AuditedFile(url:file,node:node,trail:trail))
            }
            if failed || !parent.valid {out.partial=true}
        }
        out.files.sort {
            $0.size==$1.size ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.size>$1.size
        }
        let grouped=Dictionary(grouping:out.files,by:\.size)
        var eligible=[[AuditedFile]]()
        var budget=readLimit
        var total=0
        for size in grouped.keys.sorted() {
            if Task.isCancelled {return nil}
            guard let candidates=grouped[size],candidates.count>1 else {continue}
            guard size<=maxHashSize,size<=budget/Int64(candidates.count) else {out.partial=true;continue}
            eligible.append(candidates)
            budget-=size*Int64(candidates.count)
            total+=candidates.count
        }
        var examined=0
        if total>0 {progress(ReviewProgress(count:0,total:total))}
        for candidates in eligible {
            var byHash=[Data:[AuditedFile]]()
            for item in candidates {
                guard !Task.isCancelled else {return nil}
                var excluded=false
                if let hash=digest(item,in:dir,excluded:&excluded) {
                    out.bytesRead+=item.size
                    byHash[hash,default:[]].append(item)
                } else if excluded {out.protectedCount+=1}
                else {out.bytesRead+=item.size;out.partial=true}
                guard !Task.isCancelled else {return nil}
                examined+=1
                if examined==total || examined.isMultiple(of:16) || item.size>1_048_576 {
                    progress(ReviewProgress(count:examined,total:total))
                }
            }
            for (key,list) in byHash where list.count>=2 {
                guard list.allSatisfy(\.fresh) else {out.partial=true;continue}
                let ordered=list.sorted{
                    $0.node.modified==$1.node.modified ?
                    $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.node.modified<$1.node.modified
                }
                out.duplicates.append(DuplicateSet(fingerprint:key,items:ordered))
            }
        }
        out.duplicates.sort{$0.space==$1.space ? $0.items[0].name<$1.items[0].name : $0.space>$1.space}
        guard dir.valid,!Task.isCancelled else {return nil}
        return out
    }
}

struct RecyclePlan:Identifiable,Sendable {
    let id=UUID()
    let folder:FolderIdentity
    let retained:AuditedFile
    let copy:AuditedFile
    let fingerprint:Data
    init?(report:FolderReport,group:UUID,keep:UUID,trash:UUID) {
        guard let section=report.duplicates.first(where:{$0.id==group}),
              let original=section.items.first(where:{$0.id==keep}),
              let candidate=section.items.first(where:{$0.id==trash}),
              original.id != candidate.id,original.node.inode != candidate.node.inode,original.size==candidate.size,
              original.contained(in:report.directory),candidate.contained(in:report.directory)
        else {return nil}
        folder=report.directory;retained=original;copy=candidate;fingerprint=section.fingerprint
    }
    func verify()->Bool {
        folder.canClean && retained.fresh && copy.fresh &&
        FileReview.digest(retained,in:folder)==fingerprint &&
        FileReview.digest(copy,in:folder)==fingerprint &&
        !Task.isCancelled && retained.fresh && copy.fresh && folder.valid
    }
    func recycle()->Bool {
        guard retained.contained(in:folder),copy.contained(in:folder),retained.fresh,copy.fresh else {return false}
        var error:NSError?
        var ok=false
        let coordinator=NSFileCoordinator()
        coordinator.coordinate(readingItemAt:retained.url,options:.withoutChanges,writingItemAt:copy.url,
                               options:.forDeleting,error:&error) {original,duplicate in
            guard original==retained.url,duplicate==copy.url,!Task.isCancelled,
                  folder.canClean,retained.fresh,copy.fresh else {return}
            guard verify() else {return}
            do {
                try FileManager.default.trashItem(at:duplicate,resultingItemURL:nil)
                ok=true
            } catch {ok=false}
        }
        return ok && error==nil
    }
}

struct RecycleBatch:Identifiable,Sendable {
    let id=UUID()
    let steps:[RecyclePlan]
    let bytes:Int64
    static let limit=8
    init?(_ plans:[RecyclePlan]) {
        guard let first=plans.first,plans.count<=Self.limit,
              Set(plans.map(\.copy.id)).count==plans.count,
              Set(plans.map(\.copy.node.inode)).count==plans.count,
              Set(plans.map(\.copy.node.inode)).isDisjoint(with:Set(plans.map(\.retained.node.inode))),
              plans.allSatisfy({$0.folder==first.folder && $0.copy.size>0 && $0.copy.size<=FileReview.maxHashSize}) else {return nil}
        let sum=plans.reduce(Int64(0)){$0+$1.copy.size}
        guard sum<=FileReview.readLimit/2 else {return nil}
        steps=plans;bytes=sum
    }
    func matches(_ report:FolderReport,keepers:[UUID:UUID])->Bool {
        steps.allSatisfy {plan in
            guard plan.folder==report.directory,let group=report.duplicates.first(where:{$0.items.contains(plan.copy)}),
                  group.items.contains(plan.retained),plan.fingerprint==group.fingerprint,
                  let retained=keepers[group.id] ?? group.items.first?.id else {return false}
            return plan.retained.id==retained && plan.copy.id != retained
        }
    }
    func ready()->Bool {steps.allSatisfy{$0.verify()}}
    func recycle()->Int {
        guard ready() else {return 0}
        var n=0
        for step in steps {
            guard !Task.isCancelled,step.recycle() else {break}
            n+=1
        }
        return n
    }
}
