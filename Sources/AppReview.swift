import Foundation
import Security
import Darwin
import AppKit

struct NumberedRelease:Equatable,Comparable,Sendable {
    let parts:[Int]
    init?(_ value:String) {
        guard value.utf8.count<=80 else {return nil}
        let fields=value.split(separator:".",omittingEmptySubsequences:false)
        guard (1...8).contains(fields.count),
              fields.allSatisfy({ (1...10).contains($0.utf8.count) && $0.utf8.allSatisfy{(48...57).contains($0)} })
        else {return nil}
        var numbers=fields.compactMap{Int($0)}
        guard numbers.count==fields.count else {return nil}
        while numbers.last==0,numbers.count>1 {numbers.removeLast()}
        parts=numbers
    }
    static func < (lhs:Self,rhs:Self)->Bool {lhs.parts.lexicographicallyPrecedes(rhs.parts)}
}

enum SoftwareTrust:String,Sendable {
    case apple,store,notarized,developer,local,unknown
    var trustedPublisher:Bool {self == .store || self == .notarized || self == .developer}
    func name(_ ru:Bool)->String {
        switch self {
        case .apple: "Apple"
        case .store: "Mac App Store"
        case .notarized:ru ? "Developer ID · нотарификация подтверждена":"Developer ID · notarization confirmed"
        case .developer:ru ? "Developer ID · без подтверждения нотарификации":"Developer ID · notarization unconfirmed"
        case .local:ru ? "Локальная подпись":"Local signature"
        case .unknown:ru ? "Издатель не проверен":"Unverified publisher"
        }
    }
}

struct ApplicationRecord:Identifiable,Equatable,Sendable {
    enum Difference {case unrelated,unverified,notComparable,same,newer,older}
    var id:URL {url}
    let url:URL
    let node:LocalNode
    let identifier:String
    let version:String
    let build:String
    let team:String?
    let seal:Data?
    let trust:SoftwareTrust
    var title:String {url.deletingPathExtension().lastPathComponent}
    var destination:Bool {SoftwareReview.appDirectory(url.deletingLastPathComponent())}
    var otherDeveloper:Bool {
        trust.trustedPublisher && !(team ?? "").isEmpty && !identifier.lowercased().hasPrefix("com.apple.") &&
        !identifier.lowercased().hasPrefix("studio.ysk.") && !title.lowercased().hasPrefix("ysklanet")
    }
    var mayRemove:Bool {destination && otherDeveloper && node.owner==getuid() && node.folder}
    var mayInstall:Bool {
        !destination && otherDeveloper && trust == .notarized && seal != nil &&
        url.path.hasPrefix("/Volumes/") && SoftwareReview.onReadOnlyVolume(url)
    }
    func comparison(with candidate:Self)->Difference {
        guard identifier==candidate.identifier else {return .unrelated}
        guard trust.trustedPublisher,candidate.trust.trustedPublisher,
              (trust == .store)==(candidate.trust == .store),
              let team,!team.isEmpty,team==candidate.team else {
            return .unverified
        }
        guard let old=NumberedRelease(version),let new=NumberedRelease(candidate.version) else {return .notComparable}
        if old != new {return old<new ? .newer:.older}
        if build==candidate.build {return .same}
        guard let a=NumberedRelease(build),let b=NumberedRelease(candidate.build) else {return .notComparable}
        return a==b ? .same:a<b ? .newer:.older
    }
}

