import AppKit
import SwiftUI
import Security

/// Resolve only compiled-in paths. An app name, filename or imported plan is
/// never interpolated into a code requirement or used as an executable path.
struct ApplicationTarget:Sendable {
    let url:URL
    let node:LocalNode
    let info:LocalNode?
    let system:Bool
    private var codeFile:URL?
    private var codeState:LocalNode?
    init?(_ path:String,system:Bool=false) {
        let url=URL(fileURLWithPath:path,isDirectory:true)
        guard let node=LocalNode.at(url),node.folder else {return nil}
        self.url=url;self.node=node;self.system=system
        info=LocalNode.at(url.appendingPathComponent("Contents/Info.plist"))
    }
    /// Capture the signed executable before validation. Check the same file again
    /// after a possibly long confirmation dialog, without rereading a multi-GB app.
    func tracking(_ file:URL)->Self? {
        let directory=url.appendingPathComponent("Contents/MacOS",isDirectory:true)
        guard file.isFileURL,(file.host ?? "").isEmpty,
              file.deletingLastPathComponent().path==directory.path,
              file.resolvingSymlinksInPath().path==file.path,let state=LocalNode.at(file),
              state.regular,state.volume==node.volume,state.mode & 0o111 != 0,
              state.mode & 0o002==0,state.links==1,state.bytes>0 else {return nil}
        var next=self
        next.codeFile=file
        next.codeState=state
        return next
    }
    var valid:Bool {
        guard LocalNode.at(url)==node else {return false}
        if let codeFile {
            guard let codeState,LocalNode.at(codeFile)==codeState else {return false}
        }
        if system {return true}
        guard let info,info.regular else {return false}
        return LocalNode.at(url.appendingPathComponent("Contents/Info.plist"))==info
    }
}

extension MacTool {
    var editorPaths:[String] {
        switch self {
        case .finalCut: return ["/Applications/Final Cut Pro.app","/Applications/Final Cut Pro Trial.app"]
        case .resolve: return ["/Applications/DaVinci Resolve/DaVinci Resolve.app",
                               "/Applications/DaVinci Resolve.app","/Applications/DaVinci Resolve Studio.app",
                               "/Applications/DaVinci Resolve/DaVinci Resolve Studio.app"]
        case .figma: return ["/Applications/Figma.app"]
        case .premiere:
            var result=[String]()
            for year in (2021...2027).reversed() {
                for title in ["Adobe Premiere Pro","Adobe Premiere"] {
                    let name="\(title) \(year)"
                    result.append("/Applications/\(name)/\(name).app")
                    result.append("/Applications/\(name).app")
                }
            }
            return result+["/Applications/Adobe Premiere Pro.app","/Applications/Adobe Premiere.app"]
        default:return []
        }
    }
    var editorPath:String {
        let paths=editorPaths
        return paths.first(where:{FileManager.default.fileExists(atPath:$0)}) ?? paths.first ?? ""
    }

    var editorIDs:[String] {
        switch self {
        case .finalCut:["com.apple.FinalCut","com.apple.FinalCutTrial"]
        case .resolve:["com.blackmagic-design.DaVinciResolve","com.blackmagic-design.DaVinciResolveLite","com.blackmagic-design.DaVinciResolveStudio"]
        case .premiere:["com.adobe.PremierePro"]+[15,22,23,24,25,26,27].map{"com.adobe.PremierePro.\($0)"}
        case .figma:["com.figma.Desktop"]
        default:[]
        }
    }
    var editorRule:String? {
        let source:String
        switch self {
        case .finalCut: source="(anchor apple or (\(SoftwareReview.storeID)))"
        case .premiere:
            source=SoftwareReview.developerID + #" and certificate leaf[subject.OU] = "JQ525L2MZD""#
        case .resolve:
            let organization = #"(certificate leaf[subject.O] = "Blackmagic Design Inc" or certificate leaf[subject.O] = "Blackmagic Design Inc." or certificate leaf[subject.O] = "Blackmagic Design Pty Ltd")"#
            source="((\(SoftwareReview.storeID)) or (\(SoftwareReview.developerID) and \(organization)))"
        case .figma:
            source=SoftwareReview.developerID + #" and (certificate leaf[subject.O] = "Figma, Inc." or certificate leaf[subject.O] = "Figma Inc." or certificate leaf[subject.O] = "Figma, Inc" or certificate leaf[subject.O] = "Figma Inc")"#
        default:return nil
        }
        let ids=editorIDs.map{"identifier \"\($0)\""}.joined(separator:" or ")
        return "(\(source)) and (\(ids))"
    }
    var editorTypes:Set<String> {
        let footage:Set<String>=["mov","mp4","m4v","wav","aiff","mp3","jpg","jpeg","png","tif","tiff"]
        switch self {
        case .finalCut:return footage.union(["fcpxml"])
        case .resolve:return footage.union(["drp","drt","braw"])
        case .premiere:return footage.union(["prproj","mxf","psd"])
        case .figma:return ["fig","jam","png","jpg","jpeg"]
        default:return []
        }
    }

