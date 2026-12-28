import AppKit

@MainActor
enum BackgroundTests {
    static func run(_ check:(Bool,String)->Void) async {
        await tracking(check)
        revisit(check)
        stripTests(check)
        deadlineLoad(check)
        let local=EdgeModel(defaults:nil)
        let now=local.date
        let examples=AICenter.examples(local)
        let demo=local.activity(example:true)
        check(demo.lines.count==4 && demo.attention==1 && demo.busy==2 && demo.monitor==3,"Demo count and closed task exclusion")
        check(demo.lines.first?.id == .job("design") && demo.status=="!1","Attention before background work")
        check(demo.matching("fFmpeg").count==1 && demo.matching("   ").count==4,"Case-insensitive task search")
        check(demo.matching("",phase:.running,project:examples[0].project).map(\.id)==[.job("cut")],"Filter by project and phase together")
        check(demo.lines.first?.percent==nil,"No invented percent for human review")
        for state in [AIState.failed,.review,.blocked,.waiting,.running,.queued,.deferred,.cancelled,.complete] {
            let item=AIJob(id:"sample",agent:"Renderer",project:"Project",title:"Test",detail:"Test",state:state,
                updated:now.timeIntervalSince1970,progress:state == .complete ? 100:nil)
            let row=ActivityLine.job(item,now:now,lang:.en)
            check(row.phase == .attention ? [.failed,.review,.blocked,.waiting].contains(state):
                  row.phase == .running ? state == .running:row.phase == .recent ? state.closed:
                  row.phase == .waiting && [.queued,.deferred].contains(state),"Explicit mapping "+state.rawValue)
        }
        let stale=ActivityLine.job(examples[0],now:now.addingTimeInterval(3600),lang:.ru)
        let future=ActivityLine.job(examples[0],now:now.addingTimeInterval(-3600),lang:.ru)
        let fixture=examples[0]
        check(!fixture.inactive(now.addingTimeInterval(3599.999)) && fixture.inactive(now.addingTimeInterval(3600.001)) &&
              !fixture.inactive(now.addingTimeInterval(-120)) && fixture.inactive(now.addingTimeInterval(-120.001)),
              "Freshness immediately before and after the inclusive one-hour and strict future boundaries")
        var accurate=true
        for offset in 0..<4096 {
            let time=Date(timeIntervalSinceReferenceDate:820_000_000+Double(offset)*0.00000012)
            let item=AIJob(id:"t",agent:"A",project:"P",title:"T",detail:"D",state:.running,updated:time.timeIntervalSince1970)
            accurate = accurate && item.inactive(time.addingTimeInterval(3600)) && !item.inactive(time.addingTimeInterval(-120))
        }
        check(accurate,"4096 subsecond clock alignments preserve exact stale and future limits")
        check(stale.phase == .stale && future.phase == .stale && stale.percent==nil && future.percent==nil,
              "Ignore stale or implausibly future progress")
        check(local.activity().lines.isEmpty && local.background.watched.isEmpty,"No observation or example jobs by default")
        local.ai.showingExample=true
        check(local.activity(peripheral:true).lines.isEmpty && local.islandAI==nil,"Demo does not leak to live panel or island")
        local.ai.showingExample=false
        let today=PlanDay(now)
        local.projects.edit { p in
            p.steps=[WorkStep(title:"Soon",due:today.plus(1)),WorkStep(title:"Old",due:today.plus(-3)),
                     WorkStep(title:"Today",due:today),WorkStep(title:"Later",due:today.plus(2)),
                     WorkStep(title:"Done",done:true,due:today), WorkStep(title:"No deadline")]
        }
        let project=local.project
        let agenda=local.activity()
        check(agenda.lines.map(\.title)==["Old","Today","Soon"] && agenda.attention==1 && agenda.pending==2,
              "Deadline scope includes overdue, today and tomorrow only")
        local.startTimer()
        let started=local.activity()
        check(started.busy==1 && started.lines.first{$0.id == .focus}?.percent==0,"Live focus in dashboard")
        local.pinActivity(.focus)
        check(local.activity().lines.first?.id == .focus && local.activity().attention==1,
              "Pin does not change attention count")
        local.startTimer()
        check(local.activity().lines.first?.phase == .waiting,"Paused timer has its own state")
        local.mac.choices.setActivity(.projects,show:false)
        check(local.activity().lines.count==1 && local.project==project,"Source filters leave project data intact")
        local.mac.choices.setActivity(.projects,show:true)
        local.mac.toggleReadout(.activity)
        local.prefs.metrics=false
        check(!local.mac.needsMeter && !local.mac.needsDevice && StatusReadout.title(local)=="!1","Activity count starts no meter")
        local.prefs.hideIslandContent=true
        check(local.activity(peripheral:true).lines.isEmpty && StatusReadout.visible(local).isEmpty &&
              local.background.order==nil && StatusReadout.title(local).isEmpty && !local.mayFloatActivity,
              "Privacy hides task count, clears session pin and prevents panel")
        local.prefs.hideIslandContent=false
        local.suspended=true
        check(local.activity().lines.isEmpty && !local.mayFloatActivity,"Suspension hides all background rows")
        local.suspended=false
        let id=project.steps[0].id
        local.openActivity(.step(project.id,id))
        check(local.highlightedTask==id && local.page == .desk,"Open exact project task from panel")
        local.highlightedTask=nil
        local.openActivity(.step(project.id,UUID()))
        check(local.highlightedTask==nil,"Stale task link fails closed")
        local.completeActivity(.step(project.id,id))
        local.completeActivity(.step(project.id,id))
        check(local.project.steps[0].done && !local.activity().lines.contains(where:{$0.id == .step(project.id,id)}),
              "Completing the same scheduled step is idempotent and removes it from the inspector")
        var data=MacChoices()
        for source in ActivitySource.allCases {data.setActivity(source,show:false)}
        check(data.hiddenActivities?.count==ActivitySource.allCases.count-1,"At least one visible source")
        data.hiddenActivities=["jobs","jobs","../../", "unknown"]
        let clean=MacChoices.decode(try? JSONEncoder().encode(data))
        check(clean.hiddenActivities==["jobs"],"Reject duplicate and unknown feed filters")
        data.hiddenActivities=ActivitySource.allCases.map(\.rawValue)
        check(MacChoices.decode(try? JSONEncoder().encode(data)).hiddenActivities==nil,"Invalid empty dashboard restored safely")
        let instance=NSRunningApplication.current
        let watch=FollowedApplication(title:"Fixture",instance:instance,started:30,exited:35)
        check(!watch.expired(at:36) && watch.expired(at:35+900) && watch.expired(at:20),
              "Bound retention of exit observations")
        check(FollowedApplication(title:"Fixture",instance:instance,started:1).expired(at:21601),"Six hour lifetime")
        local.background.follow(instance)
        check(local.background.watched.isEmpty,"Cannot follow our own process")
        let screens=[NSRect(x:0,y:0,width:1280,height:800),NSRect(x:-1920,y:120,width:1920,height:1080),
                     NSRect(x:50,y:-500,width:700,height:442),NSRect(x:-768,y:-320,width:267,height:150)]
        for area in screens {
            for saved in [nil,NSRect(x:0,y:0,width:3000,height:3000),NSRect(x:9999,y:-9999,width:423,height:362)] {
                let box=BackgroundPanel.place(saved,in:area)
                check(area.contains(box) && box.width<=540 && box.height<=762,"Bound task inspector to visible screen")
            }
        }
        local.prefs.island=false
        local.prefs.reduceMotion=true
        let owner=EdgeController(model:local)
        local.background.showPanel?()
        try? await Task.sleep(for:.milliseconds(160))
        check(local.background.visible && owner.activityPanel.testPanel?.isFloatingPanel==true &&
              owner.activityPanel.testPanel?.isKeyWindow==false,"Nonactivating native floating inspector")
        let height=owner.activityPanel.testPanel?.frame.height
        owner.activityPanel.toggle()
        check(local.background.folded && owner.activityPanel.testPanel?.frame.height==110,"Fold to a single task")
        let inspector=owner.activityPanel.testPanel
        let focus=local.timer.phase
        check(local.mayCleanKeyboard,"Cleaning available without a capture")
        local.mac.cleaning.testBegin()
        check(!local.mayCleanKeyboard && !local.mayFloatActivity && !local.animating &&
              inspector?.isVisible==false && !owner.island.testPanel.isVisible,"No visual effects or panels during cleaning")
        check(local.running && local.timer.phase==focus && local.background.folded,"Cleaning preserves timer and inspector state")
        local.mac.cleaning.stop()
        try? await Task.sleep(for:.milliseconds(140))
        check(local.mayCleanKeyboard && local.background.folded && inspector?.isVisible==true &&
              inspector===owner.activityPanel.testPanel,"Restore exactly the same folded panel after cleaning")
        owner.activityPanel.toggle()
        check(!local.background.folded && owner.activityPanel.testPanel?.frame.height==height,"Unfold restores previous size")
        local.prefs.hideIslandContent=true
        check(!local.background.visible && owner.activityPanel.testPanel==nil,"Changing privacy tears down inspector immediately")
        local.prefs.hideIslandContent=false
        local.background.showPanel?()
        let epoch=local.background.epoch
        local.mac.cleaning.testBegin()
        local.endPrivateSession()
        try? await Task.sleep(for:.milliseconds(100))
        check(!local.mac.cleaning.active && !local.background.visible && owner.activityPanel.testPanel==nil,
              "An interrupted cleaning session cannot re-open a private inspector")
        check(!local.background.visible && owner.activityPanel.testPanel==nil && local.background.epoch != epoch,
              "Session boundary closes panel and invalidates outstanding app picker")
        local.background.showPanel?()
        owner.activityPanel.testPanel?.performClose(nil)
        check(!local.background.visible && owner.activityPanel.testPanel==nil,"Native close does not notify the studio delegate")
        local.resetTimer()
    }
}

