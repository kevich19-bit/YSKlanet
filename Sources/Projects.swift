import AppKit
import Observation

enum ProjectRestore {
    case step(UUID, Int, WorkStep, Bool)
    case material(UUID, Int, Material)

    var project: UUID {
        switch self {
        case .step(let id, _, _, _), .material(let id, _, _): id
        }
    }
}

enum DeskSheet: Identifiable, Equatable {
    case newProject, rename, archive, link, snippet, palette, editTask(UUID), editMaterial(UUID), openPins
    case agenda(PlanDay?),transfer(Bool)
    case library
    case welcome
    case resume
    case editors
    case profiles
    case identity
    var id: String { String(describing: self) }
}

@MainActor @Observable
final class ProjectStore {
    private(set) var book: ProjectBook
    private(set) var hadSavedBook = false
    private(set) var storageUnavailable = false
    private(set) var saveError = false
    @ObservationIgnored private var file: ProjectFile?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var deadlines:ActivityDeadlines?

    func deadlines(on day:PlanDay) -> ActivityDeadlines {
        // Read the observable property even on cache hits, so SwiftUI keeps tracking edits.
        let current=book
        if let deadlines,deadlines.day==day {return deadlines}
        let result=ActivityDeadlines(current,day:day)
        deadlines=result
        return result
    }
    func dropDeadlines() {deadlines=nil}
    var project: WorkProject { book.current }

    // Only the main application uses disk storage. Tests and previews have an isolated store.
    init(language: Language, persistent: Bool, testURL: URL? = nil) {
        book = ProjectBook(language)
        guard persistent || testURL != nil else { return }
        do {
            let url: URL
            if let testURL { url = testURL }
            else {
                let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
                    .appendingPathComponent("YSKlanet", isDirectory: true)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                url = root.appendingPathComponent(ProjectFile.current)
            }
            var file=try ProjectFile(url)
            if let restored=try file.read() {book=restored;hadSavedBook=true}
            self.file=file
        } catch { storageUnavailable = true }
    }

    @discardableResult
    func update(_ body: (inout ProjectBook) -> Void) -> Bool {
        guard !storageUnavailable else { return false }
        var copy = book
        body(&copy)
        guard copy != book, copy.valid else { return false }
        dropDeadlines()
        book = copy
        if file != nil {
            dirty = true
            pending?.cancel()
            pending = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled else { return }
                self?.flush()
            }
        }
        return true
    }

    @discardableResult
    func edit(_ id: UUID? = nil, _ body: (inout WorkProject) -> Void) -> Bool {
        let target = id ?? book.active
        return update { copy in
            if let i = copy.list.firstIndex(where: { $0.id == target }) { body(&copy.list[i]) }
        }
    }

    func flush() {
        pending?.cancel()
        pending = nil
        guard dirty,!storageUnavailable,var target=file else {return}
        do {
            try target.save(book)
            file=target
            saveError = false
            dirty = false
        } catch { saveError = true }
    }
}

extension EdgeModel {
    var project: WorkProject { projects.project }
    func openDesk(_ sheet: DeskSheet? = nil) {
        guard canUsePersonalUI else {return}
        if !pinned { setExpanded(false) }
        page = .desk
        onOpen?()
        if deskSheet == nil { deskSheet = sheet }
    }

    func editProjects(direction: Int = 1, _ change: (inout ProjectBook) -> Void) {
        let previous = project.id
        let favorites=mac.favorites
        guard projects.update(change) else {return}
        tidyDrafts()
        if favorites != mac.favorites {mac.hotkeys.disable()}
        guard previous != project.id else {return}
        if let scene = project.scene {
            endTrial(keep: false)
            undoScene = prefs
            scene.apply(&prefs)
        }
        notice = nil
        pendingRestore = nil
        highlightedTask = nil
        turn(direction)
    }

    func selectProject(_ id: UUID, direction: Int? = nil) {
        let list = projects.book.projects
        guard let i = list.firstIndex(where: { $0.id == id }), project.id != id else { return }
        let oldIndex = list.firstIndex { $0.id == project.id } ?? 0
        editProjects(direction: direction ?? (i > oldIndex ? 1 : -1)) { $0.active = id }
    }

    func cycleProject(_ direction: Int) {
        guard deskSheet == nil else { return }
        selectProject(projects.book.neighbour(direction), direction: direction)
    }

