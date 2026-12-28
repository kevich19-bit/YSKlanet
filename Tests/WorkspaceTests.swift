import AppKit

@MainActor
enum WorkspaceTests {
    static func run(screen:NSScreen,check:(Bool,String)->Void) async {
        do {
            let scenes=EdgeModel(defaults:nil)
            scenes.prefs.design.perimeter=PerimeterOptions.preset(.frost)
            scenes.prefs.design.perimeter.enabled=true
            scenes.saveLook(0)
            scenes.rename(0,as:"Полярный свет")
            scenes.prefs.design.perimeter=PerimeterOptions()
            scenes.prefs.hideIslandContent=true
            scenes.prefs.globeFollows=false
            scenes.prefs.reduceMotion=true
            check(!scenes.bindLook(-1) && !scenes.bindLook(1),"Require existing scene before changing a project")
            check(scenes.bindLook(0) && scenes.project.scene?.title=="Полярный свет" &&
                  scenes.prefs.design.perimeter.style == .frost && scenes.prefs.design.perimeter.enabled,
                  "Apply a named frame from a slot and attach a snapshot")
            check(scenes.prefs.hideIslandContent && !scenes.prefs.globeFollows && scenes.prefs.reduceMotion,
                  "Bound scene leaves session privacy and globe opt-out intact")
            scenes.saveLook(0,remove:true)
            check(scenes.project.scene?.title=="Полярный свет","Project scene is independent of slot deletion")
            scenes.tryScene(edges:PerimeterOptions.preset(.aurora))
            check(!scenes.bindLook() && scenes.project.scene?.design.perimeter.style == .frost,
                  "Do not attach an uncommitted visual trial")
            scenes.endTrial(keep:false)
        }
        let model = EdgeModel(defaults:nil)
        let first = model.project.id
        model.projects.edit { p in
            p.title = "Один"
            p.add("Проверить сборку")
            p.memo = "Подготовить изображение"
            p.shelf.append(Material(kind:.snippet,title:"Резюме",content:"{task} {project}"))
        }
        let initial=model.project.steps[0]
        let current=PlanDay(model.date)
        model.schedule(initial.id,for:first,on:current)
        let step = model.project.steps[0]
        check(step.due==current && model.projects.book.marks(for:MonthGrid(today:model.date,offset:0)).contains(current.day),"Set task date and mark calendar")
        model.openAgenda(current)
        check(model.deskSheet == .agenda(current),"Calendar opens the selected day")
        model.deskSheet=nil
        model.removeTask(step.id)
        check(model.project.steps.isEmpty && model.pendingRestore != nil, "Task removal offers recovery")
        model.restoreRemoval()
        check(model.project.steps == [step] && model.pendingRestore == nil,"Recover removed step")
        let clip = model.project.shelf[0]
        model.removeMaterial(clip.id)
        model.restoreRemoval()
        check(model.project.shelf == [clip],"Recover shelf item with content")
        model.prefs.selected = .jade
        model.bindLook()
        model.editProjects { $0.create("Два",color:.teal,kind:.design) }
        let second = model.project.id
        model.choose(.onyx)
        model.bindLook()
        model.prefs.gestures.horizontal = .projects
        model.handle(GestureStep(kind:.horizontal,direction:-1),haptic:false)
        check(model.project.id == first && model.theme == .jade && model.islandPage == 4,"Gesture restores project, scene and island")
        check(model.project.memo == "Подготовить изображение" && model.project.shelf.count == 1,"Project note and shelf travel together")
        check(model.results("проверить сборку").contains(where: { $0.detail == "Один" }),"Search across project tasks")
        check(model.results("изображение").contains(where: { $0.symbol == "note.text" }),"Search memo without exposing its contents in results")
        check(model.results("резюме").contains(where: { $0.name == "Резюме" }),"Search project snippets")
        model.startTimer()
        model.cycleProject(1)
        check(model.project.id == second && model.theme == .onyx && model.project.memo.isEmpty,"No cross-project memo spill")
        try? await Task.sleep(for:.milliseconds(1080))
        model.startTimer()
        check(model.projects.book.list[0].focusSeconds >= 1 && model.project.focusSeconds == 0,"Timer credits originating project after switch")
        model.resetTimer()
        model.storeColor(0xBAFE01,projectID:first)
        check(model.project.colors.isEmpty && model.projects.book.list[0].colors == [0xBAFE01],"Eyedropper callback binds original project")
        model.reset()
        check(model.projects.book.list.count == 2 && model.project.id == second,"Preferences reset retains projects")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Orbit-Tests-" + UUID().uuidString,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
            defer { try? FileManager.default.removeItem(at:root) }
            let file = root.appendingPathComponent("Projects-v1.json")
            let store = ProjectStore(language:.ru,persistent:false,testURL:file)
            store.update { $0 = model.projects.book }
            store.flush()
            let restored = ProjectStore(language:.en,persistent:false,testURL:file)
            check(!restored.storageUnavailable && restored.book == model.projects.book,"Native atomic project persistence and reload")
            let attrs = try FileManager.default.attributesOfItem(atPath:file.path)
            check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600,"Project book is owner read/write only")
            let bad = Data("invalid".utf8)
            try bad.write(to:file)
            let locked = ProjectStore(language:.ru,persistent:false,testURL:file)
            check(locked.storageUnavailable && !locked.edit(nil,{ $0.memo = "Changed" }),"Unreadable project store fails closed")
            locked.flush()
            check((try? Data(contentsOf:file)) == bad, "Corrupt store remains untouched")
            try projectMigration(root:root,check:check)
            let sample = root.appendingPathComponent("project-note.txt")
            try Data("fixture".utf8).write(to:sample)
            check(ShelfAccess.classify(sample) == .file && ShelfAccess.classify(root) == .folder,"Local files and folders classified")
            let link = root.appendingPathComponent("alias")
            try FileManager.default.createSymbolicLink(at:link,withDestinationURL:sample)
            check(ShelfAccess.classify(link) == nil,"Shelf rejects symlink")
            let script = root.appendingPathComponent("script")
            try Data("fixture".utf8).write(to:script)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
            check(ShelfAccess.classify(script) == nil,"Shelf rejects executable regular file")
            let command = root.appendingPathComponent("disabled.command")
            try Data("fixture".utf8).write(to:command)
            check(ShelfAccess.classify(command) == nil,"Reject executable format even with mode bits cleared")
            check(ShelfAccess.classify(URL(string:"https://example.org")!) == nil,"File picker does not accept a website")
            check(!ShelfAccess.documents.contains("command") && !ShelfAccess.documents.contains("sh") && !ShelfAccess.documents.contains("app"),"No direct launch of apps or shell formats from shelf")
            if let material = ShelfAccess.make(sample), let token = material.bookmark {
                var old = false
                let decoded = try URL(resolvingBookmarkData:token,options:[.withSecurityScope,.withoutUI,.withoutMounting],
                                      relativeTo:nil,bookmarkDataIsStale:&old)
                check(decoded.lastPathComponent == sample.lastPathComponent && material.valid,"Scoped read-only bookmark resolves local fixture")
            } else {
                print("  INFO macOS did not grant a sandbox extension for an internal file. Picker remains a separate manual test.")
            }
        } catch { check(false,"Local storage fixture failed: \(error.localizedDescription)") }

        let turn = TurnFeedback()
        let center = CGPoint(x:screen.frame.midX,y:screen.frame.midY)
        model.settingsVisible = false
        model.prefs = Preferences()
        turn.apply(model,screen:screen)
        check(!turn.monitoring && turn.testPanel == nil,"No monitor or overlay at rest")
        for effect in TurnEffect.allCases {
            model.prefs.design.turn = effect
            turn.apply(model,screen:screen)
            turn.play(1,vertical:false,at:center)
            if effect == .off { check(turn.testPanel == nil,"Off disables turn overlay") }
            else {
                check(turn.testPanel?.isVisible == true && turn.testPanel?.ignoresMouseEvents == true &&
                      (turn.testPanel?.contentView as? TurnCanvas)?.kind == effect,
                      "Live non-intercepting overlay \(effect.rawValue)")
                try? await Task.sleep(for:.milliseconds(590))
                check(turn.testPanel == nil,"Temporary panel released \(effect.rawValue)")
            }
        }
        // Install and immediately remove without yielding to the event loop or recording data.
        model.prefs.externalScroll = true
        turn.apply(model,screen:screen)
        check(turn.monitoring,"Optional monitor registered for scroll only")
        model.paused = true
        turn.apply(model,screen:screen)
        check(!turn.monitoring && turn.testPanel == nil,"Pause removes scroll monitor")
        model.paused = false
        model.prefs.reduceMotion = true
        turn.apply(model,screen:screen)
        check(!turn.monitoring,"Reduce Motion suppresses external feedback")
        model.prefs.reduceMotion = false
        model.suspended = true
        turn.apply(model,screen:screen)
        check(!turn.monitoring,"Session suspend suppresses external feedback")
        model.prefs.externalScroll = false
        turn.stop()
        let systemTools = MacTool.allCases.filter { $0.path.hasPrefix("/System/Applications/") }
        check(systemTools.count == 14 && systemTools.allSatisfy(\.installed),"System application paths resolve")
        for app in MacTool.allCases.filter({ $0.path.hasPrefix("/Applications/") && $0.installed }) {
            let passed = await Task.detached { app.trusted }.value
            print("  \(app.rawValue) publisher and ID \(passed ? "match" : "not available, launch blocked")")
            if passed { check(passed, "Application identity verified without launching \(app.rawValue)") }
            else { print("  SKIP blocked by signature requirement. This is not a successful identity check.") }
        }
    }
}