extension BackgroundTests {
    private static func tracking(_ check:(Bool,String)->Void) async {
        let local=EdgeModel(defaults:nil)
        let hub=local.ai
        let now=Date().timeIntervalSince1970
        let folder=FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("Activity-"+UUID().uuidString,isDirectory:true)
        let url=folder.appendingPathComponent("status.json")
        let manager=FileManager.default
        do {
            try manager.createDirectory(at:folder,withIntermediateDirectories:false)
            defer {hub.stop();try? manager.removeItem(at:folder)}
            func make(_ pct:Int?,_ index:Int,_ state:AIState = .running)->AIJob {
                AIJob(id:"backup",agent:"Renderer",project:"Example",title:"Short",detail:"Synthetic status",
                      state:state,updated:now+Double(index)-25,progress:pct)
            }
            func write(_ item:AIJob,replace:Bool=false) throws {
                let data=try JSONEncoder().encode(AIFile(version:1,tasks:[item]))
                if replace {try data.write(to:url,options:.atomic)}
                else {
                    let handle=try FileHandle(forWritingTo:url)
                    defer {try? handle.close()}
                    try handle.truncate(atOffset:0)
                    try handle.write(contentsOf:data)
                    try handle.synchronize()
                }
            }
            func settle(_ condition:()->Bool) async {
                for _ in 0..<32 {
                    if condition() {return}
                    try? await Task.sleep(for:.milliseconds(45))
                }
            }
            var requests=0
            hub.onAttention={_ in requests+=1;return true}
            try write(make(10,0),replace:true)
            check(hub.attach(folder,remember:false),"Attach isolated activity fixture")
            await settle { hub.jobs.count==1 }
            check(requests==0 && hub.changes.isEmpty,"No alert or fabricated history on initial load")
            let key=ActivityRoute.job("backup")
            let desk=local.background
            desk.schedule(key,minutes:5,model:local,now:10)
            let ticket=desk.reminders[key]
            desk.tick(local,now:310)
            check(ticket != nil && local.activityBadge()=="!1" && local.activity().attention==1 &&
                  local.gauge(for:key)?.fraction==0.1 && local.activity().lines.first?.statusIcon=="bell.badge.fill",
                  "A follow-up changes the badge and preserves measured progress")
            desk.cancel(key)
            let identity=LocalNode.at(url)?.inode
            try write(make(35,1))
            await settle { hub.jobs.first?.progress==35 }
            check(identity != nil && LocalNode.at(url)?.inode==identity && hub.jobs.first?.progress==35,
                  "In-place truncation and write observed without parent rename")
            check(hub.trail(for:make(35,1)).compactMap(\.percentage)==[10,35],"Record measured points only")
            try write(make(nil,2,.review),replace:true)
            await settle { hub.attention != nil }
            check(hub.attention?.state == .review && requests==1 && local.islandAI?.state == .review,
                  "A new request can surface on the island")
            try write(make(nil,3,.review))
            await settle { hub.jobs.first?.updated==make(nil,3,.review).updated }
            check(requests==1 && hub.jobs.first?.updated==make(nil,3,.review).updated,
                  "No duplicate alert and in-place observer rebound after replacement")
            try write(make(63,4))
            await settle { hub.jobs.first?.progress==63 }
            check(hub.changes.last?.percentage==63 && hub.attention==nil,"Reopened task removes obsolete attention")
            hub.expireChanges(Date().addingTimeInterval(TaskChange.retention+1))
            check(hub.changes.isEmpty,"Remove expired numeric trail")
            local.prefs.hideIslandContent=true
            try write(make(74,5))
            await settle { hub.jobs.first?.progress==74 }
            check(hub.jobs.first?.progress==74 && hub.changes.isEmpty && local.islandAI==nil,"Private display caches no progress samples")
            local.prefs.hideIslandContent=false
            try Data().write(to:url)
            await settle{hub.unavailable}
            check(hub.unavailable && hub.jobs.isEmpty && hub.changes.isEmpty,"Empty feed fails closed")
            try write(make(nil,6,.waiting))
            await settle{!hub.unavailable}
            check(!hub.unavailable && requests==1 && hub.attention==nil,"Recover from in-place invalid write without surprise notification")
            try write(make(76,7))
            await settle{hub.jobs.first?.progress==76}
            for i in 8...16 {
                try write(make(70+i,i))
                await settle{hub.jobs.first?.progress==70+i}
            }
            check(hub.trail(for:make(86,16)).count>8,"Expanded detail can access the full retained task trail")
            let name="result-"+String(repeating:"a",count:32)+".txt"
            let result=folder.appendingPathComponent(name)
            var completed=make(100,17,.complete)
            completed.result=name
            try Data("Synthetic result".utf8).write(to:result)
            desk.schedule(key,minutes:5,model:local,now:320)
            check(desk.reminders.count==1,"Schedule a second reminder on the same live job")
            try write(completed,replace:true)
            await settle{hub.jobs.first==completed}
            desk.tick(local,now:621)
            check(desk.reminders.isEmpty && local.activity().attention==0,"A real completion prevents a later reminder")
            check(hub.resultURL(completed)?.path==result.path,"Result belongs to the attached live feed")
            let hard=folder.appendingPathComponent("second-copy.txt")
            try manager.linkItem(at:result,to:hard)
            check(hub.resultURL(completed)==nil,"Reject multiple links to the same result")
            try manager.removeItem(at:hard)
            try manager.removeItem(at:result)
            try manager.createSymbolicLink(at:result,withDestinationURL:url)
            check(hub.resultURL(completed)==nil,"No result symlinks or incoming commands")
            let moved=folder.appendingPathExtension("previous")
            try manager.moveItem(at:folder,to:moved)
            defer {try? manager.removeItem(at:moved)}
            try manager.createDirectory(at:folder,withIntermediateDirectories:false)
            try Data("Other local file".utf8).write(to:result)
            check(hub.resultURL(completed)==nil,"Refuse replacement of the selected folder before an open")
            local.endPrivateSession()
            check(hub.changes.isEmpty,"Lock revokes short status history")
            hub.stop()
            check(ticket?.isCurrent(key,in:local)==false,"Reminder cannot survive its status feed session")
            try write(make(90,8),replace:true)
            try? await Task.sleep(for:.milliseconds(260))
            check(hub.jobs.isEmpty && hub.folder==nil && hub.changes.isEmpty,"Unlink cancels observers and pending reloads")
        } catch {check(false,"Activity fixture \(error)")}
    }
}