    func highlight(_ id:UUID) {
        highlightExpiry?.cancel()
        highlightedTask = id
        highlightExpiry = Task { [weak self] in
            try? await Task.sleep(for:.milliseconds(2200))
            if !Task.isCancelled { self?.highlightedTask = nil }
        }
    }

    private func offerRestore(_ action:ProjectRestore) {
        notice = nil
        pendingRestore = action
        restoreExpiry?.cancel()
        restoreExpiry = Task { [weak self] in
            try? await Task.sleep(for:.seconds(12))
            if !Task.isCancelled { self?.pendingRestore = nil }
        }
    }
    func removeTask(_ id:UUID) {
        let p = project
        guard let i = p.steps.firstIndex(where:{ $0.id == id }) else { return }
        if projects.edit(nil,{ value in
            value.steps.remove(at:i)
            if value.lastStep==id {value.lastStep=nil}
        }) {offerRestore(.step(p.id,i,p.steps[i],p.lastStep==id))}
    }
    func removeMaterial(_ id:UUID) {
        let p = project
        guard let i = p.shelf.firstIndex(where:{ $0.id == id }) else { return }
        if projects.edit(nil,{ $0.shelf.remove(at:i) }) { offerRestore(.material(p.id,i,p.shelf[i])) }
    }
    func restoreRemoval() {
        guard let restore = pendingRestore, restore.project == project.id else { return }
        let ok = projects.edit(nil) { p in
            switch restore {
            case .step(_,let i,let step,let wasRecent):
                if wasRecent && p.lastStep==nil {p.lastStep=step.id}
                p.steps.insert(step,at:min(i,p.steps.count))
            case .material(_,let i,var item):
                if p.pins.count == 6 { item.pinned = false }
                p.shelf.insert(item,at:min(i,p.shelf.count))
            }
        }
        if ok { pendingRestore = nil; restoreExpiry?.cancel() }
        else { flash(l("Освободите место в проекте","Free up space in the project")) }
    }

    func toggleTask(_ id: UUID) {
        projects.edit { $0.toggle(id) }
    }
    @discardableResult
    func bindLook(_ slot:Int?=nil)->Bool {
        guard canUsePersonalUI,!projects.storageUnavailable,tryOn==nil else {return false}
        let scene:SavedLook
        if let slot {
            guard looks.indices.contains(slot),let value=looks[slot] else {return false}
            scene=value
        } else {
            var current=SavedLook(prefs,active:prefs.resolved(on:date))
            // Preserve a unique name only when this is exactly the same visual setup.
            let matches=looks.compactMap{$0}.filter{item in
                var clean=item
                clean.title=nil
                return clean==current
            }
            if matches.count==1 {current.title=matches.first?.title}
            scene=current
        }
        guard project.scene==scene || projects.edit(nil,{$0.scene=scene}) else {return false}
        if let slot {recall(slot)}
        return true
    }
    func flash(_ text: String) {
        notice = text
        clearNotice?.cancel()
        clearNotice = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }
    static func placePrivateCopy(_ text:String,on board:NSPasteboard)->Bool {
        guard ClipDesk.acceptable(text) else {return false}
        let item=NSPasteboardItem()
        guard item.setData(Data(),forType:NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")),
              item.setString(text,forType:.string) else {return false}
        _=board.prepareForNewContents(with:.currentHostOnly)
        return board.writeObjects([item])
    }
    func copyText(_ plainText:String,localOnly:Bool=false) {
        guard canUsePersonalUI,!plainText.isEmpty else { return }
        let board = NSPasteboard.general
        let ok:Bool
        if localOnly {
            ok=Self.placePrivateCopy(plainText,on:board)
        } else {
            board.clearContents()
            ok=board.setString(plainText, forType:.string)
            if ok {work.clips.noteCopy(plainText)}
        }
        flash(ok ? l("Скопировано", "Copied") : l("Не удалось скопировать", "Copy failed"))
    }

    func filePicker() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.resolvesAliases = false
        panel.canCreateDirectories = false
        return panel
    }

    func chooseFiles() {
        guard canUsePersonalUI else {return}
        let epoch=fileSession
        let panel = filePicker()
        panel.prompt = l("На полку", "Add to shelf")
        let target = project.id
        guard panel.runModal() == .OK,canUsePersonalUI,fileSession==epoch else { return }
        addFiles(panel.urls, to: target)
    }