extension WorkspaceTests {
    private static func projectMigration(root:URL,check:(Bool,String)->Void) throws {
        let dir=root.appendingPathComponent("Migration",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let pair=dir.appendingPathComponent("Pair",isDirectory:true)
        try FileManager.default.createDirectory(at:pair,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let v1=pair.appendingPathComponent(ProjectFile.legacy)
        let v2=pair.appendingPathComponent(ProjectFile.previous)
        let v3=pair.appendingPathComponent(ProjectFile.current)
        var v=ProjectBook(.ru);v.version=1
        let firstData=try JSONEncoder().encode(v)
        try firstData.write(to:v1)
        try Data([42]).write(to:v2)
        check(ProjectStore(language:.en,persistent:false,testURL:v3).storageUnavailable && LocalNode.at(v3)==nil,
              "Corrupt v2 is never replaced with an obsolete v1 copy")
        v.version=2;v.list[0].memo="Saved in 6.0"
        let secondData=try JSONEncoder().encode(v)
        try secondData.write(to:v2)
        let moved=ProjectStore(language:.en,persistent:false,testURL:v3)
        check(!moved.storageUnavailable && moved.book.version==3 && moved.project.memo==v.current.memo,
              "Import 6.0 without losing data or falling back to v1")
        moved.edit{$0.handoff="7.0"}
        moved.flush()
        check((try? Data(contentsOf:v1))==firstData && (try? Data(contentsOf:v2))==secondData &&
              ProjectStore(language:.en,persistent:false,testURL:v3).project.handoff=="7.0",
              "Leave both predecessors byte-for-byte unchanged after first edits")
        let old=dir.appendingPathComponent(ProjectFile.legacy)
        let current=dir.appendingPathComponent(ProjectFile.current)
        var legacy=ProjectBook(.ru)
        legacy.version=1
        legacy.list[0].add("Old task")
        legacy.list[0].memo="Private fixture"
        let bytes=try JSONEncoder().encode(legacy)
        try bytes.write(to:old)
        let first=ProjectStore(language:.ru,persistent:false,testURL:current)
        check(!first.storageUnavailable && first.book.version==3 && first.book.active==legacy.active && first.project.memo==legacy.current.memo,
              "Migrate a v1 book to a separate private v3 file")
        let rival=ProjectStore(language:.en,persistent:false,testURL:current)
        first.edit{$0.memo="In progress"}
        first.flush()
        check(!first.saveError && (try? Data(contentsOf:old))==bytes,"Migration does not overwrite v1 on save")
        let migrated=ProjectStore(language:.en,persistent:false,testURL:current)
        check(migrated.book==first.book && migrated.project.memo=="In progress","Prefer saved v3 on next launch")
        rival.edit{$0.memo="Stale write"}
        rival.flush()
        check(rival.saveError && ProjectStore(language:.en,persistent:false,testURL:current).book==first.book,
              "Stale instance cannot overwrite a more recent file")
        var new=Preferences()
        PointerSet.planet.apply(&new)
        first.edit{$0.scene=SavedLook(new,active:.onyx)}
        first.flush()
        let copy=ProjectStore(language:.ru,persistent:false,testURL:current)
        check(copy.project.scene?.design.turn == .weave && !copy.storageUnavailable && copy.project.scene?.pointer == .braid,
              "New effects round-trip with the new book")
        check(LocalNode.at(current).map{$0.mode & 0o777==0o600 && $0.links==1}==true,"Published project permissions")
        let temp=try FileManager.default.contentsOfDirectory(atPath:dir.path)
        check(!temp.contains{$0.hasPrefix(".project-")},"No partial files after successful commits")
        let broken=Data("invalid".utf8)
        try broken.write(to:current)
        let disabled=ProjectStore(language:.ru,persistent:false,testURL:current)
        check(disabled.storageUnavailable && (try? Data(contentsOf:current))==broken,"Corrupt v3 refuses stale migration")
        try FileManager.default.removeItem(at:current)
        try FileManager.default.createSymbolicLink(at:current,withDestinationURL:old)
        check(ProjectStore(language:.en,persistent:false,testURL:current).storageUnavailable,"Reject a link as current data")
        copy.edit{$0.memo="Not written"}
        copy.flush()
        check(copy.saveError && (try? Data(contentsOf:old))==bytes,"A swapped link cannot redirect saving")
        try FileManager.default.removeItem(at:current)
        try FileManager.default.linkItem(at:old,to:current)
        check(ProjectStore(language:.en,persistent:false,testURL:current).storageUnavailable,"Reject hardlinked project data")
        try FileManager.default.removeItem(at:current)
        try FileManager.default.removeItem(at:old)
        let external=dir.appendingPathComponent("external.json")
        try bytes.write(to:external)
        try FileManager.default.createSymbolicLink(at:old,withDestinationURL:external)
        check(ProjectStore(language:.ru,persistent:false,testURL:current).storageUnavailable && LocalNode.at(current)==nil,
              "Ignore symlinked legacy data, do not create an empty book")
    }
}
