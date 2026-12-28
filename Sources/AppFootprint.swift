import SwiftUI
import Foundation
import AppKit
import Darwin

/// Only a folder explicitly selected for the exact identifier of the reviewed
/// app. No traversal of Library, Containers, credentials or application lists.
enum FootprintKind:String,CaseIterable,Identifiable,Sendable {
    case cache="Caches",logs="Logs",support="Application Support"
    var id:String {rawValue}
    func name(_ ru:Bool)->String {
        switch self {
        case .cache:ru ? "Кэш":"Cache"
        case .logs:ru ? "Журналы":"Logs"
        case .support:ru ? "Данные":"Data"
        }
    }
    static func safeIdentifier(_ id:String)->Bool {
        let lower=id.lowercased()
        let parts=id.split(separator:".",omittingEmptySubsequences:false)
        return id.utf8.count<=155 && (2...16).contains(parts.count) &&
            !lower.hasPrefix("com.apple.") && !lower.hasPrefix("studio.ysk.") &&
            parts.allSatisfy{part in
                !part.isEmpty && part.first?.isLetter==true && part.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || $0=="-" || $0=="_")}
            }
    }
    func path(_ id:String,user:String=NSUserName())->URL? {
        guard Self.safeIdentifier(id),!user.isEmpty,!user.hasPrefix("."),user != "Shared",
              !user.contains("/"),!user.contains(":") else {return nil}
        return ["Users",user,"Library",rawValue,id].reduce(URL(fileURLWithPath:"/",isDirectory:true)) {
            $0.appendingPathComponent($1,isDirectory:true)
        }
    }
    func matches(_ url:URL,id:String,user:String=NSUserName())->Bool {
        guard let path=path(id,user:user),url.isFileURL,(url.host ?? "").isEmpty,
              url.query==nil,url.fragment==nil else {return false}
        return path.path==url.path && path.path==url.standardizedFileURL.path
    }
}

struct Footprint:Equatable,Sendable {
    let kind:FootprintKind
    let bundle:String
    let folder:FolderIdentity
    let entries:[URL:LocalNode]
    let size:Int64
    static let maxEntries=4096
    static let byteLimit:Int64=1_073_741_824

    static func inspect(_ url:URL,kind:FootprintKind,app:ApplicationRecord)->Self? {
        guard app.mayRemove,app.seal != nil,kind.matches(url,id:app.identifier),
              let folder=FolderIdentity(url),folder.root.path==url.path,folder.node.owner==getuid(),
              let items=contents(folder) else {return nil}
        return Self(kind:kind,bundle:app.identifier,folder:folder,entries:items.entries,size:items.size)
    }

    /// Take a bounded metadata snapshot only. Suspicious or changing trees
    /// return no result. Include hidden items so the estimate is not misleading.
    static func contents(_ folder:FolderIdentity)->(entries:[URL:LocalNode],size:Int64)? {
        guard folder.valid,folder.node.owner==getuid() else {return nil}
        var failed=false
        let baseline=LocalNode.at(folder.root)
        guard let walker=FileManager.default.enumerator(at:folder.root,includingPropertiesForKeys:nil,options:[],
            errorHandler:{_,_ in failed=true;return false}) else {return nil}
        var entries=[URL:LocalNode]()
        var total:Int64=0
        for case let file as URL in walker {
            guard !Task.isCancelled,walker.level<=10,entries.count<maxEntries,
                  file.standardizedFileURL.path.hasPrefix(folder.root.path+"/"),
                  let item=LocalNode.at(file),item.owner==getuid(),item.volume==folder.node.volume,
                  item.mode & 0o6000==0,item.flags & UInt32(SF_DATALESS | SF_IMMUTABLE | UF_IMMUTABLE)==0,
                  item.folder || (item.regular && item.links==1 && item.mode & 0o111==0),
                  let info=try? file.resourceValues(forKeys:[.isPackageKey,.isAliasFileKey,.isUbiquitousItemKey]),
                  info.isAliasFile != true,info.isPackage != true,info.isUbiquitousItem != true else {return nil}
            if item.regular {
                guard item.bytes>=0,item.bytes<=byteLimit-total else {return nil}
                total+=item.bytes
            }
            entries[file]=item
        }
        guard !failed,!Task.isCancelled,folder.valid,LocalNode.at(folder.root)==baseline else {return nil}
        return (entries,total)
    }

    func trashCache(afterRemoval app:ApplicationRecord)->Bool {
        guard kind == .cache,app.mayRemove,bundle==app.identifier,app.seal != nil,
              LocalNode.at(app.url)==nil,NSRunningApplication.runningApplications(withBundleIdentifier:bundle).isEmpty,
              Self.inspect(folder.root,kind:.cache,app:app)==self,!Task.isCancelled,
              NSRunningApplication.runningApplications(withBundleIdentifier:bundle).isEmpty,
              LocalNode.at(app.url)==nil,LocalNode.at(folder.root)==folder.node else {return false}
        do {try FileManager.default.trashItem(at:folder.root,resultingItemURL:nil);return true}
        catch {return false}
    }
}