    func verifiedEditor(path requested:String?=nil)->ApplicationTarget? {
        guard let rule=editorRule,let requirement=SoftwareReview.requirement(rule) else {return nil}
        let targets=editorPaths.filter{requested==nil || requested==$0}
        for path in targets {
            guard !Task.isCancelled,let target=ApplicationTarget(path),target.valid,
                  target.url.resolvingSymlinksInPath().path==target.url.path,
                  let folder=FolderIdentity(target.url),folder.node==target.node,
                  target.node.mode & 0o002==0 else {continue}
            var code:SecStaticCode?
            guard SecStaticCodeCreateWithPath(target.url as CFURL,[],&code)==errSecSuccess,let code else {continue}
            var location:CFDictionary?
            guard SecCodeCopySigningInformation(code,[],&location)==errSecSuccess,
                  let file=(location as? [String:Any])?[kSecCodeInfoMainExecutable as String] as? URL,
                  let bound=target.tracking(file) else {continue}
            // Check the main code and sealed resources. Deep validation is reserved
            // for the installation path, not performed inside a render callback.
            let flags:SecCSFlags=[SecCSFlags(rawValue:kSecCSStrictValidate | kSecCSCheckAllArchitectures),.noNetworkAccess]
            guard SecStaticCodeCheckValidity(code,flags,requirement)==errSecSuccess else {continue}
            var raw:CFDictionary?
            guard SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&raw)==errSecSuccess,
                  let dict=raw as? [String:Any],let id=dict[kSecCodeInfoIdentifier as String] as? String,
                  editorIDs.contains(id),let metadata=dict[kSecCodeInfoPList as String] as? [String:Any],
                  metadata["CFBundleIdentifier"] as? String==id,metadata["CFBundlePackageType"] as? String=="APPL",
                  metadata["CFBundleExecutable"] as? String==file.lastPathComponent,
                  target.valid,folder.valid,bound.valid,!Task.isCancelled else {continue}
            return bound
        }
        return nil
    }
    func verifiedApplication()->ApplicationTarget? {
        if Self.editors.contains(self) {return verifiedEditor()}
        let canonical = self == .safari ? URL(fileURLWithPath:path).resolvingSymlinksInPath().path:path
        guard let target=ApplicationTarget(canonical,system:path.hasPrefix("/System/Applications/")),trusted,target.valid else {return nil}
        return target
    }
}

enum FileHandoff:Equatable {
    case unavailable,manual,send
    static func plan(_ file:URL,editor:MacTool,app:URL,handlers:[URL],expected:LocalNode)->Self {
        guard MacTool.editors.contains(editor),editor.editorPaths.contains(app.path),
              file.isFileURL,app.isFileURL,(app.host ?? "").isEmpty,
              StudioFile.component(file.lastPathComponent,allowed:editor.editorTypes),
              expected.safeDocument,LocalNode.at(file)==expected else {return .unavailable}
        return handlers.contains(where:{$0.isFileURL && ($0.host ?? "").isEmpty && $0.path==app.path}) ? .send:.manual
    }
}

