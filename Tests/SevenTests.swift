import SwiftUI
import AppKit
import Metal
import CoreText
import Security

@MainActor
enum SevenTests {
    static func editorChecks(_ check:(Bool,String)->Void) async {
        check(Set(MacTool.editors).count==4,"Four editor profiles")
        for app in MacTool.editors {
            let rule=app.editorRule.flatMap(SoftwareReview.requirement)
            check(NSImage(systemSymbolName:app.symbol,accessibilityDescription:nil) != nil,"Editor icon available")
            check(rule != nil && !app.editorPaths.isEmpty && !app.editorIDs.isEmpty,"Static trust requirement for \(app.rawValue)")
            check(app.editorPaths.allSatisfy{$0.hasPrefix("/Applications/") && !$0.contains("..")} &&
                  app.verifiedEditor(path:"/Applications/Other.app")==nil,"Deny out-of-policy editor paths")
            check(app.editorTypes.isDisjoint(with:["app","dmg","html","url","sh","shortcut","webloc","pkg","pdf"]),
                  "Restrict editor delivery to known document types")
        }
        let root=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Editors-"+UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
            defer {try? FileManager.default.removeItem(at:root)}
            let file=root.appendingPathComponent("Project.prproj")
            try Data("demo".utf8).write(to:file)
            guard let node=LocalNode.at(file) else {check(false,"Editor fixture");return}
            let app=URL(fileURLWithPath:MacTool.premiere.path)
            func plan(_ apps:[URL])->FileHandoff {FileHandoff.plan(file,editor:.premiere,app:app,handlers:apps,expected:node)}
            check(plan([app]) == .send && plan([]) == .manual,"Send only to registered editor or reveal for manual import")
            check(FileHandoff.plan(file,editor:.figma,app:app,handlers:[app],expected:node) == .unavailable,"No format crossover")
            try Data("new contents".utf8).write(to:file)
            check(plan([app]) == .unavailable,"Changed file halts handoff")
            let fake=root.appendingPathComponent("Sample.app",isDirectory:true)
            let main=fake.appendingPathComponent("Contents/MacOS/Document")
            try FileManager.default.createDirectory(at:main.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data("metadata".utf8).write(to:fake.appendingPathComponent("Contents/Info.plist"))
            try Data("fixture".utf8).write(to:main)
            let target=ApplicationTarget(fake.path)
            check(target?.tracking(main)==nil && target?.tracking(file)==nil,"Refuse unsigned file shapes and unrelated paths")
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:main.path)
            let verified=target?.tracking(main)
            check(verified?.valid==true,"Remember the validated executable identity at confirmation")
            try Data("different fixture".utf8).write(to:main,options:.atomic)
            check(verified?.valid==false,"A replacement during confirmation blocks editor delivery")
            let selfApp=Bundle.main.bundleURL
            var code:SecStaticCode?
            var location:CFDictionary?
            guard let fixture=ApplicationTarget(selfApp.path),
                  SecStaticCodeCreateWithPath(selfApp as CFURL,[],&code)==errSecSuccess,let code,
                  SecCodeCopySigningInformation(code,[],&location)==errSecSuccess,
                  let fileURL=(location as? [String:Any])?[kSecCodeInfoMainExecutable as String] as? URL else {
                check(false,"Resolve test bundle executable from signing information");return
            }
            check(fixture.tracking(fileURL)?.valid==true,"Local signed test app resolves to its exact executable")
        } catch {check(false,"Temporary handoff fixture")}
        let system=await Task.detached{MacTool.notes.verifiedApplication()?.valid==true}.value
        check(system,"Built-in Notes path is still usable")
        let safari=await Task.detached{MacTool.safari.verifiedApplication()?.valid==true}.value
        check(safari,"Apple-signed Safari, including system Cryptex path")
    }

    private final class FocusProbe:NSWindow {
        private(set) var requests=0
        override func makeKeyAndOrderFront(_ sender:Any?) {
            requests+=1
            super.makeKeyAndOrderFront(sender)
        }
    }

    static func focusChecks(_ check:(Bool,String)->Void) {
        // A dismissed alert must not keep the keyboard. Stale claims from a
        // now hidden panel cannot make an invisible surface visible.
        typealias Target=EdgeController.ReturnFocus
        for bits in 0..<32 {
            let main=bits&1 != 0,memo=bits&2 != 0,shelf=bits&4 != 0
            let memoKey=bits&8 != 0,shelfKey=bits&16 != 0
            let got=Target.target(main:main,memo:memo,shelf:shelf,memoKey:memoKey,shelfKey:shelfKey)
            let available:[Target]=[(main ? .main:.none),(memo ? .memo:.none),(shelf ? .shelf:.none)].filter{$0 != .none}
            check(available.isEmpty ? got == .none:available.contains(got),"Only restore an on-screen keyboard target · \(bits)")
            if memo && memoKey {check(got == .memo,"Resume the focused note")}
            else if shelf && shelfKey {check(got == .shelf,"Resume the focused shelf")}
            else {check(got == (available.first ?? .none),"Prefer the main window for ambiguous focus")}
        }
        let menu=NSApp.mainMenu, provider=NSApp.servicesProvider
        defer {NSApp.mainMenu=menu;NSApp.servicesProvider=provider}
        let model=EdgeModel(defaults:nil)
        model.prefs.island=false
        model.prefs.desktop=false
        model.paused=true
        let actual=EdgeController(model:model)
        let win=FocusProbe(contentRect:.init(x:(NSScreen.main?.frame.maxX ?? 1600)+6000,y:0,width:340,height:225),
                           styleMask:[.titled,.closable],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false
        model.work.mainWindow=win
        let field=NSTextField(string:"Synthetic")
        win.contentView=field
        win.makeKeyAndOrderFront(nil)
        _=win.makeFirstResponder(field)
        model.settingsVisible=true
        let prior=win.requests
        check(actual.beginPresentation() && !win.isVisible && win.requests==prior,"Conceal without reactivating")
        actual.restoreAfterPresentation()
        check(win.isVisible && win.requests==prior+1 && model.settingsVisible,"Receive keyboard focus once after explicit reveal")
        actual.restoreAfterPresentation()
        check(win.requests==prior+1,"Duplicate reveal cannot activate the app")
        win.orderOut(nil)
        model.settingsVisible=false
        check(actual.beginPresentation(),"Conceal an inactive workspace")
        actual.restoreAfterPresentation()
        check(!win.isVisible && win.requests==prior+1 && !model.settingsVisible,"Closed window stays closed")
        model.profiles.setReady(false)
    }

    static func presentationChecks(_ check:(Bool,String)->Void) {
        focusChecks(check)
        let suite="studio.ysk.edge.test.v7.privacy."+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suite) else {check(false,"Privacy suite");return}
        let provider=NSApp.servicesProvider
        let menu=NSApp.mainMenu
        defer {NSApp.mainMenu=menu;NSApp.servicesProvider=provider;defaults.removePersistentDomain(forName:suite)}
        let model=EdgeModel(defaults:defaults)
        let controller=EdgeController(model:model)
        let main=controller.makeWindow()
        main.setFrameOrigin(NSPoint(x:(NSScreen.main?.frame.maxX ?? 1600)+6000,y:0))
        main.orderFrontRegardless()
        model.settingsVisible=true
        model.prefs.island=false
        model.prefs.desktop=false
        model.paused=true // This pre-existing choice must survive the transition.
        model.projects.edit{$0.title="PRIVATE WINDOW";$0.handoff="PRIVATE NEXT";$0.memo="PRIVATE NOTES"}
        model.deskSheet = .library
        check(!controller.beginPresentation() && !model.presenting,"Do not mask a pending decision or imply it is hidden")
        model.deskSheet=nil
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".txt")
        defer {try? FileManager.default.removeItem(at:path)}
        do {try Data("local".utf8).write(to:path)} catch {check(false,"Temporary transfer");return}
        guard let file=LocalAccess(path,kind:.file),model.work.transit.add(file) else {check(false,"Add temporary item");return}
        model.mac.choices.readouts=["cpu","timer"]
        model.startTimer()
        let old=model.prefs,session=model.fileSession
        let panelMenu=NSMenu()
        controller.menuNeedsUpdate(panelMenu)
        check(panelMenu.items.count>10,"Regular menu before sharing")
        check(controller.beginPresentation() && model.presenting && !model.running &&
              !model.settingsVisible && !main.isVisible && main.contentView?.isHidden==true,
              "Hide the native window and all personal controls")
        check(!controller.beginPresentation() && model.fileSession != session,"Render stale callbacks invalid and avoid double entry")
        check(!model.quitExplanation.contains("полка") && !model.quitExplanation.contains("PRIVATE") &&
              !model.quitExplanation.contains("shelf"),"Concealed quit remains generic")
        let reopened=EdgeModel(defaults:defaults)
        check(reopened.presenting && !reopened.running && !reopened.canUsePersonalUI,"Reopening during sharing stays concealed")
        controller.menuNeedsUpdate(panelMenu)
        check(panelMenu.items.count==2 && panelMenu.items.allSatisfy{$0.submenu==nil && !$0.title.contains("PRIVATE")},
              "Protected menu is limited to confirm restore and quit")
        check(model.results("PRIVATE").isEmpty && StatusReadout.title(model).isEmpty &&
              StatusReadout.visible(model).isEmpty && !model.readyForSnapshot && !model.mayFloatActivity,
              "No search, stats, snapshot shortcut or floating panel while presenting")
        model.resumeWork();model.openLibrary();model.openEditors();model.showWelcome();model.showProfiles();model.openAI()
        model.openDesk(.link);controller.showWindow()
        check(model.deskSheet==nil && !main.isVisible,"Deferred navigation cannot reopen a personal view")
        check(model.work.transit.active && !file.closed && model.timer.phase == .running,
              "Keep the clip shelf reference and timer alive")
        model.suspended=true
        controller.restoreAfterPresentation()
        check(model.presenting && !main.isVisible,"No restoration in a suspended session")
        model.suspended=false
        controller.restoreAfterPresentation()
        check(!model.presenting && model.prefs==old && model.paused && main.isVisible &&
              main.contentView?.isHidden==false && model.project.memo=="PRIVATE NOTES" && model.work.transit.active,
              "Restore prior visibility and paused state without losing edits")
        check(!EdgeModel(defaults:defaults).presenting,"Explicit restore clears latch")
        check(controller.beginPresentation(),"Repeated entry")
        model.endPrivateSession()
        check(model.presenting && !model.work.transit.active && file.closed,"Lock revokes transient files even during a presentation")
        controller.restoreAfterPresentation()
        model.resetTimer()
        model.profiles.setReady(false)
        main.orderOut(nil)
    }

    static func quitTests(_ check:(Bool,String)->Void) {
        let local=EdgeModel(defaults:nil)
        local.prefs.language = .en
        check(local.quitNotes.isEmpty && local.exitPlan == .ready,"Idle exit has no misleading warnings")
        local.holdDraft("UNSUBMITTED",for:local.project.id,session:local.fileSession)
        check(local.exitPlan == .confirmActivity && local.quitNotes.count==1 &&
              local.quitExplanation.contains("task drafts") && !local.quitExplanation.contains("UNSUBMITTED"),
              "Task field remains private but triggers a specific warning")
        let initial=Set(local.quitNotes)
        local.work.clips.remember=true
        local.work.clips.noteCopy("PRIVATE CLIPBOARD")
        local.work.clips.draft="PRIVATE DRAFT"
        check(local.quitNotes.count==3 && !local.quitExplanation.contains("PRIVATE") &&
              !local.quitExplanation.contains("playback") && !local.quitExplanation.contains("shelf"),
              "Only open tools appear, without contents")
        check(!local.mayConfirmExit(initial),"Additional risk requires a fresh decision")
        local.work.clips.clear()
        check(local.mayConfirmExit(initial),"A resolved risk cannot block confirmed exit")
        local.tidyDrafts(clear:true)
        local.deskSheet = .library
        check(local.quitNotes.count==1 && local.quitExplanation.contains("dialog"),"Open template form warns before discarding")
        local.deskSheet=nil
        local.startTimer()
        check(local.quitExplanation.contains("paused"),"Saved timer explanation")
        local.startTimer()
        check(local.exitPlan == .ready,"Already paused recoverable timer does not require confirmation")
        local.rememberTimer=false
        check(local.quitExplanation.contains("reset") && local.exitPlan == .confirmActivity,"Disabled checkpoint explains the loss")
        local.prefs.language = .ru
        check(local.quitExplanation.contains("Отсчёт сбросится") && !local.quitExplanation.contains("полка"),"Russian timer explanation")
        local.work.confirmQuit=false
        check(local.exitPlan == .ready,"Respect optional session confirmations")
        local.resetTimer()
    }

    static func profileTests(_ check:(Bool,String)->Void) {
        let suite="studio.ysk.edge.test.v7.profiles."+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suite) else {check(false,"Rule test suite");return}
        defer {defaults.removePersistentDomain(forName:suite)}
        let model=EdgeModel(defaults:defaults)
        let control=model.profiles
        let initial=model.prefs
        let current=model.theme
        let other=WorkRule.suggested(.figma)
        let edit=WorkRule.suggested(.premiere)
        control.setReady(true)
        check(!control.listening && !control.table.enabled,"No default foreground tracking")
        control.enable(true)
        check(!control.listening,"No observer on empty table")
        control.put(edit);control.put(other)
        check(!control.listening && control.active==nil,"Saving an appearance never opts in")
        control.enable(true)
        check(control.listening && control.table.match(MacTool.figma.path)==other,"Observe only after explicit opt-in")
        check(control.table.match("/tmp/Figma.app")==nil && control.table.match("/Applications/Figma.app.invalid")==nil,
              "Ignore arbitrary paths and similar names")
        control.simulate(MacTool.premiere.editorPaths[1])
        check(model.workProfile==edit && model.theme == .titanium && model.skin == .graphite && !model.motion,
              "Editing profile changes palette and suppresses movement")
        check(model.prefs==initial && defaults.data(forKey:EdgeModel.preferencesKey)==nil,"No writes to preferences under a profile")
        model.saveLook(0)
        check(model.looks.first??.theme==current,"Never save an automatic override as a personal theme")
        model.tryScene()
        check(model.workProfile==nil,"Manual preview temporarily outranks automatic theme")
        model.endTrial(keep:false)
        control.simulate(MacTool.figma.path)
        check(model.workProfile==other && model.theme == .tide,"Switch directly between foreground apps")
        model.suspended=true
        check(model.workProfile==nil,"No active profile during system suspension")
        model.suspended=false
        control.simulate("")
        check(model.theme==current && model.prefs==initial,"Restore previous theme unchanged")
        for i in 0..<250 {control.simulate(i%2==0 ? MacTool.figma.path:"/tmp/nowhere")}
        check(control.active==nil && model.prefs==initial,"Rapid focus changes leave no cumulative modifications")
        let bytes=defaults.data(forKey:WorkProfiles.key)
        check(RuleTable.decode(bytes)==control.table,"Persist selected rules")
        let text=String(decoding:bytes ?? Data(),as:UTF8.self)
        check(!text.contains("/") && !text.contains("history") && !text.contains("pid"),"No observed path or identifier history")
        control.simulate(MacTool.figma.path)
        control.setReady(false)
        check(!control.listening && control.active==nil,"Session lock drops both observer and effective profile")
        control.remove(.figma);control.remove(.premiere)
        check(!control.table.enabled && control.table.items.isEmpty,"No last dangling rule")
        let invalid=RuleTable(enabled:true,items:[other,other])
        check(!RuleTable.decode(try? JSONEncoder().encode(invalid)).enabled &&
              !RuleTable.decode(Data(count:8193)).enabled,"Reject repeated or oversized profiles")
        model.reset()
        check(defaults.data(forKey:WorkProfiles.key)==nil,"Clear rules on reset")
    }

    static func exampleFolder() throws ->URL {
        #if EDGE_PREVIEWS
        // Foundation maps the non-sandbox temp directory to /var (a link).
        let root=URL(fileURLWithPath:".build",isDirectory:true).appendingPathComponent("Sources-"+UUID().uuidString,isDirectory:true)
        #else
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("Sources-"+UUID().uuidString)
        #endif
        let attr700:[FileAttributeKey:Any]=[.posixPermissions:0o700]
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:attr700)
        guard let fixture=Bundle.main.url(forResource:"fixture7",withExtension:"json") else {throw CocoaError(.fileNoSuchFile)}
        try Data(contentsOf:fixture).write(to:root.appendingPathComponent("activity.json"))
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:root.appendingPathComponent("activity.json").path)
        try JSONEncoder().encode(AIFile(version:1,tasks:[])).write(to:root.appendingPathComponent("status.json"))
        return root
    }

    static func burstTests(_ check:(Bool,String)->Void) async {
        let model=EdgeModel(defaults:nil)
        let hub=model.ai
        do {
            let folder=try exampleFolder()
            defer {hub.stop();try? FileManager.default.removeItem(at:folder)}
            let primary=folder.appendingPathComponent("status.json")
            let optional=folder.appendingPathComponent("codex.json")
            let encoder=JSONEncoder()
            let feed=try encoder.encode(CodexFeed(version:1,checked:Date().timeIntervalSince1970,live:false,chats:[]))
            let malformed=Data("invalid".utf8)
            var manual=AICenter.examples(model)[0]
            func ready(_ test:()->Bool)async -> Bool {
                let deadline=ContinuousClock.now.advanced(by:.seconds(2))
                while !test(),ContinuousClock.now<deadline {try? await Task.sleep(for:.milliseconds(20))}
                return test()
            }
            guard hub.attach(folder,remember:false) else {check(false,"Attach rapid-write fixture");return}
            var frames=Set<Int>()
            for step in 1...48 {
                manual.progress=step
                try encoder.encode(AIFile(version:1,tasks:[manual])).write(to:primary,options:.atomic)
                if step.isMultiple(of:4) {try (step.isMultiple(of:8) ? feed:malformed).write(to:optional,options:.atomic)}
                try? await Task.sleep(for:.milliseconds(20))
                if let progress=hub.jobs.first?.progress, progress<48 {frames.insert(progress)}
            }
            print("  Distinct progress readings during 48 rapid replacements:",frames.count)
            check(frames.count>=3,"Continuous writes do not starve live progress")
            let final=await ready {hub.jobs==[manual] && hub.feed != nil}
            check(final && !hub.unavailable && hub.finished==nil,"Last frame sticks without a fake completion")
            for cycle in 1...12 {
                try malformed.write(to:optional,options:.atomic)
                let hidden=await ready {hub.feed==nil}
                check(hidden && hub.jobs==[manual] && !hub.unavailable,"Optional file discarded independently \(cycle)")
                try feed.write(to:optional,options:.atomic)
                let restored=await ready {hub.feed != nil}
                check(restored && hub.jobs==[manual] && !hub.unavailable,"Optional file restored independently \(cycle)")
            }
            hub.reload()
            hub.reload()
            hub.stop()
            try? await Task.sleep(for:.milliseconds(220))
            check(hub.folder==nil && hub.feed==nil && hub.jobs.isEmpty,"No scheduled read can restore disconnected data")
        } catch {check(false,"Rapid replacements fixture error")}
    }

    static func processTests(_ check:(Bool,String)->Void) async {
        let suite="studio.ysk.edge.test.v7.events."+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suite) else {check(false,"Source test suite");return}
        defer {defaults.removePersistentDomain(forName:suite)}
        do {
            let folder=try exampleFolder()
            defer {try? FileManager.default.removeItem(at:folder)}
            let path=folder.appendingPathComponent("activity.json")
            let raw=try Data(contentsOf:path)
            let clock=Date().timeIntervalSince1970
            guard let all=SignalFile.decode(raw,now:clock),let chat=all.first(where:{$0.source == .codex}),
                  let render=all.first(where:{$0.source == .render}) else {check(false,"Decode Python adapter fixtures");return}
            check(all.count==5 && chat.state == .review && !String(decoding:raw,as:UTF8.self).contains("UNSHARED"),
                  "Accept cross-language events without agent input")
            check(SignalFile.decode(raw,now:clock+87000)==[] && SignalFile.decode(raw,now:clock-2000)==nil &&
                SignalFile.decode(Data(count:65537),now:clock)==nil,"Expiry, future and bounded decoding")
            let writer=JSONEncoder()
            writer.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
            func encode(_ events:[ProcessSignal])throws->Data {try writer.encode(SignalFile(version:1,events:events))+Data([10])}
            let duplicate=try encode([chat,chat])
            let unknown=Data(String(decoding:raw,as:UTF8.self).replacingOccurrences(of:"\"version\":1",with:"\"extra\":1,\"version\":1").utf8)
            check(SignalFile.decode(duplicate,now:clock)==nil && SignalFile.decode(unknown,now:clock)==nil,"Reject duplicates and extra fields")
            let id=chat.id,job=chat.job(.ru)
            let named=AIJob(id:"real",agent:"Expert",project:"Demo",title:"A task",detail:"Steps",
                            state:.running,updated:clock,threadKey:chat.chatID)
            check(SignalFile.extra([chat],manual:[named],feed:nil,now:clock,lang:.ru).isEmpty &&
                SignalFile.extra([chat],manual:[job],feed:nil,now:clock,lang:.ru).isEmpty,
                "No duplicate for hand-written Codex updates or deliberate collision")
            check(render.job(.en).progress==42 && render.job(.en).title=="Монтаж" &&
                  render.job(.en).inactive(Date(timeIntervalSince1970:render.stamp+3600)) &&
                  render.job(.ru).title==render.job(.en).title,"Localized UI preserves explicit labels")
            var frame=render
            frame.done=100
            check(frame.valid(clock) && frame.job(.ru).progress==99,"No inferred success at last frame")
            frame.done=101
            check(!frame.valid(clock),"Deny out-of-range counts")
            frame=render;frame.label="file:///private"
            check(!frame.valid(clock),"Refuse paths")
            let model=EdgeModel(defaults:defaults)
            let hub=model.ai
            func settle() async {try? await Task.sleep(for:.milliseconds(370))}
            check(hub.attach(folder),"Attach fixture for optional events")
            await settle()
            check(!hub.signalMissing && hub.jobs.isEmpty && hub.signalKinds.isEmpty,"No opt-in by default")
            hub.setSignal(.codex,enabled:true)
            await settle()
            check(hub.jobs.map(\.id)==[id] && hub.attention==nil,"Opt-in hydrates requested source without stale alerts")
            for source in SignalKind.allCases {hub.setSignal(source,enabled:true)}
            await settle()
            check(Set(hub.jobs.map(\.id)).count==5 && hub.active.count==4 && hub.history.count==1 &&
                  hub.jobs.allSatisfy{$0.valid && $0.result==nil},"Signals share one monitor, no result launching")
            model.prefs.language = .en
            check(model.quitNotes.count==1 && model.quitExplanation.contains("External jobs keep running") &&
                  !model.quitExplanation.contains("shelf"),"A status feed explains only the loss of monitoring")
            check(hub.jobs.contains{$0.detail=="42 of 100 frames"},"Language change refreshes event descriptions")
            hub.selected=render.id
            hub.setSignal(.render,enabled:false)
            check(hub.jobs.count==4 && hub.selected==nil && hub.signals.count==4,"Removing source revokes its selected row immediately")
            await settle()
            hub.stop()
            let restored=AIHub(defaults:defaults)
            restored.restore()
            await settle()
            check(restored.signalKinds.count==4 && restored.jobs.count==4,"Opt-in restored for that linked folder")
            restored.setSignal(.render,enabled:true)
            await settle()
            try Data("invalid".utf8).write(to:path,options:.atomic)
            await settle()
            check(!restored.unavailable && restored.signalMissing && restored.jobs.isEmpty,"Corrupt adapter file cannot take down manual status")
            try raw.write(to:path,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
            await settle()
            check(restored.jobs.count==5 && !restored.signalMissing,"Watcher refreshes after atomic replacement")
            let finished=ProcessSignal(source:.render,key:render.key,state:.complete,started:render.started,
                    updated:Int64(Date().timeIntervalSince1970*1000),label:render.label)
            try encode([finished]).write(to:path,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
            await settle()
            check(restored.finished?.id==render.id && restored.jobs.first?.progress==100,"Explicit signal closes job")
            restored.expireChanges(Date().addingTimeInterval(87000))
            check(restored.signals.isEmpty && restored.jobs.isEmpty && restored.finished==nil,"Day boundary purges even without file changes")
            restored.stop(forget:true)
            restored.restore()
            check(restored.folder==nil && restored.signalKinds.isEmpty,"Forget clears source choices")
            try FileManager.default.setAttributes([.posixPermissions:0o644],ofItemAtPath:path.path)
            check(SignalFile.read(folder,kinds:[.render])==nil,"Reject non-private events")
        } catch {check(false,"Private source fixture error")}
    }

    static func identityTests(_ check:(Bool,String)->Void) async {
        let suite="studio.ysk.edge.test.v7.identity."+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suite) else {check(false,"Identity suite");return}
        let keep=ReadingStyle.shared.chosen
        defer {defaults.removePersistentDomain(forName:suite);ReadingStyle.shared.use(keep)}
        let s=ReadingStyle(defaults:defaults)
        let model=EdgeModel(defaults:defaults)
        let phrase=Array("АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдеёжзийклмнопрстуфхцчшщъыьэюя«»№—0123456789AgQy".utf16)
        for choice in InterfaceFace.allCases {
            s.use(choice)
            check(ReadingStyle(defaults:defaults).chosen==choice,"Remember type \(choice.family)")
            for ru in [true,false] {
                func line(_ value:String,_ size:CGFloat,_ weight:Int)->CGFloat {
                    let font=choice.resolved(size,weight) as NSFont
                    return ceil((value as NSString).size(withAttributes:[.font:font]).width)
                }
                // 372 pt popover, including a keyboard chord column, leaves at least 195 pt.
                let label=ru ? "RU":"EN"
                let font=choice.resolved(11.5,500) as NSFont
                var tooLong=[String]()
                for link in StationLink.allCases {
                    let description=link.quickDetail(ru)
                    let bounds=(description as NSString).boundingRect(with:NSSize(width:195,height:400),
                        options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font])
                    if ceil(bounds.height)>34 || line(link.title(ru),13.5,675)>195 {tooLong.append(link.id)}
                }
                check(tooLong.isEmpty,"Compact titles and hints \(choice.family) \(label) \(tooLong.joined(separator:", "))")
                let title=line(ru ? "Оформление":"Appearance",25,700)
                let buttons=(ru ? ["Примерить 20 с","Пауза эффектов"]:["Try for 20s","Pause effects"])
                let width=buttons.reduce(title){sum,value in sum+line(value,12.5,675)+52}
                check(width+30<=598,"Minimum appearance title width \(choice.family) \(ru ? "RU":"EN")")
                let tabs=ru ? ["Темы","Сцены","Курсор","Частицы","Края"]:["Themes","Scenes","Pointer","Particles","Edges"]
                let total=tabs.reduce(CGFloat.zero){sum,value in sum+line(value,14,725)}
                let action=line(ru ? "Шрифт и знак":"Type and mark",12.5,600)+23
                check(total+action+5*21+8<=598,"Minimum appearance tab width \(choice.family) \(ru ? "RU":"EN")")
            }
            for (size,weight) in [(12,500),(13,625),(16,675),(25,700),(31,750)] {
                let font=choice.resolved(CGFloat(size),weight)
                var values=[CGGlyph](repeating:0,count:phrase.count)
                let all=CTFontGetGlyphsForCharacters(font,phrase,&values,phrase.count)
                check(all && !values.contains(0),"Cyrillic, punctuation and Latin · \(choice.family) \(size) pt")
            }
        }
        let win=NSWindow(contentRect:NSRect(x:8900,y:0,width:440,height:310),styleMask:[.borderless],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false
        let box=NSView(frame:NSRect(x:0,y:0,width:440,height:310))
        win.contentView=box
        let count=box.trackingAreas.count
        win.orderFrontRegardless()
        defer {win.orderOut(nil)}
        for mark in StudioMark.allCases {
            model.mark=mark
            check(EdgeModel(defaults:defaults).mark==mark && planetTemplate(mark).isTemplate,"Persist art and menu icon · \(mark.id)")
            if mark.isMatrix {
                check(Images.image(mark.asset).size.width>500 && Images.image(mark.asset+"Small").size.width>200,
                      "Matrix fallback and small emblem · \(mark.id)")
                let view=PlanetViewport(frame:NSRect(x:110,y:50,width:220,height:220),mark:mark)
                box.addSubview(view)
                box.layoutSubtreeIfNeeded()
                check(view.hasLocalArea && view.isStationary && view.hitTest(.zero)==nil,"Window-local mark · \(mark.id)")
                if MTLCreateSystemDefaultDevice() != nil {
                    view.testKeyWindow=true
                    view.testHover(NSPoint(x:405,y:285))
                    for _ in 0..<120 {
                        view.testLand()
                        if view.hasLiveSurface {break}
                        try? await Task.sleep(for:.milliseconds(25))
                    }
                    check(view.hasLiveSurface && view.isStationary && view.direction.x>0 && view.direction.y>0,
                          "Matrix settles at target · \(mark.id)")
                    view.testHover(NSPoint(x:400,y:90))
                    view.testHover(NSPoint(x:17,y:22))
                    view.testLand()
                    check(view.direction.x<0 && view.direction.y<0 && view.isStationary,"Reversal cancels previous target · \(mark.id)")
                    view.testKeyWindow=false
                    NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:win)
                    check(!view.hasLiveSurface && view.isStationary && view.direction == .zero,"Stop on resign key · \(mark.id)")
                }
                view.removeFromSuperview()
                check(!view.hasLocalArea && box.trackingAreas.count==count,"Remove local tracking · \(mark.id)")
            }
        }
        defaults.set("other",forKey:ReadingStyle.key)
        defaults.set("unknown",forKey:EdgeModel.markKey)
        check(ReadingStyle(defaults:defaults).chosen == .native && EdgeModel(defaults:defaults).mark == .fold,"Fallback after unrecognized choices")
        let current=StudioSample(model)
        var sample=current
        sample.language = .en;sample.face = .editorial;sample.mark = .layers
        check(current==StudioSample(model),"Type sample has no side effects")
        model.suspended=true
        sample.commit(to:model)
        check(current==StudioSample(model),"Cannot apply while locked")
        model.suspended=false
        sample.commit(to:model)
        check(StudioSample(model)==sample && model.interfaceLocale.identifier=="en_US","Apply explicit choices")
        let previous=model.project.id
        let session=model.fileSession
        model.holdDraft("Проверить кадр",for:previous,session:session)
        model.editProjects{$0.create("Other",color:.teal)}
        let next=model.project.id
        model.holdDraft("Wrong",for:previous,session:session)
        model.holdDraft("Other task",for:next,session:session)
        check(model.taskDrafts[previous]=="Проверить кадр" && model.taskDrafts[next]=="Other task" &&
            !model.finishDraft(previous,session:session),"Isolate unfinished input across projects")
        model.holdDraft(String(repeating:"x",count:241),for:next,session:session)
        check(model.taskDrafts[next]=="Other task" && !EdgeModel(defaults:defaults).taskDrafts.keys.contains(next),
              "Refuse oversized input without persisting drafts")
        model.selectProject(previous)
        check(model.finishDraft(previous,session:session) && !model.finishDraft(previous,session:session) &&
              model.project.next?.title=="Проверить кадр","Submit draft once to its own project")
        var runs=0
        model.pendingCommand=(session,{runs+=1})
        model.runPendingCommand();model.runPendingCommand()
        check(runs==1,"Palette executes once after dismissal")
        model.pendingCommand=(session,{runs+=1})
        model.endPrivateSession()
        model.runPendingCommand()
        model.holdDraft("stale",for:previous,session:session)
        check(model.taskDrafts.isEmpty && runs==1,"Lock drops pending actions and drafts")
        model.suspended=false
        model.follow(.identity)
        check(model.deskSheet == .identity,"Identity route in favorites")
        model.deskSheet=nil
        model.follow(.signals)
        check(model.page == .ai && model.ai.wantsSources,"One-step process inputs")
        check(StationLink.allCases.count==42 && ToolGroup.allCases.allSatisfy{group in
            StationLink.allCases.contains(where:{$0.group==group})},"Every catalog section has real actions")
    }

    static func run(_ check:(Bool,String)->Void) async {
        await identityTests(check)
        await processTests(check)
        await burstTests(check)
        profileTests(check)
        quitTests(check)
        presentationChecks(check)
        await editorChecks(check)
        let suite="studio.ysk.edge.test.v7."+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suite) else {check(false,"Private test suite");return}
        defer {defaults.removePersistentDomain(forName:suite)}
        let model=EdgeModel(defaults:defaults)
        check(model.offerWelcome && model.emptyStarter,"Fresh install starts from a blank, replaceable project")
        model.showWelcome()
        check(model.deskSheet == .welcome,"Interactive welcome is addressable")
        let initial=model.project
        var setup=FirstProject(origin:initial,mayReplace:true)
        setup.name="Первый монтаж";setup.kind = .video
        setup.material=Material(kind:.app,title:"Clock",content:"clock",pinned:true)
        check(setup.build(.ru)==nil,"Onboarding does not promote arbitrary app references to local files")
        setup.material=Material(kind:.file,title:"Clip.mov",bookmark:Data([31]),pinned:true)
        check(setup.build(.en)?.next?.title==ProjectKind.video.steps(.en).first,"Starter respects selected language")
        setup.first="Посмотреть дубли"
        check(model.begin(setup) && model.projects.book.list.count==1 && model.project.id==initial.id &&
              model.project.next?.title==setup.first && model.project.pins.count==1 && !model.offerWelcome,
              "Create and pin first material without leaving an empty duplicate")
        check(!model.begin(setup),"Reject duplicate submission on changed project")
        check(!EdgeModel(defaults:defaults).offerWelcome,"Remember the introduction")
        model.prefs.language = .en
        check(!EdgeModel(defaults:defaults).ru && model.project.title==setup.name,"Language change persists without translating user data")
        model.deskSheet=nil
        model.resumeWork()
        check(model.deskSheet == .resume && model.results("continue").contains{$0.detail=="⌘R"},"Resume from palette with no side effects")
        let task=model.project.steps[1]
        model.toggleTask(task.id)
        check(model.project.recentStep?.id==task.id && model.project.next?.title==setup.first,"Resume uses manual task order and interaction")
        model.removeTask(task.id)
        check(model.project.lastStep==nil,"Deleting recent task removes its reference")
        model.restoreRemoval()
        check(model.project.recentStep?.id==task.id,"Undo restores last task")
        guard let pin=model.project.pins.first else {check(false,"Material created");return}
        let replacement=Material(kind:.file,title:"New clip.mov",bookmark:Data([42]))
        let folder=Material(kind:.folder,title:"Clips",bookmark:Data([22]))
        check(!model.attach(folder,to:initial.id,replacing:pin) && !model.attach(replacement,to:UUID(),replacing:pin),
              "Refuse mismatched item types and lost project focus")
        check(model.attach(replacement,to:initial.id,replacing:pin) && model.project.pins.first?.id==pin.id &&
              model.project.pins.first?.title==replacement.title,"Reconnect safely retaining pin ID")
        for i in 1...5 {check(model.attach(Material(kind:.file,title:"\(i)",bookmark:Data([UInt8(i)])),to:initial.id),"Pin within limit")}
        check(!model.attach(folder,to:initial.id) && model.project.shelf.count==6,"No seventh pin")
        model.deskSheet=nil
        model.openLibrary()
        check(model.deskSheet == .library && model.results("templates").contains{$0.detail=="⌘T"},"Template library actions")
        guard let template=PlanTemplate(model.project,as:"Example"),model.store(template) else {check(false,"Store plan");return}
        var draft=PlanDraft(template,original:template)
        let old=draft.lines[1].id
        draft.move(old,by:-1);draft.move(old,by:-1)
        check(draft.lines[0].id==old && draft.lines.count==template.entry.tasks.count,"Bounded template reordering")
        draft.name="Review";draft.lines[0].due=PlanDay(model.date)
        guard let edited=draft.make() else {check(false,"Valid draft");return}
        check(model.store(edited,replacing:template) && model.projects.book.library.first==edited &&
              !model.store(template,replacing:template),"Edit a template and reject stale edits")
        check(model.addPortable(edited.entry,name:"Preview",restart:true,first:PlanDay(model.date)) &&
              model.project.shelf.isEmpty && model.project.lastStep==nil && model.project.next?.due==PlanDay(model.date),
              "Make independent project from library")
        model.deskSheet=nil
        let preserve=model.projects.book.list[0]
        setup.origin=model.project
        check(model.begin(setup) && model.projects.book.list.count==3 && model.projects.book.list[0]==preserve,
              "Replay never overwrites earlier work")
        model.suspended=true
        check(!model.begin(setup) && !model.store(template) && !model.attach(folder,to:model.project.id),"Deny edits during suspension")
        model.deskSheet=nil;model.resumeWork();model.openLibrary();model.showWelcome()
        check(model.deskSheet==nil,"No modal opens during suspension")
        defaults.removePersistentDomain(forName:suite)
        EdgeModel(defaults:defaults).finishWelcome()
        check(!EdgeModel(defaults:defaults).offerWelcome,"Skip also persists without creating demo content")
    }
}