extension BackgroundTests {
    fileprivate static func deadlineLoad(_ check:(Bool,String)->Void) {
        let local=EdgeModel(defaults:nil)
        let day=PlanDay(local.date)
        let days=[day.plus(-60) ?? day,day.plus(-1) ?? day,day,day.plus(1) ?? day]
        let created=local.projects.update {book in
            var list=[WorkProject]()
            for i in 0..<32 {
                var item=WorkProject(title:"Test \(i)")
                for j in 0..<120 {item.add("Task \(i)-\(j)",due:days[j%days.count])}
                list.append(item)
            }
            book.list=list
            book.active=list[0].id
        }
        check(created,"32 fixture projects with 120 dated steps each")
        let begin=CACurrentMediaTime()
        let status=local.activityBadge()
        let index=local.projects.deadlines(on:day)
        check(status=="!1920" && index.count==3840 && !index.hasLabels,"A cold menu update does not allocate 3,840 formatted labels")
        let loaded=CACurrentMediaTime()
        var bytes=0
        for _ in 0..<250 {bytes+=local.activityBadge().utf8.count}
        let hot=CACurrentMediaTime()
        check(bytes==250*5 && !index.hasLabels && index === local.projects.deadlines(on:day),"Repeat menu reads reuse a date index")
        let full=local.activity()
        let expanded=CACurrentMediaTime()
        var count=0
        for _ in 0..<12 {count+=local.activity().status.utf8.count}
        let end=CACurrentMediaTime()
        let coldTime=1000*(loaded-begin),microseconds=1e6*(hot-loaded)/250
        let paint=1000*(expanded-hot),whole=1e6*(end-expanded)/12
        print(String(format:"  Dashboard 3840 deadlines: index %.3f ms; badge/250 avg %.2f us; first full model %.3f ms; full/12 avg %.2f us",
                     coldTime,microseconds,paint,whole))
        check(count==12*5 && full.lines.count==3840 && full.status==status && index.hasLabels,"Count matches full dashboard")
        let russian=index.rows(ru:true)
        let english=index.rows(ru:false)
        check(russian.last?.state=="Завтра" && english.last?.state=="Tomorrow" &&
            russian.map(\.id)==english.map(\.id),"Language change refreshes dates and preserves task order")
        check(local.projects.deadlines(on:days.last ?? day).overdue==2880,"Next local day refreshes all deadlines")
        let old=local.projects.deadlines(on:day)
        local.projects.edit {project in project.steps[0].done=true}
        let updated=local.projects.deadlines(on:day)
        check(old !== updated && updated.count==3839 && local.activityBadge()=="!1919","Project edits invalidate the cached count")
        local.mac.choices.setActivity(.projects,show:false)
        check(local.activityBadge()=="◦0" && local.activity().lines.isEmpty,"Source filter removes all deadlines from the counter")
        local.mac.choices.setActivity(.projects,show:true)
        local.endPrivateSession()
        check(updated !== local.projects.deadlines(on:day),"Session closure drops all rendered deadline labels")
        local.prefs.hideIslandContent=true
        check(local.activityBadge().isEmpty,"The menu badge alone refuses private data")
    }