@Observable @MainActor
final class FootprintDesk {
    private(set) var result:Footprint?
    private(set) var checking=false
    private(set) var failed=false
    private(set) var cleared=false
    private(set) var outstanding=false
    @ObservationIgnored private var grant:LocalAccess?
    @ObservationIgnored private var current:Task<Void,Never>?
    @ObservationIgnored private var ticket=UUID()
    var busy:Bool {checking || outstanding}
    func select(_ access:LocalAccess,kind:FootprintKind,for app:ApplicationRecord) {
        guard !busy,!access.closed,access.kind == .folder else {access.close();return}
        reset();checking=true
        let key=ticket,url=access.url
        grant=access
        current=Task { [weak self] in
            let job=Task.detached(priority:.utility){Footprint.inspect(url,kind:kind,app:app)}
            let data=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
            guard let self,!Task.isCancelled,self.ticket==key else {return}
            result=data;checking=false;failed=data==nil;current=nil
            if data==nil {grant?.close();grant=nil}
        }
    }
    func recycle(_ item:Footprint,removed app:ApplicationRecord) {
        guard !busy,item==result,item.kind == .cache,let access=grant,!access.closed,access.url.path==item.folder.root.path else {return}
        let key=ticket
        outstanding=true
        current=Task { [weak self] in
            let job=Task.detached(priority:.utility){item.trashCache(afterRemoval:app)}
            let done=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
            self?.outstanding=false
            guard let self,!Task.isCancelled,self.ticket==key else {return}
            reset();cleared=done;failed = !done
        }
    }
    func reset() {
        ticket=UUID();current?.cancel();current=nil
        checking=false;result=nil;failed=false;cleared=false
        grant?.close();grant=nil
    }
}

struct FootprintView:View {
    let model:EdgeModel
    let app:ApplicationRecord
    private var desk:SoftwareDesk {model.mac.software}
    private var review:FootprintDesk {desk.footprint}
    @State private var scope=FootprintKind.cache
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        Block {
            SettingRow(icon:"folder.badge.gearshape",title:l("Связанные папки","Related folders"),
                       detail:app.identifier) {
                Picker(l("Категория","Category"),selection:$scope) {
                    ForEach(FootprintKind.allCases){item in Text(item.name(model.ru)).tag(item)}
                }.labelsHidden().frame(width:123).disabled(desk.busy)
                    .onChange(of:scope){_,_ in review.reset()}
            }
            Rule()
            if let path=scope.path(app.identifier) {
                SettingRow(icon:"folder",title:"~/Library/"+scope.rawValue+"/"+app.identifier,
                           detail:l("Укажите только эту папку, если она существует. До 4 096 записей и 1 ГиБ.",
                                    "Select this exact folder if present. Up to 4,096 entries and 1 GiB.")) {
                    Button(l("Проверить…","Check…")) {
                        let requested=scope
                        model.selectLocal(folder:true,directory:path.deletingLastPathComponent()){access in
                            guard desk.base==app || desk.removed==app,!desk.busy else {access.close();return}
                            review.select(access,kind:requested,for:app)
                        }
                    }.buttonStyle(EdgeButton()).disabled(desk.busy)
                }
            }
            if review.busy {ProgressView().controlSize(.small).padding(10)}
            else if review.failed {
                ToolHint(value:l("Проверьте точное имя, доступ и размер. Ссылки, пакеты и изменённые папки пропущены.",
                                 "Check name, access and size. Links, packages and changed folders are skipped."),warning:true).padding(12)
            } else if review.cleared {
                ToolHint(value:l("Выбранный кэш в Корзине.","Selected cache moved to Trash.")).padding(12)
            } else if let result=review.result,result.bundle==app.identifier {
                Rule()
                SettingRow(icon:"tray.full",title:StudioFile.byteString(result.size)+" · "+String(result.entries.count),
                           detail:result.kind == .cache ? l("Очистка доступна после удаления приложения.",
                                                          "Cache cleanup is available after removing the app."):
                            l("Доступен только просмотр. Файлы останутся на месте.","Review only. Data stays in place.")) {
                    Button(l("В Finder","Reveal")) {
                        if result.folder.valid {NSWorkspace.shared.activateFileViewerSelecting([result.folder.root])}
                    }.buttonStyle(EdgeButton())
                    if result.kind == .cache,desk.removed==app {
                        Button(l("Кэш в Корзину…","Trash cache…")){desk.ask(.cache(app,result))}
                            .buttonStyle(EdgeButton()).disabled(desk.busy)
                    }
                }
            }
        }
    }
}
