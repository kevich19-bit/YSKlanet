import AppKit
import UniformTypeIdentifiers
import Darwin

struct FileStamp:Equatable,Sendable {
    let identity:UInt64
    let size:Int64
    let modified:Double
    static func read(_ url:URL) -> FileStamp? {
        var info=stat()
        guard url.isFileURL,
              url.withUnsafeFileSystemRepresentation({lstat($0,&info)})==0,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o111 == 0,info.st_size>=0 else {return nil}
        return FileStamp(identity:info.st_ino,size:info.st_size,
                         modified:Double(info.st_mtimespec.tv_sec)+Double(info.st_mtimespec.tv_nsec)/1e9)
    }
}

enum StudioFile {
    static let still:Set<String>=["png","jpg","jpeg","heic","heif","webp","bmp","tif","tiff","gif","avif"]
    static let movies:Set<String>=["mp4","m4v","mov"]
    static let sound:Set<String>=["mp3","m4a","caf","aif","aiff","wav","flac","aac"]
    static let readable=still.union(movies).union(sound)
    static let watchable=readable.union(["mkv","webm","zip","pdf","psd","part","download","crdownload","tmp","srt","txt","md","dmg","7z"])
    static let text:Set<String>=["txt","md","srt","vtt"]
    static var exportable:Set<String> {text.union(["jpg","png","tiff","heic","ics","json"])}
    static func component(_ name:String,allowed:Set<String>)->Bool {
        guard !name.isEmpty,!name.hasPrefix("."),name.utf8.count<=240,
              !name.contains("/"),!name.contains(":"),!name.contains("\\"),
              name==name.trimmingCharacters(in:.whitespacesAndNewlines),
              name.rangeOfCharacter(from:.controlCharacters)==nil,
              !name.unicodeScalars.contains(where:{$0.properties.generalCategory == .format})
        else {return false}
        let ext=(name as NSString).pathExtension.lowercased()
        return allowed.contains(ext)
    }
    static func byteString(_ n:Int64)->String {
        ByteCountFormatter.string(fromByteCount:n,countStyle:.file)
    }
    static func timeString(_ seconds:Double)->String {
        guard seconds.isFinite,seconds>=0,seconds<315_360_000 else {return "—"}
        let total=Int(seconds.rounded(.down))
        return String(format:"%02d:%02d:%02d",total/3600,(total/60)%60,total%60)
    }
    // Exclusive create. Never replace a file, traverse a final symlink or write executable bits.
    static func create(_ data:Data,at url:URL,extension type:String) throws {
        guard url.isFileURL,(url.host ?? "").isEmpty,!url.path.hasPrefix("/Network/"),
              !data.isEmpty, data.count<=80*1024*1024,
              exportable.contains(type),component(url.lastPathComponent,allowed:[type])
        else {throw CocoaError(.fileWriteInvalidFileName)}
        let fd=url.withUnsafeFileSystemRepresentation { pointer -> Int32 in
            guard let pointer else {return -1}
            return Darwin.open(pointer,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW_ANY|O_CLOEXEC,mode_t(0o600))
        }
        guard fd>=0 else {throw CocoaError(.fileWriteFileExists)}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        do {
            try handle.write(contentsOf:data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            // Never remove a path after an I/O failure: another process may have replaced it.
            throw error
        }
    }
}

@MainActor
final class LocalAccess {
    private(set) var closed=false
    let url:URL
    let kind:Material.Kind
    private let scoped:Bool
    init?(_ target:URL,kind:Material.Kind) {
        guard target.isFileURL else {return nil}
        let access=target.startAccessingSecurityScopedResource()
        guard (kind == .file || kind == .folder),ShelfAccess.classify(target)==kind else {
            if access {target.stopAccessingSecurityScopedResource()}
            return nil
        }
        self.url=target
        self.kind=kind
        self.scoped=access
    }
    convenience init?(_ material:Material) {
        guard let bookmark=material.bookmark, material.valid else {return nil}
        var stale=false
        guard let target=try? URL(resolvingBookmarkData:bookmark,options:[.withSecurityScope,.withoutUI,.withoutMounting],
                                  relativeTo:nil,bookmarkDataIsStale:&stale) else {return nil}
        self.init(target,kind:material.kind)
    }
    func close() {
        guard !closed else {return}
        if scoped {url.stopAccessingSecurityScopedResource()}
        closed=true
    }
    deinit {
        if scoped, !closed {url.stopAccessingSecurityScopedResource()}
    }
    func watchTarget(_ filename:String?) -> URL? {
        guard !closed,let filename else { return !closed && kind == .file ? url:nil }
        guard kind == .folder, StudioFile.component(filename,allowed:StudioFile.watchable) else {return nil}
        let target=url.appendingPathComponent(filename,isDirectory:false)
        guard target.standardizedFileURL.deletingLastPathComponent().path == url.standardizedFileURL.path else {return nil}
        return target
    }
}

extension EdgeModel {
    func selectLocal(folder:Bool=false,types:[UTType]=[],directory:URL?=nil,then:@escaping @MainActor (LocalAccess)->Void) {
        guard canUsePersonalUI else {return}
        let epoch=fileSession
        let picker=filePicker()
        if let directory {picker.directoryURL=directory}
        picker.canChooseFiles = !folder
        picker.canChooseDirectories=folder
        picker.allowsMultipleSelection=false
        if !types.isEmpty {picker.allowedContentTypes=types}
        picker.begin { [weak self] result in
            guard let self,self.canUsePersonalUI,self.fileSession==epoch,result == .OK,let url=picker.url else {return}
            guard let grant=LocalAccess(url,kind:folder ? .folder : .file) else {
                self.flash(self.l("Выберите обычный локальный файл или папку.","Choose a regular local file or folder."));return
            }
            then(grant)
        }
    }
    func saveAs(_ data:Data,name:String,ext:String,directory:URL?=nil) {
        guard canUsePersonalUI,!data.isEmpty,StudioFile.exportable.contains(ext) else {return}
        let grantSession=fileSession
        let panel=NSSavePanel()
        if let directory {panel.directoryURL=directory}
        panel.canCreateDirectories=true
        panel.allowsOtherFileTypes=false
        panel.nameFieldStringValue=name+"."+ext
        panel.message=l("Укажите новое имя. Существующий файл не заменяется.","Choose a new name. Existing files are never replaced.")
        if let type=UTType(filenameExtension:ext){panel.allowedContentTypes=[type]}
        panel.begin{[weak self] result in
            guard let self,self.canUsePersonalUI,self.fileSession==grantSession,result == .OK,let url=panel.url else {return}
            self.savingExports+=1
            let scoped=url.startAccessingSecurityScopedResource()
            Task {
                defer {
                    if scoped {url.stopAccessingSecurityScopedResource()}
                    self.savingExports-=1
                }
                let saved=await Task.detached(priority:.userInitiated){
                    do {try StudioFile.create(data,at:url,extension:ext);return true}
                    catch {return false}
                }.value
                self.flash(saved ? self.l("Файл создан","File created") :
                    self.l("Не удалось создать файл. Проверьте имя и место на диске.","Could not create file. Check name and disk space."))
            }
        }
    }
}
