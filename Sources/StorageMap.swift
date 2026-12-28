import Foundation
import Darwin

/// A one-shot, bounded inventory of logical file lengths. Never opens regular files.
struct StorageMap: Sendable, Equatable {
    struct Entry: Identifiable, Sendable, Equatable {
        let id: Int
        let name: String
        let bytes: Int64
        let directory: Bool
    }
    private(set) var rows: [Entry] = []
    private(set) var checked = 0
    private(set) var ignored = 0
    private(set) var partial = false
    private(set) var files = 0
    static let maximum = 30_000
    static func scan(_ root: URL, limit: Int = maximum) -> Self? {
        guard root.isFileURL, (root.host ?? "").isEmpty, !root.path.hasPrefix("/Network/"),
              root.standardizedFileURL.pathComponents.count > 1, (1...maximum).contains(limit),
              !Task.isCancelled else {return nil}
        let fd = root.withUnsafeFileSystemRepresentation { path in
            guard let path else {return Int32(-1)}
            return Darwin.open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY)
        }
        guard fd >= 0 else {return nil}
        var info = stat()
        var fs = statfs()
        guard fstat(fd,&info) == 0, fstatfs(fd,&fs) == 0, fs.f_flags & UInt32(MNT_LOCAL) != 0,
              info.st_flags & UInt32(SF_DATALESS) == 0 else {Darwin.close(fd);return nil}
        var cursor = Walker(device:info.st_dev, limit:limit)
        guard cursor.visit(fd, depth:0) != nil, !Task.isCancelled else {return nil}
        cursor.report.rows.sort {a,b in a.bytes != b.bytes ? a.bytes > b.bytes : a.name < b.name}
        cursor.report.rows = Array(cursor.report.rows.prefix(8))
        return cursor.report
    }

    private struct Walker {
        let device: dev_t
        let limit: Int
        let end = ContinuousClock.now.advanced(by:.seconds(6))
        var seen = Set<ino_t>()
        var report = StorageMap()
        var exhausted = false
        mutating func markIncomplete() {
            report.ignored += 1
            report.partial = true
        }

        // A failed root listing must not look like a successful empty folder.
        // Preserve the readable part of a child, marking any gaps explicitly.
        mutating func visit(_ fd: Int32, depth: Int) -> Int64? {
            guard let directory = fdopendir(fd) else {
                Darwin.close(fd)
                return nil
            }
            defer {closedir(directory)}
            var total: Int64 = 0
            while !exhausted {
                if Task.isCancelled || report.checked >= limit || ContinuousClock.now >= end {
                    report.partial = true
                    exhausted = true
                    break
                }
                errno = 0
                guard let entry = readdir(directory) else {
                    if errno != 0 {
                        guard depth > 0 else {return nil}
                        markIncomplete()
                    }
                    break
                }
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of:entry.pointee.d_name) {String(bytes:$0.prefix(length),encoding:.utf8)}
                if name == "." || name == ".." {continue}
                report.checked += 1
                guard let name, !name.isEmpty, !name.contains("/"), !name.hasPrefix("."),
                      name.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format})
                else {report.ignored += 1;continue}
                var state = stat()
                guard fstatat(fd,name,&state,AT_SYMLINK_NOFOLLOW) == 0 else {markIncomplete();continue}
                guard state.st_dev == device, state.st_flags & UInt32(SF_DATALESS | UF_HIDDEN) == 0,
                      seen.insert(state.st_ino).inserted else {report.ignored += 1;continue}
                let isDirectory = state.st_mode & S_IFMT == S_IFDIR
                let bytes: Int64
                if isDirectory {
                    guard depth < 12 else {markIncomplete();continue}
                    let child = openat(fd,name,O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    guard child >= 0 else {markIncomplete();continue}
                    var identity = stat()
                    guard fstat(child,&identity) == 0, identity.st_dev == device,
                          identity.st_ino == state.st_ino else {
                        Darwin.close(child);markIncomplete();continue
                    }
                    guard let subtotal = visit(child,depth:depth+1) else {markIncomplete();continue}
                    bytes = subtotal
                } else {
                    guard state.st_mode & S_IFMT == S_IFREG, state.st_size >= 0 else {report.ignored += 1;continue}
                    bytes = state.st_size
                    report.files += 1
                }
                guard bytes <= Int64.max - total else {report.partial = true;exhausted = true;break}
                total += bytes
                if depth == 0 && bytes > 0 {
                    report.rows.append(Entry(id:report.rows.count,name:name,bytes:bytes,directory:isDirectory))
                }
            }
            return total
        }
    }
}