    fileprivate static func stripTests(_ check:(Bool,String)->Void) {
        guard let screen=NSScreen.screens.first else {check(false,"No screen for edge samples");return}
        let local=EdgeModel(defaults:nil)
        let effects=ScreenDecorations()
        defer {effects.stop()}
        let center=CGPoint(x:screen.frame.midX,y:screen.frame.midY)
        for style in PerimeterStyle.allCases {
            check(NSImage(systemSymbolName:style.symbol,accessibilityDescription:nil) != nil,"Perimeter symbol "+style.rawValue)
            var draft=PerimeterOptions.preset(style)
            draft.follow=true
            draft.pulse=true
            draft.placement = .frame
            local.prefs.design.perimeter=draft
            effects.apply(local,screen:screen)
            let bars=effects.perimeter
            check(bars.windows.count==4 && effects.visiblePanels.count==4 && effects.samplesCursor,
                  "Only four strips, no full pointer layer for "+style.rawValue)
            check(bars.windows.allSatisfy{$0.ignoresMouseEvents && !$0.canBecomeKey && !$0.canBecomeMain && !$0.acceptsMouseMovedEvents},
                  "All edge windows are noninteractive")
            check(bars.windows.allSatisfy{min($0.frame.width,$0.frame.height)<=52 && $0.isVisible},
                  "Bounded native window surface")
            check(bars.testLayers.allSatisfy{($0.surface.sublayers?.count ?? 0)<136},"Vector layer budget")
            bars.follow(center)
            check(bars.testLayers.allSatisfy(\.reacts),"Both axes follow across the selected display")
            bars.follow(CGPoint(x:screen.frame.minX-5,y:screen.frame.minY-25))
            check(!bars.testLayers.contains(where:\.reacts),"Glint hidden off chosen display")
            bars.turn(1,vertical:false,at:center)
            bars.turn(1,vertical:false,at:center)
            check(bars.testLayers.filter{$0.cueCount==1}.map(\.band.edge)==[.right],"A repeated cue replaces its predecessor")
            let previous=bars.windows
            effects.apply(local,screen:screen)
            check(zip(previous,bars.windows).allSatisfy{$0 === $1},"Unchanged edge windows reused")
        }
        for rising in [false,true] {
            var frost=PerimeterOptions.preset(.frost)
            frost.reverse=rising
            let bands=EdgeBand.layout(frost,in:CGRect(x:-100,y:120,width:1120,height:840))
            for band in bands where band.edge.vertical {
                let art=EdgeArtwork(band,style:frost,moving:true)
                let flakes=(art.surface.sublayers ?? []).compactMap{$0 as? CAShapeLayer}
                check(flakes.count>=15 && flakes.allSatisfy{flake in
                    guard let path=flake.animation(forKey:"drift") as? CAKeyframeAnimation,
                          let keys=path.values as? [NSValue],let first=keys.first,let last=keys.last else {return false}
                    return path.duration>4 && ((first.pointValue.y<0 && last.pointValue.y>band.length) == rising)
                        && ((first.pointValue.y>band.length && last.pointValue.y<0) != rising)
                },"Flakes cross \(band.edge) from outside, rising = \(rising)")
                check(flakes.allSatisfy{ ($0.sublayers?.first as? CAShapeLayer)?.path != nil },"Sapphire edge around ice stays independent of background")
                art.stop()
                check(flakes.allSatisfy{($0.animationKeys() ?? []).isEmpty},"Off-screen strips release drift and spin")
                let still=EdgeArtwork(band,style:frost,moving:false)
                still.follow(center)
                still.pulse(direction:1,vertical:true,near:center)
                check((still.surface.sublayers ?? []).allSatisfy{($0.animationKeys() ?? []).isEmpty},"Static preview never animates")
                still.stop()
            }
        }
        let bars=effects.perimeter
        check(local.edgeGauge==nil && bars.testLayers.allSatisfy{$0.visibleProgress==nil},"Meter stays empty without data")
        local.startTimer()
        bars.tick(local)
        check(local.edgeGauge?.fraction==0 && bars.testLayers.allSatisfy{$0.visibleProgress==0},
              "Countdown supplies actual edge progress")
        let oldEdges=local.prefs.design.perimeter
        local.prefs.silenceMotion=false
        local.tryActivityOnEdge(.focus)
        check(local.tryOn != nil && local.prefs.design.perimeter.source == .pinned && local.edgeGauge?.fraction==0 &&
              local.background.order==nil,"Previewing a measured task does not overwrite the pin")
        local.endTrial(keep:false)
        check(local.background.previewOnEdge==nil && local.background.order==nil &&
              local.prefs.design.perimeter==oldEdges,"Return to prior edge settings after a cancelled preview")
        local.ai.showingExample=true
        local.tryActivityOnEdge(.focus)
        check(local.tryOn==nil,"Demo cannot affect the real edge display")
        local.ai.showingExample=false
        local.tryActivityOnEdge(.focus)
        local.endTrial(keep:true)
        check(local.background.order == .focus && local.background.previewOnEdge==nil &&
              local.edgeGauge?.fraction==0,"Keeping a preview pins that real activity in this session only")
        local.pinActivity(.focus)
        check(local.edgeGauge==nil,"No silent fallback when a pinned source disappears")
        for source in ProgressSource.allCases {
            local.prefs.design.perimeter.source=source
            check((local.edgeGauge != nil)==(source == .timer || source == .automatic),"Explicit source "+source.rawValue)
        }
        local.prefs.design.perimeter=oldEdges
        local.prefs.hideIslandContent=true
        bars.tick(local)
        check(local.edgeGauge==nil && bars.testLayers.allSatisfy{$0.visibleProgress==nil},"Private display drops the gauge")
        local.prefs.hideIslandContent=false
        local.resetTimer(mode:.stopwatch)
        local.startTimer()
        check(local.edgeGauge==nil,"Stopwatch is not a percentage")
        local.resetTimer()
        local.prefs.design.perimeter=PerimeterOptions.preset(.frost)
        local.prefs.design.perimeter.follow=false
        local.prefs.design.perimeter.safeArea=false
        local.prefs.design.perimeter.behind=true
        local.prefs.acrossFullScreen=true
        effects.apply(local,screen:screen)
        check(!effects.samplesCursor && !bars.windows.isEmpty && bars.windows.allSatisfy{!$0.isFloatingPanel && !$0.collectionBehavior.contains(.fullScreenAuxiliary)},
              "Desktop-only mode avoids cursor sampling and full-screen overlays")
        for reason in 0..<6 {
            let previous=bars.windows
            switch reason {
            case 0:local.prefs.reduceMotion=true
            case 1:local.systemReduced=true
            case 2:local.lowPower=true
            case 3:local.suspended=true
            case 4:local.paused=true
            default:local.readThermal(.serious)
            }
            effects.apply(local,screen:screen)
            check(!previous.isEmpty && previous.allSatisfy{!$0.isVisible && $0.contentView==nil} && effects.visiblePanels.isEmpty && !effects.samplesCursor,
                  "Stop and release on power, motion, thermal or privacy gate \(reason)")
            local.prefs.reduceMotion=false;local.systemReduced=false;local.lowPower=false;local.suspended=false
            local.paused=false;local.readThermal(.nominal)
            effects.apply(local,screen:screen)
        }
        local.prefs.design.perimeter=PerimeterOptions()
        local.selectPerimeter(.frost)
        check(!local.prefs.design.perimeter.enabled && local.prefs.design.perimeter.placement == .frame,
              "Selecting a seasonal look never enables it unasked")
        local.prefs.design.perimeter.follow=false
        local.selectPerimeter(.aurora)
        check(!local.prefs.design.perimeter.follow,"Switches respect tracking opt-out")
        let current=local.prefs
        local.tryScene(edges:PerimeterOptions.preset(.garland))
        check(local.tryOn != nil && local.prefs.design.perimeter.enabled && local.prefs.pointer==current.pointer &&
              local.prefs.weather==current.weather && local.prefs.desktop==current.desktop,"20 s edge trial is isolated")
        local.endTrial(keep:false)
        check(local.prefs==current,"Rollback restores the exact edge preference")
        effects.apply(local,screen:screen)
        check(effects.visiblePanels.isEmpty && !effects.samplesCursor,"No overlays, timers or pointer polling after edge trial")
        local.prefs.design.perimeter.pulse=false
        local.prefs.design.perimeter.behind=true
        local.prefs.design.perimeter.reverse=true
        let config=local.prefs
        let actions=local.results("снежинки по краям")
        actions.first?.run()
        check(actions.first?.symbol=="snowflake" && local.page == .edges && local.tryOn != nil &&
              local.prefs.design.perimeter.style == .frost && local.prefs.design.perimeter.placement == .frame &&
              !local.prefs.design.perimeter.follow && !local.prefs.design.perimeter.pulse &&
              local.prefs.design.perimeter.behind && local.prefs.design.perimeter.reverse,
              "Search starts only a temporary frame and retains the pointer opt-out and placement permissions")
        local.results("гирлянда").first?.run()
        check(local.prefs.design.perimeter.style == .frost,"A second search cannot silently replace an active preview")
        local.endTrial(keep:false)
        check(local.prefs==config,"Quick preview rolls back exactly")
        local.prefs.reduceMotion=true
        local.results("garland").first?.run()
        check(local.page == .edges && local.tryOn==nil && local.prefs.design.perimeter==config.design.perimeter,
              "Reduced motion permits navigation without starting holiday effects")
        check(local.results("USK Cloud").first?.name==local.title(.ai) && local.results("AI Center").first?.name==local.title(.ai)
              && local.results(local.title(.ai)).filter{$0.name==local.title(.ai)}.count==1,
              "Legacy and spoken names resolve to one task center")
    }
}