extension EdgeModel {
    func openEditors() {
        guard canUsePersonalUI,deskSheet==nil else {return}
        openDesk(.editors)
    }
    func addEditor(_ app:MacTool) {
        guard canUsePersonalUI,MacTool.editors.contains(app),app.installed,
              !project.shelf.contains(where:{$0.kind == .app && $0.content==app.rawValue}) else {return}
        let entry=Material(kind:.app,title:toolName(app),content:app.rawValue,pinned:project.pins.count<6)
        if projects.edit(nil,{$0.shelf.append(entry)}) {
            flash(entry.pinned ? l("Редактор добавлен в набор","Editor pinned to set"):l("Редактор на полке","Editor added to shelf"))
        }
    }
    func send(_ item:Material,to app:MacTool) {
        guard canUsePersonalUI,MacTool.editors.contains(app),item.kind == .file,project.shelf.contains(item),
              let access=LocalAccess(item) else {flash(l("Выберите файл заново.","Reconnect this file."));return}
        let epoch=fileSession,origin=project.id
        guard let node=LocalNode.at(access.url),node.safeDocument,
              StudioFile.component(access.url.lastPathComponent,allowed:app.editorTypes) else {
            access.close()
            flash(l("Выберите обычный локальный документ подходящего типа.","Choose a supported local document."));return
        }
        flash(l("Проверяю подпись","Checking signature")+" · "+toolName(app))
        Task { @MainActor in
            defer {access.close()}
            let verified=await Task.detached(priority:.userInitiated){app.verifiedEditor()}.value
            guard self.canUsePersonalUI,self.fileSession==epoch,self.project.id==origin,self.project.shelf.contains(item) else {return}
            guard let verified,verified.valid else {
                self.flash(self.l("Проверьте установку и подпись приложения.","Check installation and signature."));return
            }
            let workspace=NSWorkspace.shared
            let action=FileHandoff.plan(access.url,editor:app,app:verified.url,
                                        handlers:workspace.urlsForApplications(toOpen:access.url),expected:node)
            switch action {
            case .unavailable:self.flash(self.l("Файл изменился. Выберите его ещё раз.","File changed. Select it again."));return
            case .manual:
                self.flash(self.l("Нужен ручной импорт. Файл выделен в Finder.","Import manually. File selected in Finder."))
                workspace.activateFileViewerSelecting([access.url])
                return
            case .send:break
            }
            let alert=NSAlert()
            alert.messageText=self.l("Передать файл в ","Send file to ")+self.toolName(app)+"?"
            alert.informativeText=access.url.lastPathComponent+"\n\n"+self.l(
                "Редактор получит доступ к этому документу и может использовать облачную синхронизацию. Открывайте только доверенные файлы.",
                "The editor will receive this document and may use cloud sync. Open trusted files only.")
            alert.addButton(withTitle:self.l("Отмена","Cancel"))
            alert.addButton(withTitle:self.l("Передать","Send file"))
            guard alert.runModal() == .alertSecondButtonReturn,
                  self.fileSession==epoch,self.canUsePersonalUI,self.project.id==origin,self.project.shelf.contains(item),
                  verified.valid,ShelfAccess.classify(access.url) == .file,LocalNode.at(access.url)==node else {return}
            do {
                let config=NSWorkspace.OpenConfiguration()
                config.addsToRecentItems=false
                _=try await workspace.open([access.url],withApplicationAt:verified.url,configuration:config)
            } catch {
                if self.fileSession==epoch {self.flash(self.l("Редактор не открыл файл. Проверьте формат.","Editor did not open the file. Check its format."))}
            }
        }
    }
}

struct EditorMenu:View {
    let model:EdgeModel
    let item:Material
    var body:some View {
        let options=MacTool.editors.filter{StudioFile.component(item.title,allowed:$0.editorTypes)}
        if !options.isEmpty {
            Menu(model.l("Передать редактору","Send to editor")) {
                ForEach(options,id:\.self){app in
                    Button(model.toolName(app)+"…"){model.send(item,to:app)}.disabled(!app.installed)
                }
                Divider()
                Button(model.l("Показать в Finder для импорта","Reveal for manual import")){model.useMaterial(item,reveal:true)}
            }
        }
    }
}

struct EditorDesk:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(l("Редакторы","Editors")).font(.planet(22,725))
                Spacer()
                FlatIcon(symbol:"xmark",label:l("Закрыть","Close")){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text(l("Добавьте программу в набор проекта. Для файла на полке выберите «…» → «Передать редактору».",
                   "Add an app to your working set. For shelf files, choose … → Send to editor."))
                .font(.planet(13.5)).fixedSize(horizontal:false,vertical:true)
            ForEach(MacTool.editors,id:\.self){app in
                Divider()
                editor(app)
            }
            Divider()
            Text(l("Проверяем подпись перед запуском. Если редактор не откроет формат напрямую, импортируйте материал из Finder.",
                   "The signature is checked on launch. Use Finder to import formats the editor cannot open directly."))
                .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(24).frame(width:532)
    }
    private func editor(_ app:MacTool)->some View {
        let existing=model.project.shelf.first{$0.kind == .app && $0.content==app.rawValue}
        return HStack(spacing:13) {
            Image(systemName:app.symbol).frame(width:23).foregroundStyle(app.installed ? skin.accent:skin.muted)
            VStack(alignment:.leading,spacing:3) {
                Text(model.toolName(app)).font(.planet(14.5,675))
                Text(app.installed ? URL(fileURLWithPath:app.path).lastPathComponent:
                        l("Не найден в «Программах»","Not found in Applications"))
                    .font(.planet(12.5)).foregroundStyle(skin.muted).lineLimit(1)
            }
            Spacer()
            if app.installed {
                if let existing {
                    Button(existing.pinned ? l("Открепить","Unpin"):l("В набор","Pin")){model.pin(existing)}
                        .buttonStyle(EdgeButton()).disabled(!existing.pinned && model.project.pins.count==6)
                } else {
                    Button(model.project.pins.count<6 ? l("В набор","Pin"):l("На полку","Add to shelf")){model.addEditor(app)}
                        .buttonStyle(EdgeButton()).disabled(model.project.shelf.count==48 || model.projects.storageUnavailable)
                }
                Button(l("Открыть","Open")){dismiss();model.launch(app)}.buttonStyle(EdgeButton(tint:skin.accent))
            }
        }.frame(minHeight:38)
    }
}