enum SoftwareReview {
    static let developerID="anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    static let storeID="anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9] exists"
    static let notarizedID=developerID+" and notarized"
    static let mounter=URL(fileURLWithPath:"/System/Library/CoreServices/DiskImageMounter.app",isDirectory:true)
    static var flags:SecCSFlags {
        [SecCSFlags(rawValue:kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures),.noNetworkAccess]
    }
    static func requirement(_ test:String)->SecRequirement? {
        var rule:SecRequirement?
        return SecRequirementCreateWithString(test as CFString,[],&rule)==errSecSuccess ? rule:nil
    }
    static func satisfies(_ code:SecStaticCode,_ rule:String)->Bool {
        guard let req=requirement(rule) else {return false}
        return SecStaticCodeCheckValidity(code,flags,req)==errSecSuccess
    }
    static func mounterTrusted()->Bool {
        var code:SecStaticCode?
        guard SecStaticCodeCreateWithPath(mounter as CFURL,[],&code)==errSecSuccess,let code else {return false}
        return satisfies(code,#"anchor apple and identifier "com.apple.DiskImageMounter""#)
    }
    static func onReadOnlyVolume(_ url:URL)->Bool {
        guard let keys=try? url.resourceValues(forKeys:[.volumeIsLocalKey,.volumeIsReadOnlyKey,.volumeURLKey]),
              let volume=keys.volume else {return false}
        return keys.volumeIsLocal==true && keys.volumeIsReadOnly==true && volume.path.hasPrefix("/Volumes/")
    }
    static func appDirectory(_ url:URL)->Bool {
        guard url.isFileURL,(url.host ?? "").isEmpty else {return false}
        let parts=url.standardizedFileURL.pathComponents
        if parts==["/","Applications"] {return true}
        return parts.count==4 && parts[1]=="Users" && !parts[2].hasPrefix(".") &&
               parts[2]==NSUserName() && parts[2] != "Shared" && parts[3]=="Applications" && LocalNode.at(url)?.owner==getuid()
    }
    static func diskImage(_ url:URL)->LocalNode? {
        guard url.isFileURL,(url.host ?? "").isEmpty,StudioFile.component(url.lastPathComponent,allowed:["dmg"]),
              let file=LocalNode.at(url),file.safeDocument,file.bytes<=20*1024*1024*1024,
              let keys=try? url.resourceValues(forKeys:[.volumeIsLocalKey,.isAliasFileKey,.isUbiquitousItemKey]),
              keys.volumeIsLocal==true,keys.isAliasFile != true,keys.isUbiquitousItem != true else {return nil}
        return file
    }
    static func plain(_ value:String,limit:Int)->Bool {
        !value.isEmpty && value.utf8.count<=limit &&
        value.unicodeScalars.allSatisfy{!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format}
    }
    static func inspect(_ original:URL)->ApplicationRecord? {
        guard !Task.isCancelled,let folder=FolderIdentity(original),
              StudioFile.component(folder.root.lastPathComponent,allowed:["app"]) else {return nil}
        let url=folder.root
        let info=url.appendingPathComponent("Contents/Info.plist")
        guard info.resolvingSymlinksInPath().path==info.path,let meta=LocalNode.at(info),
              meta.regular,(1...2_097_152).contains(meta.bytes),
              let data=BoundedRead.bytes(info,limit:2_097_152),data.count==meta.bytes,LocalNode.at(info)==meta,
              let fields=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              fields["CFBundlePackageType"] as? String=="APPL",
              let identifier=fields["CFBundleIdentifier"] as? String,plain(identifier,limit:255),
              identifier.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                   (48...57).contains($0) || [45,46,95].contains($0) }),
              let version=fields["CFBundleShortVersionString"] as? String,plain(version,limit:80),
              let build=fields["CFBundleVersion"] as? String,plain(build,limit:80) else {return nil}
        var team:String?
        var seal:Data?
        var trust=SoftwareTrust.unknown
        var staticCode:SecStaticCode?
        if SecStaticCodeCreateWithPath(url as CFURL,[],&staticCode)==errSecSuccess,let code=staticCode,
           SecStaticCodeCheckValidity(code,flags,nil)==errSecSuccess {
            var package:CFDictionary?
            if SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&package)==errSecSuccess,
               let metadata=package as? [String:Any],metadata[kSecCodeInfoIdentifier as String] as? String==identifier,
               let cdhash=metadata[kSecCodeInfoUnique as String] as? Data,!cdhash.isEmpty {
                seal=cdhash
                if let subject=metadata[kSecCodeInfoTeamIdentifier as String] as? String,
                   subject.utf8.count==10,subject.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0)}) {
                    team=subject
                }
                if satisfies(code,"anchor apple") {trust = .apple}
                else if satisfies(code,notarizedID) {trust = .notarized}
                else if satisfies(code,developerID) {trust = .developer}
                else if satisfies(code,storeID) {trust = .store}
                else {trust = .local}
            }
        }
        guard LocalNode.at(info)==meta,LocalNode.at(url)==folder.node,!Task.isCancelled else {return nil}
        return ApplicationRecord(url:url,node:folder.node,identifier:identifier,version:version,build:build,team:team,seal:seal,trust:trust)
    }
    /// Resolve a framework link one component at a time. A standardized URL alone
    /// does not tell us whether a dangling intermediate link left the bundle.
    /// This is additional policy for a read-only source and its private staged copy.
    private static func containedLink(_ file:URL,within root:URL,volume:dev_t,budget:inout Int)->Bool {
        let fm=FileManager.default
        var here=file.deletingLastPathComponent()
        var pending=[file.lastPathComponent]
        var visited=Set<ino_t>()
        let prefix=root.path+"/"
        guard file.path.hasPrefix(prefix) else {return false}
        while let piece=pending.popLast() {
            guard budget>0,!Task.isCancelled else {return false}
            budget-=1
            if piece=="." {continue}
            if piece==".." {
                guard here.path != root.path else {return false}
                here=here.deletingLastPathComponent()
                continue
            }
            let candidate=here.appendingPathComponent(piece,isDirectory:false)
            guard !piece.isEmpty,candidate.path.hasPrefix(prefix),candidate.path.utf8.count<Int(PATH_MAX),
                  let node=LocalNode.at(candidate),node.volume==volume else {return false}
            if node.mode & S_IFMT == S_IFLNK {
                guard visited.count<32,visited.insert(node.inode).inserted,
                      let target=try? fm.destinationOfSymbolicLink(atPath:candidate.path),
                      !target.isEmpty,!target.hasPrefix("/"),target.utf8.count<Int(PATH_MAX),
                      LocalNode.at(candidate)==node else {return false}
                let pieces=target.split(separator:"/",omittingEmptySubsequences:false)
                guard !pieces.contains(where:\.isEmpty),pending.count+pieces.count<=192 else {return false}
                pending.append(contentsOf:pieces.reversed().map(String.init))
            } else {
                guard node.folder || (node.regular && pending.isEmpty) else {return false}
                here=candidate
            }
        }
        // Reject links to ancestor directories as well as a root reference.
        guard here.path.hasPrefix(prefix),!file.path.hasPrefix(here.path+"/"),
              let target=LocalNode.at(here) else {return false}
        var actual=stat()
        let status=file.withUnsafeFileSystemRepresentation {path -> Int32 in
            guard let path else {return -1}
            return fstatat(AT_FDCWD,path,&actual,0)
        }
        guard status==0 else {return false}
        return LocalNode(actual).sameObject(target)
    }
    /// Only read-only mounted sources. Framework links must be relative and stay
    /// inside the bundle. The final destination is never opened for writing.
    static func boundedBundle(_ url:URL)->Bool {
        let root=url.standardizedFileURL
        guard let baseline=LocalNode.at(root),baseline.folder else {return false}
        var failure=false
        guard let stream=FileManager.default.enumerator(at:root,includingPropertiesForKeys:nil,options:[],
            errorHandler:{_,_ in failure=true;return false}) else {return false}
        var files=0
        var bytes:Int64=0
        var linkBudget=120_000
        for case let file as URL in stream {
            files+=1
            guard files<=60_000,!Task.isCancelled,let info=LocalNode.at(file),info.volume==baseline.volume,
                  info.mode & 0o6000==0,info.flags & UInt32(SF_DATALESS)==0 else {return false}
            if info.mode & S_IFMT == S_IFLNK {
                guard containedLink(file,within:root,volume:baseline.volume,budget:&linkBudget),
                      LocalNode.at(file)==info else {return false}
            } else if info.regular {
                guard info.bytes>=0,info.bytes<=8*1024*1024*1024-bytes else {return false}
                bytes+=info.bytes
            } else if !info.folder {return false}
        }
        return !failure && files>0 && LocalNode.at(root)==baseline
    }
    enum Install:Sendable,Equatable {case placed(URL),exists,denied,failed,review(URL)}
    static func install(_ app:ApplicationRecord,to folder:FolderIdentity)->Install {
        guard app.mayInstall,appDirectory(folder.root),folder.valid,inspect(app.url)==app,
              boundedBundle(app.url),!Task.isCancelled else {return .denied}
        let target=folder.root.appendingPathComponent(app.url.lastPathComponent,isDirectory:true)
        guard folder.directChild(target),LocalNode.at(target)==nil else {return .exists}
        let fm=FileManager.default
        do {
            // macOS supplies a unique replacement folder on the destination volume.
            let stage=try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:folder.root,create:true)
            guard let stageFolder=FolderIdentity(stage),stageFolder.node.owner==getuid(),
                  stageFolder.node.volume==folder.node.volume else {return .failed}
            let pending=stageFolder.root.appendingPathComponent(app.url.lastPathComponent,isDirectory:true)
            try fm.copyItem(at:app.url,to:pending)
            guard boundedBundle(pending),let copied=inspect(pending),copied.seal==app.seal,copied.trust == .notarized,
                  copied.team==app.team,copied.identifier==app.identifier,copied.version==app.version,
                  copied.build==app.build,folder.valid,stageFolder.valid,LocalNode.at(target)==nil,
                  LocalNode.at(pending)==copied.node,!Task.isCancelled else {return .denied}
            let move=pending.withUnsafeFileSystemRepresentation {src -> Int32 in
                target.withUnsafeFileSystemRepresentation {dst -> Int32 in
                    guard let src,let dst else {return -1}
                    return renamex_np(src,dst,UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY))
                }
            }
            guard move==0 else {return .failed}
            guard let final=inspect(target),final.node.sameObject(copied.node),final.seal==app.seal,final.team==app.team,
                  final.version==app.version,final.build==app.build,
                  final.trust == .notarized,final.identifier==app.identifier else {return .review(target)}
            return .placed(target)
        } catch {return .failed}
    }
    static func remove(_ app:ApplicationRecord)->Bool {
        guard app.mayRemove,inspect(app.url)==app,!Task.isCancelled,
              NSRunningApplication.runningApplications(withBundleIdentifier:app.identifier).isEmpty,
              LocalNode.at(app.url)==app.node else {return false}
        do {try FileManager.default.trashItem(at:app.url,resultingItemURL:nil);return true}
        catch {return false}
    }
}
