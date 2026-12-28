import AppKit
import Observation

@MainActor @Observable
final class TransitShelf {
    static let maximum=12
    static let lifetime:TimeInterval=15*60
    struct Entry:Identifiable {
        let id=UUID()
        let access:LocalAccess
        let node:LocalNode
        let since:TimeInterval
        @MainActor var name:String {access.url.lastPathComponent}
    }
    static let accepted:Set<String>=ShelfAccess.documents.union(StudioFile.readable).union(["srt","vtt","csv"])
    private(set) var rows=[Entry]()
    var selected=Set<UUID>()
    var message=""
    private(set) var minute=15
    var items:[Entry] {rows.filter{selected.contains($0.id)}}
    @ObservationIgnored var epoch=UUID()
    var active:Bool {!rows.isEmpty}
    private static func check(_ item:LocalAccess)->LocalNode? {
        guard !item.closed,item.kind == .file,
              StudioFile.component(item.url.lastPathComponent,allowed:accepted),
              ShelfAccess.classify(item.url) == .file,
              let node=LocalNode.at(item.url),node.safeDocument,
              let info=try? item.url.resourceValues(forKeys:[.isUbiquitousItemKey]),info.isUbiquitousItem != true
        else {return nil}
        return node
    }
    @discardableResult
    func add(_ access:LocalAccess,at time:TimeInterval=ProcessInfo.processInfo.systemUptime)->Bool {
        guard time.isFinite,time>=0,rows.count<Self.maximum,let node=Self.check(access),
              !rows.contains(where:{$0.node.sameObject(node) || $0.access.url.standardizedFileURL==access.url.standardizedFileURL}) else {
            if !rows.contains(where:{$0.access === access}) {access.close()}
            return false
        }
        let entry=Entry(access:access,node:node,since:time)
        rows.append(entry)
        selected.insert(entry.id)
        if rows.count==1 {minute=15}
        message=""
        return true
    }
    func remove(_ id:UUID) {
        guard let n=rows.firstIndex(where:{$0.id==id}) else {return}
        let entry=rows.remove(at:n)
        entry.access.close()
        selected.remove(id)
        message=""
    }
    func tick(_ time:TimeInterval) {
        guard active else {return}
        for entry in rows where !time.isFinite || time<entry.since || time-entry.since>=Self.lifetime {
            remove(entry.id)
        }
        let start=rows.first?.since ?? time
        let next=time.isFinite ? Int(max(0,min(15,ceil((Self.lifetime-time+start)/60)))):0
        if next != minute {minute=next}
    }
    func clear() {
        for entry in rows {entry.access.close()}
        rows=[];selected=[];message="";minute=15
        epoch=UUID()
    }
    func resolve(_ ids:[UUID],at time:TimeInterval=ProcessInfo.processInfo.systemUptime)->[URL]? {
        tick(time)
        guard !ids.isEmpty,ids.count<=Self.maximum,Set(ids).count==ids.count else {return nil}
        var result=[URL]()
        for id in ids {
            guard let row=rows.first(where:{$0.id==id}),Self.check(row.access)==row.node else {return nil}
            result.append(row.access.url)
        }
        return result
    }
    func collect(_ urls:[URL],ru:Bool)->Bool {
        var count=0
        for url in urls.prefix(48) {
            guard rows.count<Self.maximum else {break}
            if let grant=LocalAccess(url,kind:.file),add(grant) {count+=1}
        }
        if count != urls.count {
            message=(ru ? "Добавлено \(count) из \(urls.count). Проверьте формат и дубликаты.":"Added \(count) of \(urls.count). Check format and duplicates.")
        }
        return count>0
    }
}

extension EdgeModel {
    func openTransit(_ material:Material?=nil) {
        guard deskSheet==nil,!suspended,!mac.cleaning.active else {return}
        let shelf=work.transit
        if let material {
            guard material.kind == .file,material.valid,project.shelf.contains(material),
                  let access=LocalAccess(material),shelf.add(access) else {
                flash(l("Проверьте доступ, тип файла и дубликаты.","Check access, file type and duplicates."))
                return
            }
        }
        onTransit?()
    }
    func chooseTransit() {
        let shelf=work.transit
        let epoch=shelf.epoch
        let panel=filePicker()
        panel.canChooseDirectories=false
        panel.canChooseFiles=true
        panel.allowsMultipleSelection=true
        panel.prompt=l("На временную полку","Add to temporary shelf")
        panel.begin{[weak self] result in
            guard let self,!self.suspended,result == .OK,shelf.epoch==epoch else {return}
            _=shelf.collect(panel.urls,ru:self.ru)
        }
    }
    func keepTransit() {
        let shelf=work.transit
        guard !suspended,!projects.storageUnavailable,
              let urls=shelf.resolve(shelf.items.map(\.id)),urls.count+project.shelf.count<=48 else {
            shelf.message=l("Не хватает места или файлы изменились.","Not enough room or files have changed.")
            return
        }
        let selected=urls.compactMap(ShelfAccess.make)
        guard selected.count==urls.count,projects.edit(nil,{$0.shelf.append(contentsOf:selected)}) else {
            shelf.message=l("Не удалось сохранить все ссылки на файлы.","Unable to save all file references.")
            return
        }
        shelf.message=l("Ссылки сохранены в проекте","References saved in project")+" · \(selected.count)"
    }
}

@MainActor final class TransitController:NSObject,NSWindowDelegate {
    private var window:NSPanel?
    private weak var tray:TransitShelf?
    func show(_ model:EdgeModel) {
        guard model.canUsePersonalUI else {return}
        if window==nil {
            let frame=NSRect(x:0,y:0,width:378,height:352)
            let panel=NSPanel(contentRect:frame,styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
            panel.delegate=self
            panel.minSize=NSSize(width:348,height:288)
            panel.isReleasedWhenClosed=false
            panel.isRestorable=false
            panel.hidesOnDeactivate=false
            panel.isFloatingPanel=true
            panel.level = .floating
            panel.appearance=NSAppearance(named:.darkAqua)
            panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
            panel.titlebarAppearsTransparent=true
            let root=TransitView.host(model)
            panel.contentView=root
            if let screen=NSScreen.screens.first(where:{$0.visibleFrame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main {
                let area=screen.visibleFrame
                panel.setFrameTopLeftPoint(NSPoint(x:area.maxX-frame.width-35,y:area.maxY-52))
            }
            window=panel
            tray=model.work.transit
        }
        updateLanguage(model)
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }
    func conceal() {window?.orderOut(nil)}
    var key:Bool {window?.isKeyWindow==true}
    func updateLanguage(_ model:EdgeModel) {window?.title=model.l("Временная полка","Temporary shelf")+" · YSKlanet"}
    func restore(key:Bool=false) {
        if key {window?.makeKeyAndOrderFront(nil)}
        else {window?.orderFrontRegardless()}
    }
    func close() {
        tray?.clear()
        window?.orderOut(nil)
    }
    func windowWillClose(_ notification:Notification) {tray?.clear()}
    var visible:Bool {window?.isVisible==true}
}