    @discardableResult
    func addFiles(_ urls: [URL], to target: UUID) -> Bool {
        var items: [Material] = []
        let free = max(0, 48 - (projects.book.list.first { $0.id == target }?.shelf.count ?? 48))
        for url in urls.prefix(free) {
            if let item = ShelfAccess.make(url) { items.append(item) }
        }
        let ok = !items.isEmpty && projects.edit(target) { $0.shelf.append(contentsOf: items) }
        if ok && urls.count == items.count {
            flash(l("Добавлено на полку", "Added to shelf") + " · \(items.count)")
        } else {
            flash(l("На полке \(ok ? items.count : 0) из \(urls.count). Проверьте тип и доступ.",
                    "\(ok ? items.count : 0) of \(urls.count) added. Check type and access."))
        }
        return ok
    }

    func launch(_ app:MacTool) {
        let epoch=fileSession
        guard canUsePersonalUI else {return}
        app.open(allow:{[weak self] in self?.fileSession==epoch && self?.canUsePersonalUI==true}) { [weak self] in
            guard let self else { return }
            self.flash(self.l("Проверьте установку и подпись приложения", "Check installation and signature") + " · " + self.toolName(app))
        }
    }

    func useMaterial(_ material: Material, reveal: Bool = false) {
        guard canUsePersonalUI,material.valid, project.shelf.contains(material) else { return }
        switch material.kind {
        case .app:
            if let app = MacTool(rawValue:material.content) { launch(app) }
        case .snippet: copyText(material.expanded(in: project))
        case .web:
            guard let url = CleanInput.web(material.content), NSWorkspace.shared.open(url) else {
                flash(l("Браузер не открыл ссылку", "Browser could not open the link"))
                return
            }
        case .file, .folder:
            let ok = ShelfAccess.open(material, reveal: reveal) { renewed in
                projects.edit { p in
                    if let i = p.shelf.firstIndex(where: { $0.id == material.id }) { p.shelf[i].bookmark = renewed }
                }
            }
            if !ok { flash(l("Нет доступа. Выберите материал заново.", "Access lost. Add the item again.")) }
        }
    }
}

@MainActor
enum ShelfAccess {
    // Unknown formats can be selected in Finder but are never sent to Launch Services for opening.
    static let documents: Set<String> = [
        "jpg","jpeg","png","heic","webp","gif","tif","tiff","bmp","avif","psd","pdf","txt","md","rtf",
        "mov","mp4","m4v","mkv","wav","aiff","mp3","m4a","flac","pages","key","numbers","docx","xlsx","pptx"
    ]
    static func classify(_ url: URL) -> Material.Kind? {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost", url.path != "/",
              url.path.hasPrefix("/"), !url.path.hasPrefix("/Network/"),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey,.isDirectoryKey,.isAliasFileKey,
                                                           .isPackageKey,.isSymbolicLinkKey,.isExecutableKey,
                                                           .volumeIsLocalKey]),
              info.isSymbolicLink != true, info.isAliasFile != true, info.isPackage != true,
              info.volumeIsLocal == true else { return nil }
        if info.isDirectory == true { return .folder }
        // In the sandbox isExecutable can be false for a file with executable mode bits.
        // Require independent filesystem metadata on both import and later use.
        guard info.isRegularFile == true, info.isExecutable != true,
              let attrs = try? FileManager.default.attributesOfItem(atPath:url.path),
              let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue, mode & 0o111 == 0,
              !["command","sh","zsh","bash","scpt","applescript","tool","pkg","dmg","webloc","inetloc",
                "app","workflow","terminal","mobileconfig","url","action","shortcut"].contains(url.pathExtension.lowercased())
        else { return nil }
        return .file
    }

    static func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                              includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func make(_ url: URL) -> Material? {
        guard url.isFileURL else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let kind = classify(url), let token = bookmark(url) else { return nil }
        let material = Material(kind: kind, title: CleanInput.title(url.lastPathComponent, max: 160), bookmark: token)
        return material.valid ? material : nil
    }
    static func open(_ item: Material, reveal: Bool, refresh: (Data) -> Void) -> Bool {
        guard let token = item.bookmark else { return false }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: token,
                                 options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return false }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let kind = classify(url), kind == item.kind else { return false }
        if stale, let new = bookmark(url) { refresh(new) }
        if reveal || (kind == .file && !documents.contains(url.pathExtension.lowercased())) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return true
        }
        return NSWorkspace.shared.open(url)
    }
}
