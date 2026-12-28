import AppKit
import UniformTypeIdentifiers
import Observation
import Security
import CryptoKit

enum WindowCompanion {
    static let name="YSKlanet Windows.app"
    static var sibling:URL {
        Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name,isDirectory:true)
    }
    // The executable, metadata and resource seal are pinned by the main app. No incoming
    // arguments, Services, URL handlers or automation requests are used by the companion.
    static func verify(_ url:URL, receipt:URL?) -> Bool {
        guard let receipt,let data=BoundedRead.bytes(receipt,limit:195),data.count==195,
              let text=String(data:data,encoding:.ascii),text.hasSuffix("\n") else {return false}
        let sums=text.split(separator:"\n").map(String.init)
        guard sums.count==3,sums.allSatisfy({$0.utf8.count==64 && $0.allSatisfy(\.isHexDigit)}),
              url.isFileURL,(url.host ?? "").isEmpty,url.lastPathComponent==name,
              let root=try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),
              root.isDirectory==true,root.isSymbolicLink != true else {return false}
        for (i,key) in ["Contents/MacOS/OrbitWindows","Contents/Info.plist","Contents/_CodeSignature/CodeResources"].enumerated() {
            let item=url.appendingPathComponent(key)
            guard let node=LocalNode.at(item),node.regular,node.links==1,node.mode & 0o022 == 0,
                  item.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().appendingPathComponent(key).path,
                  let attrs=try? item.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey]),
                  attrs.isRegularFile==true, attrs.isSymbolicLink != true,
                  let len=attrs.fileSize, (1...16_777_216).contains(len),
                  let data=BoundedRead.bytes(item,limit:16_777_216),data.count==len,
                  SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==sums[i] else {return false}
        }
        var code:SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL,[],&code)==errSecSuccess,let code else {return false}
        return SecStaticCodeCheckValidity(code,[SecCSFlags(rawValue:kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode),.noNetworkAccess],nil)==errSecSuccess
    }
    @MainActor static func open(allow:@escaping @MainActor ()->Bool,_ failure:@escaping @MainActor ()->Void) {
        let receipt=Bundle.main.url(forResource:"Windows",withExtension:"sha256")
        Task {
            var location = sibling
            var selected:URL?
            defer {selected?.stopAccessingSecurityScopedResource()}
            let initial=location
            let ready=await Task.detached(priority:.userInitiated){verify(initial,receipt:receipt)}.value
            guard allow() else {return}
            if !ready {
                // App Sandbox may not be able to read an adjacent bundle in Documents.
                let panel=NSOpenPanel()
                panel.canChooseDirectories=false
                panel.canChooseFiles=true
                panel.resolvesAliases=false
                panel.canCreateDirectories=false
                panel.allowedContentTypes=[.applicationBundle]
                panel.message="Выберите YSKlanet Windows.app из этого выпуска. / Choose the matching YSKlanet Windows.app."
                panel.directoryURL=initial.deletingLastPathComponent()
                guard await panel.begin() == .OK,allow(),let url=panel.url else {return}
                if url.startAccessingSecurityScopedResource() {selected=url}
                let ok=await Task.detached(priority:.userInitiated){verify(url,receipt:receipt)}.value
                guard ok else {failure();return}
                location=url
            }
            guard allow() else {return}
            do {
                let bundleID="studio.ysk.planet.windows"
                let canonical=location.resolvingSymlinksInPath().standardizedFileURL.path
                guard NSRunningApplication.runningApplications(withBundleIdentifier:bundleID).allSatisfy({
                    $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path==canonical
                }) else {failure();return}
                let app=try await NSWorkspace.shared.openApplication(at:location,configuration:NSWorkspace.OpenConfiguration())
                guard app.bundleIdentifier==bundleID,app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path==canonical else {failure();return}
            } catch { failure() }
        }
    }
}

@MainActor
struct RunningChoice:Identifiable {
    let owner:NSRunningApplication
    let name:String
    let path:String
    let hidden:Bool
    let current:Bool
    nonisolated let id:pid_t
    init?(_ app:NSRunningApplication) {
        guard app != .current,!app.isTerminated,app.activationPolicy == .regular,app.processIdentifier>1,
              let name=app.localizedName,!name.isEmpty else {return nil}
        id=app.processIdentifier
        self.owner=app
        self.name=String(name.prefix(120))
        path=app.bundleURL?.standardizedFileURL.path ?? ""
        hidden=app.isHidden
        current=app.isActive
    }
    #if EDGE_PREVIEWS
    init(sample:String,number:pid_t) {
        owner = .current
        name=sample;id=number;path="";hidden=false;current=false
    }
    #endif
    var isValid:Bool {
        !owner.isTerminated && owner.processIdentifier>1 && owner != .current &&
        owner.activationPolicy == .regular && NSRunningApplication(processIdentifier:id)==owner
    }
    func activate()->Bool {
        guard isValid else { return false }
        if owner.isHidden { _ = owner.unhide() }
        NSApp.yieldActivation(to:owner)
        return owner.activate(options:[.activateAllWindows])
    }
    func toggleHidden()->Bool {
        guard isValid else {return false}
        return owner.isHidden ? owner.unhide() : owner.hide()
    }
}

@Observable @MainActor
final class AppSwitcher {
    private(set) var choices=[RunningChoice]()
    private var lastFrames=[ObjectIdentifier:CGRect]()
    func refresh() {
        let updated=NSWorkspace.shared.runningApplications.compactMap{RunningChoice($0)}.sorted{
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        guard updated.count==choices.count &&
              zip(choices,updated).allSatisfy({a,b in a.id==b.id && a.name==b.name && a.current==b.current &&
                  a.hidden==b.hidden && a.owner==b.owner && !a.owner.isTerminated}) else {
            choices=updated
            return
        }
    }
    func filtered(search:String, project:WorkProject, onlyProject:Bool) -> [RunningChoice] {
        let paths=Set(project.shelf.compactMap{$0.kind == .app ? MacTool(rawValue:$0.content)?.path : nil})
        let matches=choices.filter{ (search.isEmpty || $0.name.localizedStandardContains(search)) }
        let pinned=matches.filter{paths.contains($0.path)}
        return onlyProject ? pinned : pinned + matches.filter{!paths.contains($0.path)}
    }
    func fit(_ window:NSWindow,mode:WindowLayout,screen:NSScreen?=nil) {
        guard let display = screen ?? window.screen ?? NSScreen.main,!window.styleMask.contains(.fullScreen) else {return}
        lastFrames[ObjectIdentifier(window)]=window.frame
        window.setFrame(mode.frame(in:display.visibleFrame,gap:8,minimum:window.minSize),display:true,animate:false)
    }
    func canUndo(_ window:NSWindow)->Bool { lastFrames[ObjectIdentifier(window)] != nil }
    func undo(_ window:NSWindow) {
        guard let old=lastFrames.removeValue(forKey:ObjectIdentifier(window)) else {return}
        if NSScreen.screens.contains(where:{$0.visibleFrame.intersection(old).height>50 &&
                                               $0.visibleFrame.intersection(old).width>100}){
            window.setFrame(old,display:true,animate:false)
        } else { window.center() }
    }
    func reset() { choices=[];lastFrames.removeAll() }
    #if EDGE_PREVIEWS
    func illustrate() {
        choices=["Монтаж","Заметки","Календарь","Просмотр","Текстовый редактор"].enumerated().map {
            RunningChoice(sample:$0.element,number:pid_t($0.offset+12))
        }
    }
    #endif
}
