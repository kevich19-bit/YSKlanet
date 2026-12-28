import Foundation

@main enum StorageChecks {
    static func main() throws {
        let fm = FileManager.default
        guard let canonical = realpath(fm.temporaryDirectory.path,nil) else {fatalError("Temporary root unavailable")}
        defer {free(canonical)}
        let temp = URL(fileURLWithPath:String(cString:canonical)).appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer {try? fm.removeItem(at:temp)}
        precondition(StorageMap.scan(temp) == StorageMap())
        precondition(StorageMap.scan(temp.appendingPathComponent("missing")) == nil)

        let restricted = temp.appendingPathComponent("restricted")
        try fm.createDirectory(at: restricted, withIntermediateDirectories: false)
        try Data(repeating:1,count:11).write(to:restricted.appendingPathComponent("readable"))
        if geteuid() != 0 {
            let denied = restricted.appendingPathComponent("denied")
            try fm.createDirectory(at: denied, withIntermediateDirectories: false)
            defer {try? fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:denied.path)}
            try fm.setAttributes([.posixPermissions:0o000],ofItemAtPath:denied.path)
            precondition(StorageMap.scan(denied) == nil)
            let limited = StorageMap.scan(restricted)
            precondition(limited?.partial == true && limited?.ignored == 1)
            precondition(limited?.rows.map(\.bytes) == [11])
        }
        var deep = restricted
        for _ in 0..<13 {deep = deep.appendingPathComponent("level")}
        try fm.createDirectory(at: deep, withIntermediateDirectories: true)
        try Data(repeating:1,count:99).write(to:deep.appendingPathComponent("below-limit"))
        let truncated = StorageMap.scan(restricted)
        precondition(truncated?.partial == true && truncated?.ignored == 1)
        precondition(truncated?.rows.map(\.bytes) == [11])

        let root = temp.appendingPathComponent("area")
        let folder = root.appendingPathComponent("Файлы")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let a = folder.appendingPathComponent("a")
        try Data(repeating:1,count:80).write(to:a)
        try fm.linkItem(at:a,to:folder.appendingPathComponent("hard"))
        try Data(repeating:2,count:7).write(to:root.appendingPathComponent("b"))
        try Data(repeating:1,count:300).write(to:temp.appendingPathComponent("outside"))
        try Data(repeating:1,count:90).write(to:root.appendingPathComponent(".hidden"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("up"),withDestinationURL:temp)
        try fm.createSymbolicLink(at:temp.appendingPathComponent("link"),withDestinationURL:root)
        let value = StorageMap.scan(root)
        precondition(value?.files==2 && value?.ignored==3 && value?.partial==false)
        precondition(value?.rows.map(\.bytes)==[80,7] && value?.rows.first?.name=="Файлы")
        precondition(StorageMap.scan(temp.appendingPathComponent("link"))==nil)
        precondition(StorageMap.scan(root,limit:1)?.partial==true)
        precondition(StorageMap.scan(a)==nil && StorageMap.scan(URL(fileURLWithPath:"/"))==nil)
        precondition(StorageMap.scan(root,limit:30_001)==nil)
        for i in 1...15 {try Data(repeating:3,count:i).write(to:root.appendingPathComponent("item\(i)"))}
        precondition(StorageMap.scan(root)?.rows.map(\.bytes)==[80,15,14,13,12,11,10,9])
        print("PASS StorageMap: empty and missing folders, partial results, depth, Unicode, sizes, hard links, hidden files, symlinks, root refusal, limits, ranking")
    }
}
