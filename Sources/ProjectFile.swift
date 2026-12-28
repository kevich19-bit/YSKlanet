import Foundation
import Darwin

/// The active store never overwrites an earlier version. Prefer the newest
/// predecessor and fail closed if it is corrupt, linked, or changes while read.
struct ProjectFile {
    static let legacy="Projects-v1.json"
    static let previous="Projects-v2.json"
    static let current="Projects-v3.json"
    private let folder:FolderIdentity
    private let name:String
    private var expected:LocalNode?
    private enum Problem:Error {case unsafe, busy, changed, io}

    init(_ url:URL) throws {
        guard url.isFileURL,[Self.legacy,Self.current].contains(url.lastPathComponent),
              let folder=FolderIdentity(url.deletingLastPathComponent()),folder.node.owner==getuid(),
              folder.node.mode & 0o022 == 0 else {throw Problem.unsafe}
        self.folder=folder
        self.name=url.lastPathComponent
    }

    private func openRoot() throws ->Int32 {
        guard folder.valid else {throw Problem.changed}
        let fd=folder.root.withUnsafeFileSystemRepresentation {path -> Int32 in
            guard let path else {return -1}
            return Darwin.open(path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
        }
        guard fd>=0 else {throw Problem.io}
        guard LocalNode.openFile(fd)?.sameObject(folder.node)==true else {Darwin.close(fd);throw Problem.changed}
        return fd
    }

    private func entry(_ dir:Int32,_ leaf:String) throws ->LocalNode? {
        var info=stat()
        if fstatat(dir,leaf,&info,AT_SYMLINK_NOFOLLOW) != 0 {
            if errno==ENOENT {return nil}
            throw Problem.io
        }
        let node=LocalNode(info)
        guard node.safeDocument,node.bytes<=ProjectBook.maxBytes,node.mode & 0o022==0 else {throw Problem.unsafe}
        return node
    }

    mutating func read() throws ->ProjectBook? {
        let dir=try openRoot()
        defer {Darwin.close(dir)}
        let original=try entry(dir,name)
        let leaf:String
        if original==nil && name==Self.current {
            leaf = try entry(dir,Self.previous) != nil ? Self.previous:Self.legacy
        } else {leaf=name}
        guard let node=try entry(dir,leaf) else {
            guard original==nil else {throw Problem.changed}
            return nil
        }
        guard let data=BoundedRead.bytes(folder.root.appendingPathComponent(leaf),limit:ProjectBook.maxBytes),
              try entry(dir,leaf)==node,let book=ProjectBook.decode(data),folder.valid else {throw Problem.unsafe}
        if leaf==name {
            guard node==original else {throw Problem.changed}
            expected=node
        } else {
            guard try entry(dir,leaf)==node else {throw Problem.changed}
            if leaf==Self.legacy,try entry(dir,Self.previous) != nil {throw Problem.changed}
            try save(book)
        }
        return book
    }

    mutating func save(_ book:ProjectBook) throws {
        guard book.valid else {throw Problem.unsafe}
        let data=try JSONEncoder().encode(book)
        guard !data.isEmpty,data.count<=ProjectBook.maxBytes else {throw Problem.unsafe}
        let dir=try openRoot()
        defer {Darwin.close(dir)}
        // A nonblocking private lock plus a baseline check prevents two open
        // YSKlanet instances from silently overwriting each other's changes.
        let lock=openat(dir,".Projects.lock",O_RDWR|O_CREAT|O_EXLOCK|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC,mode_t(0o600))
        guard lock>=0 else {throw Problem.busy}
        defer {Darwin.close(lock)}
        guard let token=LocalNode.openFile(lock),token.regular,token.links==1,token.owner==getuid(),
              token.bytes==0,token.mode & 0o077==0,try entry(dir,name)==expected else {throw Problem.changed}
        let temp=".project-"+UUID().uuidString
        let fd=openat(dir,temp,O_CREAT|O_WRONLY|O_EXCL|O_NOFOLLOW|O_CLOEXEC,mode_t(0o600))
        guard fd>=0 else {throw Problem.io}
        var committed=false
        defer {
            if !committed,let opened=LocalNode.openFile(fd) {
                var state=stat()
                if fstatat(dir,temp,&state,AT_SYMLINK_NOFOLLOW)==0,LocalNode(state)==opened {
                    _=unlinkat(dir,temp,0)
                }
            }
            Darwin.close(fd)
        }
        try data.withUnsafeBytes {buf in
            guard let base=buf.baseAddress else {throw Problem.io}
            var offset=0
            while offset<buf.count {
                let size=Darwin.write(fd,base.advanced(by:offset),buf.count-offset)
                if size<0 && errno==EINTR {continue}
                guard size>0 else {throw Problem.io}
                offset+=size
            }
        }
        guard fchmod(fd,0o600)==0,fsync(fd)==0,let staged=LocalNode.openFile(fd),
              staged.bytes==data.count,staged.mode & 0o777==0o600,try entry(dir,temp)==staged,
              folder.valid,try entry(dir,name)==expected else {throw Problem.changed}
        let flags=UInt32(RENAME_NOFOLLOW_ANY | (expected==nil ? RENAME_EXCL:0))
        guard renameatx_np(dir,temp,dir,name,flags)==0 else {throw Problem.io}
        committed=true
        guard let written=try entry(dir,name),written.sameObject(staged),written==LocalNode.openFile(fd)
        else {throw Problem.changed}
        expected=written
    }
}
