import Foundation
import AppKit
import Darwin

/// A replacement is always opt-in, limited to a per-user Applications folder
/// and a matching notarized build on a local read-only image. The old bundle
/// stays inside the explicitly selected folder. Never launch either copy.
struct AppUpgrade:Sendable,Equatable {
    let current:ApplicationRecord
    let offer:ApplicationRecord
    let folder:FolderIdentity

    struct Receipt:Sendable,Equatable {
        let installed:ApplicationRecord
        let saved:ApplicationRecord
        let folder:FolderIdentity
        let archive:FolderIdentity
    }
    enum Result:Sendable {
        case blocked(URL?)
        case review(URL)
        case done(Receipt)
    }
    static func home(_ url:URL,user:String=NSUserName())->Bool {
        guard url.isFileURL,(url.host ?? "").isEmpty,url.query==nil,url.fragment==nil,
              url.path==url.standardizedFileURL.path,!user.isEmpty,!user.hasPrefix("."),user != "Shared" else {return false}
        return url.pathComponents==["/","Users",user,"Applications"]
    }
    static func compatible(_ old:ApplicationRecord,_ next:ApplicationRecord)->Bool {
        guard old.otherDeveloper,next.otherDeveloper,old.trust == .notarized,next.trust == .notarized,
              old.comparison(with:next) == .newer,old.url.lastPathComponent==next.url.lastPathComponent,
              let original=old.seal,let fresh=next.seal,!original.isEmpty,!fresh.isEmpty,original != fresh,
              old.node.folder,next.node.folder else {return false}
        return true
    }
    static func offered(_ old:ApplicationRecord,_ next:ApplicationRecord)->Bool {
        compatible(old,next) && home(old.url.deletingLastPathComponent()) && old.mayRemove && next.mayInstall
    }
    private static func closed(_ id:String)->Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty
    }
    private static func samePackage(_ lhs:ApplicationRecord,_ rhs:ApplicationRecord)->Bool {
        lhs.seal != nil && lhs.seal==rhs.seal && lhs.trust == .notarized && rhs.trust == .notarized &&
        lhs.team==rhs.team && lhs.identifier==rhs.identifier && lhs.version==rhs.version && lhs.build==rhs.build
    }
    private static func directoryFD(_ directory:FolderIdentity)->Int32 {
        guard directory.valid,directory.node.owner==getuid() else {return -1}
        let fd=directory.root.withUnsafeFileSystemRepresentation {path -> Int32 in
            guard let path else {return -1}
            return Darwin.open(path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        }
        guard fd>=0 else {return -1}
        guard LocalNode.openFile(fd)?.sameObject(directory.node)==true else {Darwin.close(fd);return -1}
        return fd
    }
    private static func entry(_ fd:Int32,_ name:String)->LocalNode? {
        var info=stat()
        guard fstatat(fd,name,&info,AT_SYMLINK_NOFOLLOW)==0 else {return nil}
        return LocalNode(info)
    }
    /// Descriptor-relative swap has no missing-app window and no destructive
    /// fallback. A filesystem without atomic exchange support cannot upgrade.
    private static func swapEntries(_ folder:FolderIdentity,_ archive:FolderIdentity,name:String,
                                    before:LocalNode,after:LocalNode)->Bool {
        guard StudioFile.component(name,allowed:["app"]),folder.directChild(archive.root),
              archive.node.mode & 0o077==0,folder.node.volume==archive.node.volume,
              before.folder,after.folder,before.volume==folder.node.volume,after.volume==archive.node.volume,
              before.owner==getuid(),after.owner==getuid(),!before.sameObject(after) else {return false}
        let first=directoryFD(folder)
        guard first>=0 else {return false}
        defer {Darwin.close(first)}
        let second=directoryFD(archive)
        guard second>=0 else {return false}
        defer {Darwin.close(second)}
        guard entry(first,archive.root.lastPathComponent)?.sameObject(archive.node)==true,
              entry(first,name)==before,entry(second,name)==after,!Task.isCancelled else {return false}
        return renameatx_np(first,name,second,name,UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY))==0
    }

    private static func exchange(_ old:ApplicationRecord,_ staged:ApplicationRecord,
                                 folder:FolderIdentity,archive:FolderIdentity,returning:Bool)->Result {
        let saved=archive.root
        guard home(folder.root),old.mayRemove,folder.directChild(old.url),archive.directChild(staged.url),
              archive.root.lastPathComponent.hasPrefix("YSKlanet Backup "),
              returning ? compatible(staged,old):compatible(old,staged),
              closed(old.identifier),SoftwareReview.boundedBundle(old.url),SoftwareReview.boundedBundle(staged.url),
              SoftwareReview.inspect(old.url)==old,SoftwareReview.inspect(staged.url)==staged,
              closed(old.identifier),!Task.isCancelled,
              swapEntries(folder,archive,name:old.url.lastPathComponent,before:old.node,after:staged.node)
        else {return .blocked(saved)}
        guard let installed=SoftwareReview.inspect(old.url),let backup=SoftwareReview.inspect(staged.url),
              installed.node.sameObject(staged.node),backup.node.sameObject(old.node),
              samePackage(installed,staged),samePackage(backup,old)
        else {return .review(saved)}
        return .done(Receipt(installed:installed,saved:backup,folder:folder,archive:archive))
    }
    func perform()->Result {
        guard Self.offered(current,offer),Self.home(folder.root),folder.directChild(current.url),
              folder.node.owner==getuid(),folder.valid,Self.closed(current.identifier),
              SoftwareReview.inspect(current.url)==current,SoftwareReview.inspect(offer.url)==offer,
              SoftwareReview.boundedBundle(offer.url),!Task.isCancelled else {return .blocked(nil)}
        let fd=Self.directoryFD(folder)
        guard fd>=0 else {return .blocked(nil)}
        defer {Darwin.close(fd)}
        let name="YSKlanet Backup "+UUID().uuidString
        let path=folder.root.appendingPathComponent(name,isDirectory:true)
        guard mkdirat(fd,name,mode_t(0o700))==0 else {return .blocked(nil)}
        guard let archive=FolderIdentity(path),archive.node.owner==getuid(),archive.node.mode & 0o077==0,
              archive.root.path==path.path,Self.entry(fd,name)==archive.node,folder.valid,!Task.isCancelled else {return .blocked(path)}
        let pending=path.appendingPathComponent(offer.url.lastPathComponent,isDirectory:true)
        do {
            try FileManager.default.copyItem(at:offer.url,to:pending)
            guard let staged=SoftwareReview.inspect(pending),Self.samePackage(offer,staged),
                  SoftwareReview.inspect(offer.url)==offer else {return .blocked(path)}
            return Self.exchange(current,staged,folder:folder,archive:archive,returning:false)
        } catch {return .blocked(path)}
    }
    static func rollback(_ receipt:Receipt)->Result {
        exchange(receipt.installed,receipt.saved,folder:receipt.folder,archive:receipt.archive,returning:true)
    }

    #if EDGE_TESTS
    /// Exercise the filesystem primitive only on two test directories in the
    /// sandbox's temp root. This entry point is absent from both release slices.
    static func testExchange(_ folder:FolderIdentity,_ archive:FolderIdentity,
                             name:String,before:LocalNode,after:LocalNode)->Bool {
        let root=FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        guard folder.root.path.hasPrefix(root.path+"/"),folder.root.lastPathComponent.hasPrefix("swap-test-") else {return false}
        return swapEntries(folder,archive,name:name,before:before,after:after)
    }
    #endif
}
