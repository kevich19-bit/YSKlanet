import Foundation
import Darwin

/// A session-specific local staging folder. Recorders own a private URL. They
/// cannot truncate a pre-existing public file if another process uses its name.
struct MovieDestination:Sendable {
    let parent:FolderIdentity
    let stage:FolderIdentity
    let partial:URL
    let final:URL
    init?(_ url:URL,suffix:String) {
        guard ["mov","mp4","m4a","gif"].contains(suffix),let folder=FolderIdentity(url),folder.valid else {return nil}
        let nonce=UUID().uuidString
        let child=folder.root.appendingPathComponent("YSKlanet Session "+nonce,isDirectory:true)
        guard folder.directChild(child),child.withUnsafeFileSystemRepresentation({Darwin.mkdir($0,0o700)})==0,
              let own=FolderIdentity(child),own.node.owner==getuid(),own.node.volume==folder.node.volume,
              own.node.mode & 0o077==0,folder.valid,folder.directChild(own.root) else {return nil}
        parent=folder;stage=own
        partial=own.root.appendingPathComponent("Capture."+suffix,isDirectory:false)
        final=folder.root.appendingPathComponent("YSKlanet-"+nonce+"."+suffix,isDirectory:false)
    }
    var ready:Bool {
        parent.valid && stage.valid && parent.directChild(stage.root) && stage.directChild(partial) &&
        parent.directChild(final) && LocalNode.at(partial)==nil && LocalNode.at(final)==nil
    }
    func seal()->URL? {
        guard parent.valid,stage.valid,let previous=LocalNode.at(partial),previous.safeDocument,
              previous.volume==parent.node.volume,LocalNode.at(final)==nil else {return nil}
        let fd=partial.withUnsafeFileSystemRepresentation {file->Int32 in
            guard let file else {return -1}
            return Darwin.open(file,O_RDONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
        }
        guard fd>=0 else {return nil}
        defer {Darwin.close(fd)}
        guard LocalNode.openFile(fd)==previous,Darwin.fchmod(fd,0o600)==0,
              let candidate=LocalNode.openFile(fd),candidate.safeDocument,
              candidate.mode & 0o777==0o600,LocalNode.at(partial)==candidate,stage.valid,parent.valid else {return nil}
        let placed=partial.withUnsafeFileSystemRepresentation {source -> Int32 in
            final.withUnsafeFileSystemRepresentation {destination -> Int32 in
                guard let source,let destination else {return -1}
                return renamex_np(source,destination,UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY))
            }
        }
        guard placed==0,let published=LocalNode.openFile(fd),published==LocalNode.at(final),
              published.safeDocument,published.bytes==candidate.bytes,published.sameObject(candidate) else {return nil}
        return final
    }
    /// Only remove the empty directory we created. On a partial write, leave
    /// any file for the user to recover in their own chosen directory.
    func release() {
        guard parent.valid,stage.valid,parent.directChild(stage.root) else {return}
        _=stage.root.withUnsafeFileSystemRepresentation {Darwin.rmdir($0)}
    }
}