extension BackgroundTests {
    private static func revisit(_ check:(Bool,String)->Void) {
        let local=EdgeModel(defaults:nil)
        let desk=local.background
        let date=PlanDay(local.date)
        let today=(0..<9).map { WorkStep(title:"Check \($0)",due:$0==1 ? date.plus(-1):date) }
        local.projects.edit{$0.steps=today}
        let ids=today.map{ActivityRoute.step(local.project.id,$0.id)}
        var fired=0
        desk.presentReminder={fired+=1}
        for minutes in [-4,0,1,7,90,120,Int.max] {
            desk.schedule(ids[0],minutes:minutes,model:local,now:100)
        }
        desk.schedule(.application(UUID()),minutes:5,model:local,now:100)
        desk.schedule(.file(UUID()),minutes:5,model:local,now:100)
        desk.schedule(.job("gone"),minutes:5,model:local,now:100)
        desk.schedule(.convert,minutes:5,model:local,now:100)
        desk.schedule(ids[0],minutes:5,model:local,now:.infinity)
        check(desk.reminders.isEmpty,"No reminders for unsupported time or a missing or unidentifiable task")
        for (i,key) in ids.enumerated() {
            desk.schedule(key,minutes:TaskRevisit.intervals[i%4],model:local,now:100)
        }
        check(desk.reminders.count==8 && desk.reminders[ids[8]]==nil && desk.observing,
              "Eight local follow-ups at most, with no silent eviction")
        desk.schedule(ids[1],minutes:5,model:local,now:100)
        check(desk.reminders[ids[1]]?.deadline==400 && desk.reminders.count==8,"Reschedule in place at capacity")
        desk.tick(local,now:399.999)
        check(fired==0 && local.activity().attention==1 && local.activity().lines.filter{$0.reminder != nil}.count==8,
              "No early or fabricated deadline alert")
        desk.tick(local,now:400)
        check(fired==1 && local.activity().attention==3 && local.activity().lines.filter{$0.reminder?.due==true}.count==3,
              "Coalesce three simultaneous reminders without double counting an overdue step")
        check(local.activityBadge()=="!3" && local.activityBadge()==local.activity().status,
              "Task count matches the full model when follow-ups are due")
        desk.tick(local,now:405)
        check(fired==1,"One mini panel presentation, not a notification every second")
        local.completeActivity(ids[0])
        check(desk.reminders[ids[0]]==nil && local.activityBadge()=="!2","Completed project step invalidates its reminder")
        desk.cancel(ids[4])
        check(local.activityBadge()=="!1" && desk.reminders.count==6,"Dismiss a reminder without removing a task")
        desk.tick(local,now:20)
        check(desk.reminders.isEmpty,"Discard timers after a clock rollback")
        desk.schedule(ids[2],minutes:5,model:local,now:500)
        local.paused=true
        desk.tick(local,now:800)
        check(fired==1 && desk.reminders[ids[2]]?.due==false,"A paused panel stays hidden")
        local.paused=false
        desk.tick(local,now:815)
        check(fired==2 && desk.reminders[ids[2]]?.due==true,"One pending reminder on a short return")
        desk.tick(local,now:1700)
        check(desk.reminders.isEmpty,"Clear highlighted follow-ups after fifteen minutes")
        desk.schedule(ids[2],minutes:5,model:local,now:1800)
        local.mac.choices.setActivity(.projects,show:false)
        desk.tick(local,now:2100)
        desk.tick(local,now:2400)
        check(desk.reminders.isEmpty && fired==2,"A hidden source never pops a new window; short grace period")
        local.mac.choices.setActivity(.projects,show:true)
        desk.schedule(ids[3],minutes:15,model:local,now:2410)
        local.prefs.hideIslandContent=true
        check(desk.reminders.isEmpty && !desk.observing,"Privacy purges timed reminders")
        local.prefs.hideIslandContent=false
        desk.schedule(ids[3],minutes:30,model:local,now:2500)
        local.endPrivateSession()
        desk.tick(local,now:4300)
        check(desk.reminders.isEmpty && fired==2,"Lock cancels old follow-ups")
    }
}
