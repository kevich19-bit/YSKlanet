import AppKit
import CoreText
import Metal
import Foundation

@MainActor
enum StudioTests {
    static func run(_ check:(Bool,String)->Void) async {
        await checkOrbit(check)
        let local=EdgeModel(defaults:nil)
        check(local.mac.page == .catalog && !local.mac.mirror.active && local.mac.mirror.preview==nil,
              "Camera is off on launch without a request or capture session")
        check(!local.mac.cleaning.active && local.mac.hotkeys.count==0,"No shield or registered Hyper bindings on launch")
        check(!local.mac.choices.threeTap && local.mac.choices.debounce==0,"Keyboard and touch filters are opt-in")
        check(MirrorSession.maximum==120 && HyperLinks.digits.count==8,"Camera timeout and global shortcut bound")
        check(Set(HyperLinks.digits).count==8,"Unique Carbon digit codes")
        check(Set(ShortcutChord.allCases.map(\.flags)).count==4,"Distinct hotkey families")
        check(local.mac.sideTap == .none && local.mac.rejectedRepeats==0,"Local repeat count and side modifier are ephemeral")
        check(Set(SideKey.allCases.map(\.flag.rawValue)).count==4 && SideKey.allCases.map(\.rawValue)==[61,60,54,62],
              "Right-side keys are unique and exclude Caps Lock")
        var pick=MacChoices()
        pick.bounceZone=BounceGroup.custom.rawValue
        pick.bounceKeys=[50,UInt16.max,50,53,0,36,111,51,48,1]
        var chosen=MacChoices.decode(try? JSONEncoder().encode(pick))
        check(chosen.selectedKeys==[0,1,50,51] && chosen.group == .custom,"Only manually selected printable or delete keys")
        chosen.toggleKey(53)
        chosen.toggleKey(0)
        check(chosen.selectedKeys==[1,50,51],"Reject Escape and remove the selected key")
        for code in UInt16(0)...127 {if !chosen.selectedKeys.contains(code) {chosen.toggleKey(code)}}
        check(chosen.selectedKeys.count==8 && Set(chosen.selectedKeys).count==8,"At most eight selected key positions")
        local.mac.sideTap = .mini
        local.mac.sideFavorites=true
        local.mac.sideKey = .control
        local.mac.suspend()
        check(!local.mac.sideFavorites && local.mac.sideTap == .none && local.mac.sideKey == .option,
              "Optional side shortcuts clear on private session boundaries")
        var cyclic=true
        for subset in 0..<(1<<ActivityPhase.allCases.count) {
            let available=ActivityPhase.allCases.enumerated().compactMap{(subset & (1<<$0.offset)) != 0 ? $0.element:nil}
            let actual:[ActivityPhase?]=[nil]+available.map{Optional($0)}
            for (i,key) in actual.enumerated() {
                cyclic = cyclic && ActivityPhase.next(after:key,in:available,direction:1)==actual[(i+1)%actual.count]
                cyclic = cyclic && ActivityPhase.next(after:key,in:available,direction:-1)==actual[(i+actual.count-1)%actual.count]
            }
        }
        check(cyclic,"The globe cycles only visible task filters in all 128 combinations, in both directions")
        let small=CGRect(x:-1280,y:600,width:1280,height:768)
        let primary=CGRect(x:0,y:0,width:1920,height:1080)
        let above=CGRect(x:-100,y:1080,width:2560,height:1440)
        check(CleanSession.targets(primary:primary,others:[small,above],all:false)==[primary],"Single display by default")
        check(CleanSession.targets(primary:primary,others:[small,above,small,.null,primary,.zero],all:true)==[primary,small,above],
              "Distinct valid frames and negative coordinates")
        check(CleanSession.targets(primary:.zero,others:[above],all:true).isEmpty,"No shield without a key screen")
        for seconds in CleanSession.durations {
            check(CleanSession.remaining(.seconds(seconds+1),limit:seconds)==seconds,"Cap shield countdown")
            check(CleanSession.remaining(.milliseconds(20),limit:seconds)==1,"Visible last second")
            check(CleanSession.remaining(.milliseconds(-1),limit:seconds)==0,"Exit immediately after deadline")
        }
        check(CleanSession.remaining(.seconds(9999),limit:9999)==0,"Reject unbounded shield")
        var earlier=MacChoices()
        earlier.bounceZone="unknown"
        let safe=MacChoices.decode(try? JSONEncoder().encode(earlier))
        check(safe.bounceZone==nil && safe.group == .printable,"Reject unknown keyboard filter")
        let shortcuts=[local.work.keys,local.work.inputKey,local.work.frameKey]
        check(shortcuts.allSatisfy{!$0.registered} && Set(shortcuts.map{$0.purpose.rawValue}).count==3,
              "Window picker, switcher and mute shortcuts separate and opt-in")
        check(Set(shortcuts.map{"\($0.purpose.flags)-\($0.purpose.key)"}).count==3,"No duplicate symbolic shortcut")
        check(local.readyForSnapshot,"System picker permitted on idle explicit shortcut")
        local.prefs.hideIslandContent=true
        check(!local.readyForSnapshot,"No picker while presenting privately")
        local.prefs.hideIslandContent=false
        local.suspended=true
        check(!local.readyForSnapshot,"No picker during suspension")
        local.suspended=false
        local.mac.hotkeys.enable(9){_ in preconditionFailure("Invalid registration must not fire")}
        check(local.mac.hotkeys.count==0 && local.mac.hotkeys.failedIndex != nil,"Reject nine bindings before registration")
        local.mac.hotkeys.disable()
        for block in [false,true] {
            for fail in [false,true] {
                for ask in [false,true] {
                    for busy in [false,true] {
                        let outcome=ExitDecision.plan(writing:block,failedSave:fail,confirm:ask,active:busy)
                        let expected:ExitDecision=block ? .waitForFile:(fail ? .unsavedProject:(ask && busy ? .confirmActivity:.ready))
                        check(outcome==expected,"Exit decision order · file write, save error, user preference and work")
                        check(ExitDecision.askBeforeClose(enabled:ask,recording:block,preview:fail,camera:busy)==(ask && (block || fail || busy)),
                            "Capture or camera prompts on window close only when enabled")
                    }
                }
            }
        }
        check(local.exitPlan == .ready && !local.warnBeforeClose,"Idle user may close immediately")
        let generation=local.fileSession
        local.savingExports=1
        check(local.exitPlan == .waitForFile,"Pending local export blocks exit even before its task starts")
        local.savingExports=0
        local.endPrivateSession()
        check(local.fileSession != generation,"An old save panel cannot write after a lock")
        local.work.clips.replace("Session draft")
        check(local.exitPlan == .confirmActivity,"Ask before dropping drafts")
        local.work.clips.clear()
        var corrupt=MacChoices()
        corrupt.pinned=Array(repeating:"input",count:14)+["not-in-catalog","mirror"]
        corrupt.cleanSeconds=86_400;corrupt.debounce=700;corrupt.tab="../feed"
        let normalized=MacChoices.decode(try? JSONEncoder().encode(corrupt))
        check(normalized.cleanSeconds==30 && normalized.debounce==0 && normalized.pinned==["input","mirror"],
              "Clamp control values and deduplicate favorite identifiers")
        check(MacChoices.decode(Data(repeating:1,count:9000))==MacChoices(),"Reject oversized preferences")
        check(normalized.tab=="overview" && normalized.compact,"Unknown quick page returns to Home")
        for page in QuickPage.allCases {
            check(NSImage(systemSymbolName:page.icon,accessibilityDescription:nil) != nil,"Quick page symbol \(page.id)")
            check(page.advance(1).advance(-1)==page && page.advance(QuickPage.allCases.count)==page,"Panel navigation \(page.id)")
            local.mac.quickPage=page
            check(!local.mac.showingStats && !local.mac.showingSound,"No menu polling while closed \(page.id)")
            local.mac.quickVisible=true
            check(local.mac.showingStats==(page == .health || page == .overview) && local.mac.showingSound==(page == .sound || page == .overview),"Polling limited to current panel \(page.id)")
            local.mac.quickVisible=false
        }
        check(QuickPage.size(for:1080).height==614 && QuickPage.size(for:630).height==560 && QuickPage.size(for:.nan).height==372,"Popover adapts to height")
        check(EdgeController.usesMenu(compact:true,type:.rightMouseUp,flags:[]) && EdgeController.usesMenu(compact:true,type:.leftMouseUp,flags:.control)
            && EdgeController.usesMenu(compact:false,type:.leftMouseUp,flags:[]) && !EdgeController.usesMenu(compact:true,type:.leftMouseUp,flags:[]),"Retain secondary, control-click and traditional menu access")
        check(StationLink.matches("UTM история")==[.files] && StationLink.matches("network GPU").contains(.monitor),"Bilingual quick search")
        check(StationLink.matches("volume",among:[.style,.display]).isEmpty,"Restrict search to pinned group")
        let panel=Compact(model:local,size:QuickPage.size(for:900),close:{})
        check(!panel.concealed && panel.canNavigate,"Compact panel available")
        local.prefs.hideIslandContent=true
        check(panel.concealed,"Compact project and activity details follow island privacy")
        local.prefs.hideIslandContent=false
        local.suspended=true
        check(panel.concealed && !panel.canNavigate,"Session suspension blocks navigation")
        local.suspended=false
        check(StatusReadout.select(["timer","timer","no","cpu","memory"]) == [.timer,.cpu],"Ignore invalid, excessive and duplicate menu fields")
        check(StatusReadout.speed(256)=="256B" && StatusReadout.speed(1e14)==">999G" && StatusReadout.speed(.nan)=="—","Bound rate labels")
        check(StatusReadout.title(local).isEmpty && !local.mac.needsDevice && !local.mac.needsMeter,"No extra menu bar samples by default")
        local.mac.toggleReadout(.timer);local.mac.toggleReadout(.upload);local.mac.toggleReadout(.storage)
        check(local.mac.readouts==[.timer,.upload] && local.mac.needsDevice && local.mac.needsMeter,"Limit readings to two")
        local.prefs.metrics=false
        check(StatusReadout.title(local).isEmpty,"An idle countdown stays out of the menu bar")
        local.startTimer()
        check(StatusReadout.title(local)==local.text,"Disabling measurements still allows an active timer")
        local.resetTimer()
        local.suspended=true
        check(StatusReadout.title(local).isEmpty,"Suppress menu fields during suspension")
        local.suspended=false;local.prefs.metrics=true
        local.mac.toggleReadout(.upload);local.mac.toggleReadout(.timer)
        let suite="studio.ysk.controlsmigration."+UUID().uuidString
        if let defaults=UserDefaults(suiteName:suite) {
            defer {defaults.removePersistentDomain(forName:suite)}
            var old=Preferences()
            old.selected = .rosette;old.focusMinutes=47;old.gestures[.middleButton] = .switchApps
            let bytes=try? JSONEncoder().encode(old)
            defaults.set(bytes,forKey:EdgeModel.v4Key)
            let restored=EdgeModel(defaults:defaults)
            check(restored.prefs==old && restored.timer.phase == .ready,"4.x preferences migrate into 5.0 without automatic timing")
            restored.prefs.focusMinutes=38;restored.mac.choices.skin = .factory
            restored.mac.setFavorites([.media,.input,.mirror,.media])
            let again=EdgeModel(defaults:defaults)
            check(again.mac.favorites == [.media,.input,.mirror] && again.mac.skin == .factory,
                  "Skin and repeated favorite persist in v5")
            check(defaults.data(forKey:EdgeModel.v4Key)==bytes && again.prefs.focusMinutes==38,
                  "The v4 preference payload remains untouched")
            again.resetTimer(25)
            again.startTimer()
            let interrupted=EdgeModel(defaults:defaults)
            check(interrupted.timer.phase == .paused && !interrupted.isAwake && interrupted.activeTimerProject==nil,
                  "Reopen active countdown only as paused, never restore sleep assertions or project assignment")
            interrupted.startTimer();interrupted.startTimer()
            check(defaults.data(forKey:EdgeModel.restoreKey) != nil,"Pause updates checkpoint")
            interrupted.rememberTimer=false
            check(defaults.data(forKey:EdgeModel.restoreKey)==nil && !EdgeModel(defaults:defaults).rememberTimer,"Opting out also erases recovery state")
            interrupted.rememberTimer=true;interrupted.resetTimer()
            check(defaults.data(forKey:EdgeModel.restoreKey)==nil && EdgeModel(defaults:defaults).timer.phase == .ready,"Reset erases the countdown")
            defaults.set(Data([0]),forKey:EdgeModel.restoreKey)
            check(EdgeModel(defaults:defaults).timer.phase == .ready && defaults.data(forKey:EdgeModel.restoreKey)==nil,"Corrupt timer state discarded")
        } else {check(false,"Could not create an isolated test suite")}
        for section in MacPane.allCases {
            check(NSImage(systemSymbolName:section.icon,accessibilityDescription:nil) != nil,"Mac tab icon \(section.id)")
            check(!section.name(true).isEmpty && !section.name(false).isEmpty && !section.keywords.isEmpty,
                  "Mac tab titles and search \(section.id)")
        }
        for item in StationLink.allCases {
            check(NSImage(systemSymbolName:item.symbol,accessibilityDescription:nil) != nil,"Station icon \(item.id)")
            check(!item.title(true).isEmpty && !item.detail(false).isEmpty && !item.disclosure(true).isEmpty,
                  "Station descriptions \(item.id)")
            let handlers=[item.tool != nil,item.pane != nil,item.section != nil,
                [.arrange,.assistant,.color,.shelf,.note,.orbit,.agenda,.batch,.clipboard,.move,.transit,
                 .resume,.library,.editors,.profiles,.cover,.identity,.welcome,.signals].contains(item)].filter{$0}
            check(handlers.count==1,"Exactly one route \(item.id)")
        }
        for starter in StarterSet.allCases {
            local.mac.setFavorites(starter.links)
            check(local.mac.favorites==starter.links && starter.links.count<=8,"Preset \(starter.id) has at most eight unique favorites")
        }
        local.mac.setFavorites(StationLink.allCases)
        check(local.mac.favorites.count==8,"Favorites cap")
        let prior=local.mac.favorites
        local.mac.shift(prior[0],-1)
        check(local.mac.favorites==prior,"Out of bounds reorder blocked")
        local.mac.shift(prior[0],1)
        check(local.mac.favorites[0]==prior[1],"Move a favorite")
        local.mac.pin(prior[0])
        check(local.mac.favorites.count==7,"Unpin a favorite")
        let global=local.mac.favorites
        let first=local.project.id
        local.mac.projectSet(true)
        local.mac.setFavorites([.batch,.agenda,.clipboard,.move,.batch])
        check(local.mac.hasProjectSet && local.mac.favorites==[.batch,.agenda,.clipboard,.move],"Save a unique tool set for this project")
        local.editProjects{$0.create("Another",color:.teal)}
        check(!local.mac.hasProjectSet && local.mac.favorites==global,"New project inherits the unmodified global set")
        local.selectProject(first)
        check(local.mac.hasProjectSet && local.mac.favorites==[.batch,.agenda,.clipboard,.move],"Restore project tools on switch")
        local.mac.projectSet(false)
        check(local.mac.favorites==global && local.project.favoriteTools==nil,"Opt out of a project override")
        for family in PlanetType.allCases {
            check(family.face(14,weight:650) != nil,"Bundled main-app font \(family)")
        }
        for skin in StudioSkin.allCases {
            let v=skin.contrastSwatches
            func lum(_ n:Int)->Double {
                func f(_ value:Int)->Double {
                    let k=Double(value & 255)/255.0
                    return k<0.04045 ? k/12.92:pow((k+0.055)/1.055,2.4)
                }
                return 0.2126*f(n>>16)+0.7152*f(n>>8)+0.0722*f(n)
            }
            for (fg,bg) in [(v[3],v[2]),(v[4],v[2]),(v[4],v[1]),(v[3],0x0B1018)] {
                let ratio=(lum(fg)+0.05)/(lum(bg)+0.05)
                check(ratio>=4.5,"Theme \(skin.id) contrast \(String(format:"%.2f",ratio)):1")
            }
        }
        local.mac.choices.skin = .factory
        local.mac.choices.threeTap=true
        local.mac.page = .apps
        local.reset()
        check(local.mac.choices==MacChoices() && local.mac.page == .catalog,"Restore Mac settings and page with reset")
        let feed=PulseFeed()
        for i in 0..<38 {feed.emit(.movie,"Event \(i)",at:Double(i))}
        check(feed.count==30 && feed.rows.last?.message=="Event 8","Bounded event list")
        feed.emit(.movie,"Event 37",at:37.5)
        check(feed.rows[1].message=="Event 36","Collapse repeated event")
        feed.emit(.focus,String(repeating:"x",count:410)+"\n",at:40)
        check(feed.rows.first?.message.count==320,"Bound event message length")
        feed.expire(940)
        check(feed.count==0,"Expire at 15 minutes")
        check(Pulse.sanitize(" A\n\u{202e}Б\t")=="A Б","Disallow formatting controls in imported messages")
        for i in 0..<7 {
            feed.emit(.notice,"Private \(i)",at:Double(i)+17)
            if let item=feed.rows.first {feed.pin(item)}
        }
        check(feed.pinned.count==5 && feed.ordered.first?.message=="Private 4","Cap pinned items and keep their order")
        check(feed.ordered.allSatisfy{!$0.compact(true).contains("Private")},"Imported text hidden from compact widgets")
        let clip=feed.rows[0]
        let previous=feed.rows[1]
        check(!PulseFeed.mayCopy([clip,previous]) && PulseFeed.mayCopy([clip]) && !PulseFeed.mayCopy([]),
              "No bulk clipboard export of personal items")
        feed.reveal(clip,at:23)
        check(clip.displayed(revealing:feed.revealing,ru:true)==clip.message &&
              previous.displayed(revealing:feed.revealing,ru:false)==previous.compact(false),"Reveal one clip only")
        feed.expire(42.999)
        check(feed.revealing==clip.id,"Reveal lasts less than twenty full seconds")
        feed.expire(43)
        check(feed.revealing==nil && clip.displayed(revealing:nil,ru:true)==clip.compact(true),"Re-hide on deadline")
        feed.reveal(previous,at:44)
        feed.reveal(clip,at:45)
        feed.expire(44)
        check(feed.revealing==nil,"Re-hide on clock anomaly")
        for i in 1...35 {feed.emit(.project,String(i),at:Double(i)+46)}
        check(feed.count==30 && feed.pinned.count==5,"Evict oldest non-pinned item")
        feed.expire(923)
        check(feed.pinned.isEmpty && feed.rows.allSatisfy{$0.source == .project},"Pins never extend expiry")
        feed.draft.edit("номер 456 и ٣٤ и ２１, 98-76")
        feed.draft.hideDigits()
        check(feed.draft.text=="номер • и • и •, •-•","Redact decimal digit groups without preserving their length")
        feed.draft.update(String(repeating:"Q",count:321))
        check(feed.draft.shortened && feed.draft.text.count==320,"Warn when a long draft is shortened")
        feed.draft.clear()
        feed.draft.update("late keystroke")
        check(!feed.draft.shortened && feed.draft.text.isEmpty,"Prevent resurrection after a late binding update")
        feed.draft.edit("confidential")
        feed.clear()
        check(feed.draft.text.isEmpty && !feed.draft.editing && feed.count==0,"Erase drafts with feed")
        let scratch=NSPasteboard.withUniqueName()
        check(EdgeModel.placePrivateCopy("a public fixture",on:scratch),"Place isolated host-only item")
        check(scratch.string(forType:.string)=="a public fixture" && !ClipDesk.canRead(scratch.types ?? []),"Prevent reimport of concealed clipboard items")
        scratch.releaseGlobally()
        check(!NoticeClip.dimensions(.max,.max) && !NoticeClip.dimensions(380,540)
              && !NoticeClip.dimensions(2800,1400) && NoticeClip.dimensions(1180,340),"Limit notification crop before decoding")
        local.prefs.hideIslandContent=false
        local.post(.device,"Test")
        check(local.mac.feed.count==1,"Receive own messages")
        local.prefs.hideIslandContent=true
        local.post(.device,"Should stay hidden")
        check(local.mac.feed.count==0,"Privacy mode clears and blocks event collection")
        local.mac.suspend()
        check(local.mac.feed.rows.isEmpty && !local.mac.mirror.active && local.mac.hotkeys.count==0,
              "Sleep revokes sessions")
        check(LightTests.run(software:true),"EDR review with software Core Image")
        check(LightTests.run(software:false),"EDR review with preferred Core Image rendering")
        check(EDRStudy.clamp(9,potential:1.55)==1.55 && EDRStudy.clamp(4,potential:7)==2,"Limit EDR to display and 2x")
        check(EDRStudy.clamp(.nan,potential:4)==1 && EDRStudy.clamp(2,potential:.infinity)==1,"Reject invalid EDR values")
        let fit=EDRStudy.fit(CGRect(x:0,y:0,width:400,height:200),in:CGRect(x:0,y:0,width:300,height:300))
        check(fit==CGRect(x:0,y:75,width:300,height:150),"Aspect-fit data preview")
        check(EDRStudy.fit(.zero,in:fit) == .zero,"Reject empty source")
        check(EDRStudy.fit(.infinite,in:fit) == .zero && EDRStudy.fit(fit,in:.infinite) == .zero,"Reject infinite extents")
        check(EDRStudy.fit(.null,in:fit) == .zero && EDRStudy.fit(fit,in:.null) == .zero,"Reject null extents")
        check(EDRStudy.safeGain(2,potential:1.75,current:1.18)==1.18,"Follow current panel headroom")
        check(EDRStudy.safeGain(2,potential:1.75,current:.nan)==1,"No imaginary headroom")
        check(LightView.full.divider(0.5)==0 && LightView.original.divider(0.3)==1,"No divider in single-view modes")
        check(LightView.split.divider(.nan)==0.5 && LightView.split.divider(6)==0.94,"Clamp comparison line")
        for thermal:ProcessInfo.ThermalState in [.nominal,.fair,.serious,.critical] {
            for low in [false,true] {
                for headroom:Double in [1.01,2,1,-1,.nan,.infinity] {
                    check(EDRStudy.permitted(level:thermal,low:low,potential:headroom)==(!low && [1.01,2].contains(headroom) && [.nominal,.fair].contains(thermal)),"EDR thermal and power gates")
                }
            }
        }
        healthCases(check)
        await fileCases(check)
        await softwareCases(check)
    }

    private static func healthCases(_ check:(Bool,String)->Void) {
        let local=EdgeModel(defaults:nil)
        local.prefs.hideIslandContent=false
        let motion=local.motion
        local.readThermal(.fair)
        check(!local.thermalLimit && local.motion==motion,"Fair pressure preserves the user’s motion settings")
        local.readThermal(.serious)
        local.readThermal(.critical)
        check(local.thermalLimit && !local.motion && local.mac.feed.count==1,"Throttle automatically, report once")
        local.readThermal(.nominal)
        check(!local.thermalLimit && local.motion==motion && local.mac.feed.count==2,"Restore original settings after thermal event")
        let instant=ContinuousClock.now
        check(!local.earlyThermalPause && local.results("rpm").contains{$0.symbol=="fan"},"Cooling is findable without enabling telemetry")
        local.preferEarlyPause(true,at:instant)
        local.readThermal(.fair,at:instant)
        check(local.thermalLimit && !local.motion && local.heatPolicy.resumeAt==nil,"Opt into pausing local effects at fair pressure")
        local.readThermal(.nominal,at:instant)
        for seconds in 0..<30 {
            local.readThermal(.nominal,at:instant.advanced(by:.seconds(seconds)))
            check(local.thermalLimit && !local.motion && local.heatPolicy.resumeAt==instant.advanced(by:.seconds(30)),
                  "Repeated nominal observations do not skip or extend the recovery period")
        }
        local.readThermal(.fair,at:instant.advanced(by:.seconds(29)))
        local.readThermal(.nominal,at:instant.advanced(by:.seconds(30)))
        local.readThermal(.nominal,at:instant.advanced(by:.seconds(59)))
        check(local.thermalLimit && local.mac.feed.count==3,"A new fair event restarts the delay without repeating the alert")
        local.readThermal(.nominal,at:instant.advanced(by:.seconds(60)))
        check(!local.thermalLimit && local.motion==motion && local.mac.feed.count==4,"Restore only after 30 stable seconds")
        for state:ProcessInfo.ThermalState in [.serious,.critical] {
            local.preferEarlyPause(true)
            local.readThermal(state)
            local.preferEarlyPause(false)
            check(local.thermalLimit && !local.animating,"No preference can override high-pressure gating")
        }
        local.readThermal(.nominal)
        local.preferEarlyPause(true)
        local.readThermal(.fair)
        local.readThermal(.nominal)
        local.preferEarlyPause(false)
        check(local.heatPolicy.resumeAt==nil && local.motion==motion,"Disable only the optional early pause")
        let pages=MemoryPages(active:8,wired:2,compressed:5,pageSize:4096,total:122880)
        check(pages?.share==50 && pages?.wired==8192 && pages?.compressed==20480,"Separate active, wired and compressed VM pages")
        check(MemoryPages(active:0,wired:0,compressed:0,pageSize:0,total:1)==nil &&
              MemoryPages(active:0,wired:0,compressed:0,pageSize:1,total:0)==nil,"Invalid page counters and missing capacity")
        let extreme=MemoryPages(active:.max,wired:.max,compressed:.max,pageSize:65536,total:600)
        check(extreme?.share==100,"Clamp unlikely memory deltas without integer overflow")
        let start=ContinuousClock.now
        let economy=local.economy
        check(!economy.observing && economy.signal==nil && !economy.quiet,"Unknown initial pressure, no quiet mode by default")
        economy.begin(-1);economy.begin(24)
        check(!economy.quiet,"Reject unlisted durations")
        for minutes in Economy.periods {
            economy.begin(minutes,now:start)
            check(economy.quiet && !local.motion && economy.remaining(at:start)==minutes,"Start time-limited quiet session")
            economy.tick(start.advanced(by:.seconds(minutes*60-1)))
            check(economy.quiet && economy.remaining(at:start.advanced(by:.seconds(minutes*60-1)))==1,"No early quiet session expiry")
            economy.tick(start.advanced(by:.seconds(minutes*60)))
            check(!economy.quiet && local.motion==motion,"Quiet session restores existing preferences at deadline")
        }
        economy.receive(.warning)
        check(economy.signal == .warning && !local.reducedLoad,"Pressure warning alone does not interrupt work")
        economy.receive([.normal,.critical])
        check(economy.signal == .critical && !local.motion,"Critical event takes precedence")
        economy.begin(30)
        economy.receive(.normal)
        check(local.reducedLoad,"Keep manual quiet mode after pressure recovered")
        economy.observe(true)
        check(economy.observing,"Pressure stream enabled when requested")
        local.endPrivateSession()
        check(economy.signal==nil && !economy.observing && !economy.quiet && local.motion==motion,"End pressure stream and quiet override on lock")
        local.suspended=true
        local.pauseVisuals(60)
        check(!economy.quiet,"Cannot start a quiet session during suspension")
        local.suspended=false
        check(MeterReading.estimate(90)==90 && MeterReading.estimate(-1)==nil && MeterReading.estimate(3000)==nil,"Validate time estimate")
        var counters=HardwareInfo.Graphics()
        counters.include(["Device Utilization %":24,"Renderer Utilization %":13,"Tiler Utilization %":-1])
        counters.include(["Device Utilization %":400,"Renderer Utilization %":Double.nan,"Tiler Utilization %":6])
        check(counters.load==24 && counters.rendering==13 && counters.tiling==6,"Ignore invalid GPU counters")
        var session=SessionLinks()
        let old=LinkTotals(interfaces:["en0":.init(received:10,sent:80),"en1":.init(received:20,sent:60)])
        let next=LinkTotals(interfaces:["en0":.init(received:30,sent:90),"en1":.init(received:40,sent:60)])
        session.append(next,prior:old,interval:2)
        check(session.rows.count==2 && session.down==40 && session.up==10 && session.peak==25,"Per-link deltas and session totals")
        session.append(old,prior:next,interval:1)
        session.append(next,prior:old,interval:60)
        session.append(next,prior:old,interval:.nan)
        check(session.rows.isEmpty && session.down==40 && session.seconds==2,"Ignore wraps, missing activity and invalid intervals")
    }
    private static func fileCases(_ check:(Bool,String)->Void) async {
        let manager=FileManager.default
        let root=manager.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("PlanetQA-"+UUID().uuidString,isDirectory:true)
        do {
            try manager.createDirectory(at:root,withIntermediateDirectories:false)
            defer {try? manager.removeItem(at:root)}
            check(FolderIdentity(root)?.canClean==true,"Owned temporary subdirectory is eligible")
            for name in ["Library","libRary","Applications",".config","Some.app","Other.BUNDLE"] {
                let excluded=root.appendingPathComponent(name,isDirectory:true)
                try manager.createDirectory(at:excluded,withIntermediateDirectories:true)
                check(FolderIdentity(excluded)?.canClean==false,"Exclude reserved or hidden folder "+name)
            }
            let data=Data(repeating:42,count:607_073)
            let original=root.appendingPathComponent("original.txt")
            let copy=root.appendingPathComponent("copy.txt")
            try data.write(to:original);try data.write(to:copy)
            try Data(repeating:33,count:data.count).write(to:root.appendingPathComponent("same-length.txt"))
            let other=root.appendingPathComponent("other.md")
            try data.write(to:other)
            try manager.linkItem(at:other,to:root.appendingPathComponent("hard.md"))
            let link=root.appendingPathComponent("link.txt")
            try manager.createSymbolicLink(at:link,withDestinationURL:original)
            let executable=root.appendingPathComponent("exec.txt")
            try data.write(to:executable)
            try manager.setAttributes([.posixPermissions:0o700],ofItemAtPath:executable.path)
            try data.write(to:root.appendingPathComponent(".secret.txt"))
            let sub=root.appendingPathComponent("Sub",isDirectory:true)
            try manager.createDirectory(at:sub,withIntermediateDirectories:false)
            try data.write(to:sub.appendingPathComponent("nested.txt"))
            check(BoundedRead.bytes(original,limit:64)==nil && BoundedRead.bytes(link,limit:data.count)==nil,
                  "Bounded reader rejects oversized files and symbolic links")
            check(BoundedRead.bytes(original,limit:data.count)==data,"Bounded reader accepts an exact-size file")
            check(LocalNode.at(executable)?.safeDocument==false && LocalNode.at(other)?.safeDocument==false,
                  "Executable and multiple hard links are excluded")
            let (events,out)=AsyncStream<ReviewProgress>.makeStream()
            guard let report=await Task.detached(operation:{FileReview.scan(root){out.yield($0)}}).value else {
                check(false,"Scan isolated folder");return
            }
            out.finish()
            var points=[ReviewProgress]()
            for await step in events {points.append(step)}
            check(points.first?.total==nil && points.first?.count==1 && points.first?.percent==nil,
                  "Folder discovery has no invented denominator")
            check(points.compactMap(\.percent)==[0,100] && points.last?.count==3 && points.last?.total==3,
                  "Report measured comparison progress without sending paths")
            for total in [Int.min,-1,0,1,7,3000,3001,Int.max] {
                for n in [Int.min,-1,0,1,3,7,3000,Int.max] {
                    let point=ReviewProgress(count:n,total:total)
                    let valid=total>=1 && total<=3000 && n>=0 && n<=total
                    check(point.percent==(valid ? n*100/total:nil),"Bound invalid task counters")
                }
            }
            check(report.files.count==3,"Only direct regular supported files")
            check(report.duplicates.count==1 && report.duplicates.first?.items.count==2,"One byte-equal pair only")
            check(report.redundant==data.count && report.bytesRead==data.count*3,"Count duplicate bytes and read budget")
            guard let group=report.duplicates.first, let a=group.items.first(where:{$0.url.path==original.path}),
                  let b=group.items.first(where:{$0.url.path==copy.path}) else {check(false,"Fixture pair");return}
            check(RecyclePlan(report:report,group:group.id,keep:a.id,trash:a.id)==nil,"Refuse to remove retained copy")
            guard let plan=RecyclePlan(report:report,group:group.id,keep:a.id,trash:b.id) else {
                check(false,"Fixture plan");return
            }
            check(plan.verify(),"Rehash both copies before the final confirmation")
            let attributeSamples=root.appendingPathComponent("Metadata",isDirectory:true)
            try manager.createDirectory(at:attributeSamples,withIntermediateDirectories:false)
            try data.write(to:attributeSamples.appendingPathComponent("plain.txt"))
            for (index,key) in FileReview.protectedAttributes.enumerated() {
                let file=attributeSamples.appendingPathComponent("marked-\(index).txt")
                try data.write(to:file)
                let flag=try PropertyListSerialization.data(fromPropertyList:["Test"],format:.binary,options:0)
                let set=flag.withUnsafeBytes {buf in setxattr(file.path,key,buf.baseAddress,buf.count,0,0)}
                check(set==0,"Set test attribute on a synthetic sample")
            }
            if let report=FileReview.scan(attributeSamples) {
                check(report.files.count==4 && report.duplicates.isEmpty && report.protectedCount==3 &&
                      report.bytesRead==data.count,"Tags, comments and resource forks prevent unsafe duplicate grouping")
            } else {check(false,"Read synthetic attribute samples")}
            try manager.removeItem(at:attributeSamples)
            try data.write(to:root.appendingPathComponent("Library/ignored.txt"))
            try manager.createSymbolicLink(at:root.appendingPathComponent("Elsewhere"),withDestinationURL:sub)
            let album=sub.appendingPathComponent("One/Two/Three",isDirectory:true)
            try manager.createDirectory(at:album,withIntermediateDirectories:true)
            let deep=album.appendingPathComponent("deep.txt")
            try data.write(to:deep)
            let extra=album.appendingPathComponent("Limit",isDirectory:true)
            try manager.createDirectory(at:extra,withIntermediateDirectories:false)
            try data.write(to:extra.appendingPathComponent("past-limit.txt"))
            guard let nested=await Task.detached(operation:{FileReview.scan(root,recursive:true)}).value,
                  let match=nested.duplicates.first,
                  let retained=match.items.first(where:{$0.url.path==original.path}),
                  let duplicate=match.items.first(where:{$0.url.path==copy.path}),
                  let deepCopy=match.items.first(where:{$0.url.path==deep.path}),
                  let one=RecyclePlan(report:nested,group:match.id,keep:retained.id,trash:duplicate.id),
                  let two=RecyclePlan(report:nested,group:match.id,keep:retained.id,trash:deepCopy.id),
                  let conflict=RecyclePlan(report:nested,group:match.id,keep:duplicate.id,trash:deepCopy.id),
                  let batch=RecycleBatch([one,two]) else {check(false,"Nested coverage");return}
            check(nested.partial && nested.folderCount==5 && nested.files.count==5,"Respect recursion and folder budgets")
            check(match.items.count==4 && deepCopy.relative=="Sub/One/Two/Three/deep.txt","Cross-folder exact matches")
            check(batch.ready() && batch.bytes==2*data.count && batch.matches(nested,keepers:[match.id:retained.id]),"Rehash whole selection")
            check(!batch.matches(nested,keepers:[match.id:duplicate.id]),"Changing keeper invalidates selection")
            check(RecycleBatch([])==nil && RecycleBatch([one,one])==nil && RecycleBatch([one,conflict])==nil,"No duplicate or keeper-as-trash entries")
            check(RecycleBatch(Array(repeating:one,count:9))==nil,"At most eight moves")
            let renamed=sub.appendingPathComponent("Moved")
            try manager.moveItem(at:sub.appendingPathComponent("One"),to:renamed)
            try manager.createSymbolicLink(at:sub.appendingPathComponent("One"),withDestinationURL:renamed)
            check(!two.verify() && !batch.ready(),"Reject parent substituted by link even with matching content")
            try Data(repeating:29,count:data.count).write(to:copy)
            check(!plan.verify(),"Invalidate plan after same-size content change")
            try manager.removeItem(at:copy)
            try manager.createSymbolicLink(at:copy,withDestinationURL:original)
            check(!plan.verify(),"Invalidate plan after substitution with a symbolic link")
            check((try? Data(contentsOf:original))==data,"No trash operations during self-test")
            try brewCases(root,check)
            try projectTransferCases(root,check)
            try transitCases(root,check)
            try await seriesCases(root,check)
        } catch {check(false,"Temporary file fixture error \(error.localizedDescription)")}
    }
    private static func projectTransferCases(_ root:URL,_ check:(Bool,String)->Void) throws {
        let model=EdgeModel(defaults:nil)
        model.projects.edit(nil) {p in
            p.memo="Notes"
            p.favoriteTools=["agenda","transit"]
            p.add("Due",due:PlanDay(year:2026,month:12,day:31))
            p.shelf.append(Material(kind:.snippet,title:"Client",content:"PRIVATE"))
        }
        let source=model.project
        let packet=ProjectPacket([source],form:.notes)
        let url=root.appendingPathComponent("Portable.json")
        guard let data=packet.encode() else {check(false,"Could not encode private note copy");return}
        try StudioFile.create(data,at:url,extension:"json")
        check((LocalNode.at(url)?.mode ?? 0o777) & 0o077==0,"Saved project JSON is private")
        guard let record=ProjectPacket.decode(BoundedRead.bytes(url,limit:ProjectBook.maxBytes))?.entries.first else {
            check(false,"Decode picked JSON");return
        }
        let date=PlanDay(year:2027,month:1,day:1)
        check(model.addPortable(record,name:"New",restart:false,first:date),"Import one selected project")
        check(model.projects.book.list.count==2 && model.projects.book.list.first==source && model.project.id != source.id &&
              model.project.shelf.isEmpty && model.project.steps.first?.due==date && model.project.memo=="Notes" &&
              model.mac.favorites==[.agenda,.transit],"No overwrite, import of shelf data or loss of favorites")
        do {
            try StudioFile.create(data,at:url,extension:"json")
            check(false,"Prevent replacing a text snapshot")
        } catch {check((try? Data(contentsOf:url))==data,"No overwrite of an existing project file")}
        var unknown=record
        unknown.tools=["unrecognized"]
        check(!model.addPortable(unknown,name:"Ignored",restart:true,first:nil),"Unknown project actions never become shortcuts")
        model.suspended=true
        check(!model.addPortable(record,name:"Invisible",restart:false,first:nil),"Suspended sessions reject delayed import")
        model.suspended=false
        let duplicate=record.make(name:"Test")!
        model.editProjects{book in
            for n in 2..<32 {
                var other=duplicate
                other.id=UUID()
                other.title="Test \(n)"
                book.list.append(other)
            }
        }
        let full=model.projects.book
        check(full.list.count==32 && !model.addPortable(record,name:"Overflow",restart:false,first:date) &&
              model.projects.book==full,"Reject import at capacity without partial writes")
    }
    private static func transitCases(_ root:URL,_ check:(Bool,String)->Void) throws {
        let target=TransitShelf()
        let files=(0...12).map{root.appendingPathComponent("Deck \($0).md")}
        for file in files {try Data(file.lastPathComponent.utf8).write(to:file)}
        guard let original=LocalAccess(files[0],kind:.file),let second=LocalAccess(files[1],kind:.file) else {
            check(false,"Could not create temporary file grants")
            return
        }
        check(target.add(original,at:0) && target.add(second,at:1),"Collect two local documents")
        check(!target.add(original,at:1) && !original.closed,"Same grant remains in use when rejected as a duplicate")
        let keys=target.items.map(\.id)
        guard keys.count==2 else {check(false,"Selected documents");return}
        check(target.resolve(keys,at:100)==Array(files.prefix(2)),"Temporary shelf keeps source order")
        target.selected.removeAll()
        check(target.items.isEmpty && target.resolve([],at:100)==nil,"Empty selection does not export everything")
        check(target.resolve([keys[1],keys[1]],at:100)==nil && target.resolve([UUID()],at:100)==nil,"Reject duplicates and missing files")
        check(FileGrip.items(Array(files.prefix(2)),icon:NSImage(size:.init(width:14,height:14))).count==2,
              "Make two independent drag writers without a pasteboard transfer")
        target.tick(899)
        check(target.rows.count==2 && target.minute==1,"Display last minute of temporary access")
        target.tick(900)
        check(original.closed && !second.closed && target.rows.count==1 && target.resolve(keys,at:900)==nil,"Revoke each grant after fifteen minutes")
        try Data("changed size after import for test".utf8).write(to:files[1])
        check(target.resolve([keys[1]],at:900)==nil,"Reject altered files at the moment of drag")
        let epoch=target.epoch
        target.clear()
        check(target.epoch != epoch && second.closed && !target.active && target.selected.isEmpty,"Closing clears access and pending picker")
        check(target.collect(files,ru:true) && target.rows.count==12 && target.items.count==12 && !target.message.isEmpty,"Bound the number of transfers")
        let retained=target.rows
        target.tick(.nan)
        check(!target.active && retained.allSatisfy{$0.access.closed},"Invalid clock expires temporary files")
        let bad=root.appendingPathComponent("temp.app")
        try Data("inert".utf8).write(to:bad)
        check(!target.collect([bad,root,URL(string:"https://example.invalid/a.md")!],ru:false),"No transfer of apps, folders or remote files")
        let local=EdgeModel(defaults:nil)
        var requests=0
        local.onTransit={requests+=1}
        local.follow(.transit)
        local.performOrbit(.transit)
        local.prefs.gestures.middleButton = .transit
        local.handle(GestureStep(kind:.middleButton,direction:1),haptic:false)
        check(requests==3,"Shelf opens from favorite, orbit menu and trackpad")
        local.suspended=true
        local.openTransit()
        check(requests==3,"No shelf requests during sleep")
        _=local.work.transit.collect(files,ru:false)
        check(local.work.hasWork,"Do not auto-quit with active grants")
        local.work.clips.remember=true
        local.work.clips.noteCopy("Transient copy")
        local.endPrivateSession()
        check(!local.work.transit.active && local.work.clips.history.isEmpty && !local.mac.mirror.active &&
              local.mac.hotkeys.count==0 && !local.work.keys.registered,"Session lock drops temporary grants, clipboard history and shortcuts")
        for action in OrbitAction.allCases {
            check(!action.names.0.isEmpty && !action.names.1.isEmpty && NSImage(systemSymbolName:action.symbol,accessibilityDescription:nil) != nil,"Orbit icon and title for \(action.rawValue)")
        }
    }
    private static func seriesCases(_ root:URL,_ check:(Bool,String)->Void) async throws {
        let dir=root.appendingPathComponent("Series",isDirectory:true)
        let other=root.appendingPathComponent("Delivered",isDirectory:true)
        for folder in [dir,other] {try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)}
        for name in ["draft-2.txt","draft-1.txt","draft-11.txt",".hidden.txt","Run.command"] {
            try Data(name.utf8).write(to:dir.appendingPathComponent(name))
        }
        let item=BatchDesk()
        item.choose(LocalAccess(dir,kind:.folder)!,requested:["draft-2.txt","missing.txt"],move:true)
        for _ in 0..<120 where item.phase == .reading {try await Task.sleep(for:.milliseconds(20))}
        check(item.phase == .blocked && item.selected.isEmpty && item.inventory==nil,"Reject partial Finder matches and close access")
        item.choose(LocalAccess(dir,kind:.folder)!,requested:["draft-2.txt","draft-1.txt"],move:true)
        for _ in 0..<120 where item.phase == .reading {try await Task.sleep(for:.milliseconds(20))}
        check(item.phase == .ready && item.selected.count==2 && item.rule == .unchanged && item.plan==nil,"Preselect only requested files, require move destination")
        item.reset()
        item.choose(LocalAccess(dir,kind:.folder)!)
        for _ in 0..<120 where item.phase == .reading {try await Task.sleep(for:.milliseconds(20))}
        check(item.inventory?.entries.map(\.name)==["draft-1.txt","draft-2.txt","draft-11.txt"],
              "Batch inventory restricted and natural ordering")
        for rule in NamingRule.allCases {
            check(rule.apply("draft.txt",base:"X",needle:"draft",index:2)?.hasSuffix(".txt")==true,"Preserve extension "+rule.rawValue)
        }
        check(NamingRule.prefix.apply("draft.txt",base:"../",needle:"",index:1)==nil,"Reject path traversal in prefix")
        check(NamingRule.sequence.apply("draft.txt",base:"clip-",needle:"",index:9)=="clip-009.txt","Padded numbering")
        item.query="draft-1";item.markVisible(true)
        check(item.selected.count==2,"Only visible selections marked")
        item.query="";item.markVisible(true)
        item.base="Demo-";item.first=7
        guard let plan=item.plan else {check(false,"Plan multiple renames");return}
        check(plan.steps.map(\.nextName)==["Demo-007.txt","Demo-008.txt","Demo-009.txt"],"Names previewed before apply")
        let collision=plan.steps[1].target
        let reserved=Data("Existing".utf8)
        try reserved.write(to:collision)
        check(plan.execute().status == .blocked && plan.steps.allSatisfy{$0.item.fresh},"Stop before first change if a target is taken")
        check((try? Data(contentsOf:collision))==reserved,"Collision data untouched")
        let a=plan.steps[0]
        let conflicting=FileSeries.Step(item:plan.steps[1].item,target:dir.appendingPathComponent(a.nextName.lowercased()))
        check(FileSeries(from:plan.from,to:plan.to,steps:[a,conflicting])==nil,"Reject equivalent case-folded names")
        try FileManager.default.removeItem(at:collision)
        let changed=item.plan!
        item.base="Different-"
        item.apply(changed,backward:false)
        check(item.phase == .blocked && item.receipt==nil,"Changed preview cannot execute")
        item.destination(LocalAccess(other,kind:.folder)!)
        guard let moving=item.plan else {check(false,"Build cross-folder rename plan");return}
        item.apply(moving,backward:false)
        for _ in 0..<120 where item.writing {try await Task.sleep(for:.milliseconds(20))}
        guard let undo=item.undo else {check(false,"Return batch undo");return}
        check(item.phase == .done && moving.steps.allSatisfy{LocalNode.at($0.target)?.safeDocument==true},
              "Execute batch with exclusive destinations")
        item.apply(undo,backward:true)
        for _ in 0..<120 where item.writing {try await Task.sleep(for:.milliseconds(20))}
        check(item.phase == .restored && moving.steps.allSatisfy{(try? Data(contentsOf:$0.item.url))==Data($0.item.name.utf8)},
              "Undo restores each original byte-for-byte")
        check(moving.execute().status == .blocked,"Prior identity invalidated after moves")
        item.reset()
    }
    private static func brewCases(_ root:URL,_ check:(Bool,String)->Void) throws {
        for token in ["--debug","foo bar","a/b","a\nb","a;date","foo&bar","foo$","..","a..b","-x","","é"] {
            check(!BrewIndex.token(token),"Reject unsafe package name")
        }
        check(BrewIndex.token("python@3.13") && BrewIndex.token("libc++"),"Supported Homebrew names")
        let dir=root.appendingPathComponent("Cellar")
        for path in ["foo/1.0","foo/1.2","bar/5.0","-option/9","bad;value/1"] {
            try FileManager.default.createDirectory(at:dir.appendingPathComponent(path),withIntermediateDirectories:true)
        }
        guard var store=BrewIndex.scan(dir) else {check(false,"Inventory test");return}
        check(store.entries.map(\.name)==["bar","foo"] && store.entries.last?.versions==["1.2","1.0"],"Read only package and version directories")
        let json=#"{"formulae":[{"name":"foo","installed_versions":["1.2"],"current_version":"2.0","pinned":true},{"name":"bar","installed_versions":["4"],"current_version":"6"}],"casks":[]}"#
        guard let report=BrewOutdated.parse(Data(json.utf8)) else {check(false,"Brew JSON v2");return}
        store.apply(report)
        check(store.updates==1 && store.entries.last?.manualVersion=="2.0","Ignore stale installed version in update report")
        check(BrewAction.upgrade.command(for:store.entries.last!)==nil,"No upgrade command for pinned package")
        check(BrewAction.info.command(for:store.entries.last!)=="brew info --formula foo","Bounded preview only")
        check(BrewOutdated.parse(Data(json.replacingOccurrences(of:"foo",with:"foo;cat").utf8))==nil,"Invalid report token")
        check(BrewOutdated.parse(Data(repeating:32,count:2_097_153))==nil,"Brew report limit")
        check(BrewIndex.scan(root)==nil,"Reject unrelated folder")
        check(BrewPlan(store.entries)==nil && BrewPlan([])==nil,"No unmatched or pinned packages in plans")
        var entry=store.entries.last!
        entry.pinned=false
        guard let request=BrewPlan([entry]) else {check(false,"Plan a named formula");return}
        check(request.preview=="brew upgrade --dry-run --formula foo","Dry run is the only multi-package shell preview")
        check(request.brewfile=="brew \"foo\"\n","Literal Brewfile declaration")
        check(BrewAction.pin.command(for:entry)=="brew pin --formula foo" && BrewAction.unpin.command(for:entry)=="brew unpin --formula foo","Named pin and unpin")
        if let packet=request.data,let parsed=try? JSONSerialization.jsonObject(with:packet) as? [String:Any] {
            check(Set(parsed.keys)==["format","kind","entries"] && parsed["format"] as? String=="ysklanet.brew.1" &&
                  !String(decoding:packet,as:UTF8.self).contains(root.path),"Portable plan without filesystem paths")
        } else {check(false,"Brew plan export")}
        check(BrewPlan([entry,entry])==nil,"Block duplicate package rows")
        entry.namespaced=true
        check(BrewPlan([entry])==nil && BrewAction.upgrade.command(for:entry)==nil,"Do not turn third-party names into bare upgrades")
        check(store.markdown.contains("foo") && !store.markdown.contains(root.path),"Export no paths")
    }
    private static func footprintCases(_ check:(Bool,String)->Void) {
        let id="org.example.Audio-Lab"
        for kind in FootprintKind.allCases {
            guard let correct=kind.path(id,user:"demo") else {check(false,"Construct related folder");return}
            check(kind.matches(correct,id:id,user:"demo"),"Exact folder for bundle")
            check(!kind.matches(correct,id:id,user:"other"),"No other user's data")
            check(!kind.matches(correct,id:id+".other",user:"demo"),"No sibling app")
            check(!kind.matches(correct.appendingPathComponent("extra"),id:id,user:"demo"),"No descendants")
            for bad in ["","../","..key","com.Apple.Safari","studio.ysk.test","Bundle","dev.-cache",
                        "aa.bb/cc","a.b\u{200B}","a..c","org.example/../Cache","A.B:cache"] {
                check(kind.path(bad,user:"demo")==nil,"Reject malformed and protected app identifiers")
            }
        }
        let fm=FileManager.default
        let home=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("footprint-test-"+UUID().uuidString,isDirectory:true)
        do {
            try fm.createDirectory(at:home,withIntermediateDirectories:false)
            defer {try? fm.removeItem(at:home)}
            let file=home.appendingPathComponent("fixture.txt")
            try Data("abcdef".utf8).write(to:file)
            guard let dir=FolderIdentity(home),let listing=Footprint.contents(dir) else {
                check(false,"Inspect simple fixture metadata");return
            }
            check(listing.size==6 && listing.entries.count==1,"Count inspected cache metadata without content")
            let link=home.appendingPathComponent("linked")
            try fm.createSymbolicLink(at:link,withDestinationURL:file)
            check(Footprint.contents(dir)==nil,"Reject cache symlink")
            try fm.removeItem(at:link)
            try fm.linkItem(at:file,to:link)
            check(Footprint.contents(dir)==nil,"Reject cache hard links")
        } catch {check(false,"Temporary cache test failed")}
    }
    private static func packageLinkCases(_ check:(Bool,String)->Void) {
        let fm=FileManager.default
        let home=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("framework-"+UUID().uuidString,isDirectory:true)
        let app=home.appendingPathComponent("Example.app",isDirectory:true)
        let library=app.appendingPathComponent("Contents/Frameworks/Example.framework",isDirectory:true)
        let versions=library.appendingPathComponent("Versions",isDirectory:true)
        let a=versions.appendingPathComponent("A",isDirectory:true)
        do {
            try fm.createDirectory(at:home,withIntermediateDirectories:false)
            defer {try? fm.removeItem(at:home)}
            try fm.createDirectory(at:a,withIntermediateDirectories:true)
            try Data("fixture".utf8).write(to:a.appendingPathComponent("Example"))
            try fm.createSymbolicLink(atPath:versions.appendingPathComponent("Current").path,
                                      withDestinationPath:"A")
            try fm.createSymbolicLink(atPath:library.appendingPathComponent("Example").path,
                                      withDestinationPath:"Versions/Current/Example")
            check(SoftwareReview.boundedBundle(app),"Accept an internal two-link framework alias")
            let probe=library.appendingPathComponent("Test")
            try fm.createSymbolicLink(atPath:probe.path,withDestinationPath:"Versions/Current/../A/Example")
            check(SoftwareReview.boundedBundle(app),"Relative parent keeps an internal alias inside the bundle")
            try fm.removeItem(at:probe)
            try Data("other".utf8).write(to:home.appendingPathComponent("Other"))
            for destination in ["Versions/Missing","Versions/Current/Example/child","Test","..",".",
                                "../../../../Other","../../../../Example.app/Contents/Frameworks/Example.framework/Example",
                                a.appendingPathComponent("Example").path] {
                try fm.createSymbolicLink(atPath:probe.path,withDestinationPath:destination)
                check(!SoftwareReview.boundedBundle(app),"Reject broken, indirect, out-and-back, cyclic or absolute alias")
                try fm.removeItem(at:probe)
            }
            try fm.createSymbolicLink(atPath:probe.path,withDestinationPath:"Loop")
            try fm.createSymbolicLink(atPath:library.appendingPathComponent("Loop").path,withDestinationPath:"Test")
            check(!SoftwareReview.boundedBundle(app),"Resolve cycles within a fixed hop budget")
        } catch {check(false,"Could not create or inspect temporary framework fixture")}
    }
    private static func exchangeCases(_ check:(Bool,String)->Void) {
        let fm=FileManager.default
        let home=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("swap-test-"+UUID().uuidString,isDirectory:true)
        let vault=home.appendingPathComponent("test-backup",isDirectory:true)
        let a=home.appendingPathComponent("Fixture.app",isDirectory:true)
        let b=vault.appendingPathComponent("Fixture.app",isDirectory:true)
        do {
            try fm.createDirectory(at:home,withIntermediateDirectories:false)
            defer {try? fm.removeItem(at:home)}
            try fm.createDirectory(at:vault,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            try fm.createDirectory(at:a,withIntermediateDirectories:false)
            try fm.createDirectory(at:b,withIntermediateDirectories:false)
            // These are empty test directories, never launchable applications.
            guard let first=LocalNode.at(a),let second=LocalNode.at(b),
                  let parent=FolderIdentity(home),let privateFolder=FolderIdentity(vault) else {
                check(false,"Resolve temporary exchange pair");return
            }
            func perform(_ before:LocalNode,_ after:LocalNode,_ name:String="Fixture.app")->Bool {
                AppUpgrade.testExchange(parent,privateFolder,name:name,before:before,after:after)
            }
            check(!perform(first,first) && !perform(first,second,"../Fixture.app"),"No stale or indirect entries")
            check(perform(first,second),"Atomic local swap in isolated directory")
            guard let swapped=LocalNode.at(a),let preserved=LocalNode.at(b) else {check(false,"No entries lost");return}
            check(swapped.sameObject(second) && preserved.sameObject(first),"Exact source and backup identities")
            check(!perform(first,second),"Outdated authorization cannot be replayed")
            check(perform(swapped,preserved),"Rollback without a new copy")
            check(LocalNode.at(a)?.sameObject(first)==true && LocalNode.at(b)?.sameObject(second)==true,"Original directory restored")
            try fm.moveItem(at:b,to:vault.appendingPathComponent("Old.app"))
            try fm.createSymbolicLink(at:b,withDestinationURL:a)
            check(!perform(first,second),"No replacement through a link")
        } catch {check(false,"Temporary exchange fixture failed")}
    }
    private static func softwareCases(_ check:(Bool,String)->Void) async {
        exchangeCases(check)
        packageLinkCases(check)
        footprintCases(check)
        check(NumberedRelease("1.0.0")==NumberedRelease("1"),"Normalize trailing version zeros")
        check(NumberedRelease("1.12")!>NumberedRelease("1.9")!,"Numeric version comparison")
        for bad in ["","alpha","1..2","1.0a","-2","1,5","123456789012","1.2.3.4.5.6.7.8.9"] {
            check(NumberedRelease(bad)==nil,"Reject ambiguous versions")
        }
        check(SoftwareReview.requirement(SoftwareReview.notarizedID) != nil,"Compile local notarization requirement")
        check(MountHint.direct(URL(fileURLWithPath:"/Volumes/Photo Edit")),"Simple user-visible volume")
        for path in ["/Volumes","/Volumes/.temp","/Volumes/Name/Other","/Volumes/Name/../Book","/Network/Volumes/Book","/Volumes/Bad\u{202e}"] {
            check(!MountHint.direct(URL(fileURLWithPath:path)),"Reject concealed or indirect mounts")
        }
        check(!MountHint.direct(URL(string:"https://example.com/Volumes/Manual")!),"No remote volumes")
        let controller="IOService:/IOResources/IOHDIXController/IOHDIXHDDriveOutKernel@29/IODiskImageBlockStorageDeviceOutKernel"
        for name in ["USB","PCI","Disk Image","Virtual Interface",""] {
            for model in ["Backup Drive","Disk Image"] {
                for internalFlag:Bool? in [true,false,nil] {for writable in [true,false] {
                    let allowed=["Disk Image","Virtual Interface"].contains(name) && model=="Disk Image" && internalFlag != true && !writable
                    check(DiskImageID.allowed(protocolName:name,model:model,vendor:"Apple",devicePath:controller,
                                              internalDrive:internalFlag,writable:writable,ejectable:true,network:false)==allowed,
                          "Only virtual, read-only disk images even if DeviceInternal is absent")
                }}
            }
        }
        for path in ["",controller.replacingOccurrences(of:"@29",with:"@GG"),controller+"/Child",
                     "IOService:/AppleARMPE/PCI/Disk Image",controller.replacingOccurrences(of:"Controller",with:"Other"),
                     controller.replacingOccurrences(of:"OutKernel@29",with:"@"),"IOService:/"+controller] {
            check(!DiskImageID.allowed(protocolName:"Virtual Interface",model:"Disk Image",vendor:"Apple",
                                        devicePath:path,internalDrive:nil,writable:false,ejectable:true,network:false),
                  "A display name or generic virtual interface cannot identify an image")
        }
        for vendor in ["","Apple","External"] {for ejectable in [true,false] {for network in [true,false] {
            check(DiskImageID.allowed(protocolName:"Virtual Interface",model:"Disk Image",vendor:vendor,
                                      devicePath:controller,internalDrive:nil,writable:false,ejectable:ejectable,network:network)
                   == (vendor=="Apple" && ejectable && !network),"Require all independent media signals")
        }}}
        let volumes=MountDiscovery()
        check(!volumes.waiting && volumes.choices.isEmpty,"No mount observation at startup")
        check(SoftwareReview.appDirectory(URL(fileURLWithPath:"/Applications")),"System destination name")
        check(!SoftwareReview.appDirectory(URL(fileURLWithPath:"/Applications/Other")),"Reject arbitrary nested app destination")
        let bundle=Bundle.main.bundleURL
        guard let mine=await Task.detached(operation:{SoftwareReview.inspect(bundle)}).value else {
            check(false,"Inspect own signed fixture");return
        }
        check(!mine.mayInstall && !mine.mayRemove && !mine.otherDeveloper,"Self or local signing cannot authorize an install or removal")
        check(mine.version=="7.1.1" && mine.identifier.contains(".test.v7."),"Test app identity")
        let confirmations=SoftwareDesk()
        confirmations.ask(.trash(mine))
        guard let first=confirmations.pending else {check(false,"Issue a dry test request");return}
        confirmations.reset()
        confirmations.commit(first)
        check(confirmations.status == .idle && confirmations.pending==nil,"Stale alert ignored after reset")
        confirmations.ask(.trash(mine))
        guard let second=confirmations.pending else {check(false,"Reissue the dry request");return}
        confirmations.cancel(first)
        confirmations.commit(first)
        check(first != second && confirmations.status == .idle && confirmations.pending==second,"Same payload still needs the latest confirmation")
        confirmations.pending=nil
        confirmations.commit(second)
        check(confirmations.status == .blocked,"Permission gates still run after SwiftUI clears the alert")
        confirmations.reset()
        confirmations.ask(.trash(mine))
        if let current=confirmations.pending {confirmations.cancel(current);confirmations.commit(current)}
        check(confirmations.status == .idle && confirmations.pending==nil,"Cancel invalidates the alert token")
        func sample(_ version:String,_ id:String="test.editor",_ team:String="ABCD123456")->ApplicationRecord {
            ApplicationRecord(url:bundle,node:mine.node,identifier:id,version:version,build:"1",team:team,seal:nil,trust:.developer)
        }
        let stable=sample("2.7")
        check(stable.comparison(with:sample("2.10")) == .newer,"Match bundle and team before comparing")
        check(stable.comparison(with:sample("2.10","test.editor","OTHER00001")) == .unverified,"Reject different publisher")
        check(stable.comparison(with:sample("2.10","other.app")) == .unrelated,"Different bundle")
        check(stable.comparison(with:sample("2.6")) == .older,"Report older version")
        check(!SoftwareReview.appDirectory(bundle) && !mine.mayInstall,"Testing cannot modify installed apps")
        func record(_ version:String,_ name:String,team:String="ABCD123456",trust:SoftwareTrust = .developer,
                    id:String="test.editor",build:String="1",signed:Bool=true)->ApplicationRecord {
            let url=URL(fileURLWithPath:"/"+name+".app",isDirectory:true)
            return ApplicationRecord(url:url,node:mine.node,identifier:id,version:version,build:build,team:team,
                                     seal:signed ? Data([1,2,3]):nil,trust:trust)
        }
        let current=record("2.7","Applications/Demo")
        let download=record("2.10","Downloads/Editor")
        check(AppUpgrade.home(URL(fileURLWithPath:"/Users/demo/Applications"),user:"demo"),"Allow user's Applications only")
        for path in ["/Applications","/Users/demo/Applications/sub","/Users/other/Applications","/Users/demo/Desktop"] {
            check(!AppUpgrade.home(URL(fileURLWithPath:path),user:"demo"),"No updates outside authorized folder")
        }
        let base=record("4.1","Applications/Demo",trust:.notarized)
        func proposed(_ version:String="4.3",id:String="test.editor",team:String="ABCD123456",trust:SoftwareTrust = .notarized,
                      seal:Data?=Data([2,4,8]),name:String="Demo")->ApplicationRecord {
            ApplicationRecord(url:URL(fileURLWithPath:"/Volumes/Image/"+name+".app"),node:mine.node,identifier:id,
                              version:version,build:"1",team:team,seal:seal,trust:trust)
        }
        check(AppUpgrade.compatible(base,proposed()),"Matching notarized versions")
        for invalid in [proposed("3"),proposed("4.1"),proposed("nightly"),proposed(id:"fake.publisher"),
                        proposed(team:"OTHER00001"),proposed(trust:.developer),proposed(trust:.store),
                        proposed(seal:nil),proposed(seal:base.seal),proposed(name:"Other")] {
            check(!AppUpgrade.compatible(base,invalid),"Reject downgrade, sibling, same seal and different identity")
        }
        check(UpdateRow.installedLocation(current.url) && !UpdateRow.installedLocation(download.url),"Registered application location boundary")
        check(UpdateRow.installedLocation(URL(fileURLWithPath:"/Users/demo/Applications/Demo.app"),user:"demo"),"Allow user's app folder")
        check(!UpdateRow.installedLocation(URL(fileURLWithPath:"/Users/other/Applications/Demo.app"),user:"demo"),"Reject other user's app folder")
        check(!UpdateRow.installedLocation(URL(fileURLWithPath:"/Applications/Other/Demo.app")),"No nested baseline")
        let newer=UpdateRow.assess(download,matches:[current])
        check(newer.verdict == .newer && newer.current=="2.7 (1)","Newer signed local relative to registered build")
        check(UpdateRow.assess(record("2.7","Next",build:"2"),matches:[current]).verdict == .newer,"Build differentiates same release")
        check(UpdateRow.assess(record("2.7","Next"),matches:[current]).verdict == .same,"Repeated version")
        check(UpdateRow.assess(record("2","Next"),matches:[current]).verdict == .older,"Warn on older candidate")
        check(UpdateRow.assess(record("beta","Next"),matches:[current]).verdict == .unknown,"Non-numeric variants not compared")
        check(UpdateRow.assess(record("3","Next",trust:.store),matches:[current]).verdict == .untrusted,"Store and developer channels cannot mix")
        check(UpdateRow.assess(record("3","Next",team:"OTHER00001"),matches:[current]).verdict == .untrusted,"Reject changed publisher")
        check(UpdateRow.assess(record("3","Next",signed:false),matches:[current]).verdict == .untrusted,"Reject missing source seal")
        check(UpdateRow.assess(download,matches:[record("2","Old",signed:false)]).verdict == .untrusted,"Reject missing baseline seal")
        check(UpdateRow.assess(current,matches:[]).verdict == .installed,"Installed app is not a new release")
        check(UpdateRow.assess(download,matches:[record("3","Other",id:"other.id")]).verdict == .missing,"Only same product")
        check(UpdateRow.assess(nil,matches:[]).verdict == .invalid,"Unavailable application not classified as newer")
        check(UpdateRow.assess(download,matches:[current,record("2","Old")]).verdict == .ambiguous,"No implicit choice among copies")
        let export=UpdateRow.report([newer],ru:false).flatMap{String(data:$0,encoding:.utf8)} ?? ""
        check(export.contains("test.editor") && !export.contains("Editor") && !export.contains("Downloads"),"Report without paths or app labels")
        let odd=UpdateRow.assess(record("beta","Editor",build:"/unexpected/path"),matches:[current])
        check(UpdateRow.report([odd],ru:true).flatMap{String(data:$0,encoding:.utf8)}?.contains("unexpected")==false,"Reject non-numeric build text in report")
        check(UpdateRow.report(Array(repeating:newer,count:17),ru:true)==nil && UpdateRow.report([],ru:false)==nil,"Release report is bounded")
        let audit=UpdateSession()
        audit.begin([bundle,bundle])
        check(audit.rejected && !audit.active,"Deduplicate selected application paths")
        audit.begin([bundle])
        audit.reset()
        check(audit.rows.isEmpty && !audit.active && audit.total==0,"Closing review cancels a stale check")
        audit.begin([bundle])
        for _ in 0..<300 where audit.active {try? await Task.sleep(for:.milliseconds(20))}
        check(!audit.active && audit.rows.first?.verdict == .untrusted && audit.rows.count==1,"Read only own ad hoc test app without probing installed inventory")
        audit.reset()
    }
}

extension StudioTests {
    fileprivate static func checkOrbit(_ check:(Bool,String)->Void) async {
        let prefs = Preferences()
        var custom = prefs
        custom.globeFollows = false
        check(prefs.globeFollows && Preferences.decode(try? JSONEncoder().encode(custom))?.globeFollows == false,
              "Per-view globe preference defaults on and round trips")
        custom.globeFollows=true
        check(custom==prefs, "Neutral preference has the old schema")
        check(Images.image("PlanetStill").size.width >= 500, "Bundled non-Metal and reduced-motion still")
        let win = NSWindow(contentRect:NSRect(x:7800,y:0,width:440,height:310),styleMask:[.borderless],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false
        let box = NSView(frame:NSRect(x:0,y:0,width:440,height:310))
        win.contentView=box
        let before = box.trackingAreas.count
        let surface=PlanetViewport(frame:NSRect(x:120,y:50,width:200,height:200))
        box.addSubview(surface)
        win.orderFrontRegardless()
        box.layoutSubtreeIfNeeded()
        defer { surface.disconnect(); win.orderOut(nil) }
        check(surface.hasLocalArea && surface.hitTest(.zero)==nil && box.trackingAreas.count==before+1,
              "One local tracking region for whole window, no event interception")
        check(surface.isStationary && !surface.hasLiveSurface, "Inactive window stays on neutral plate")
        if MTLCreateSystemDefaultDevice() != nil {
            surface.testKeyWindow=true
            surface.testHover(NSPoint(x:405,y:285))
            for _ in 0..<120 {
                surface.testLand()
                if surface.hasLiveSurface {break}
                try? await Task.sleep(for:.milliseconds(25))
            }
            check(surface.hasLiveSurface && surface.direction.x>0 && surface.direction.y>0,
                  "Metal drawable reacts to a target outside the emblem")
            check(surface.isStationary,"No animation timer on a stationary target")
            surface.testHover(NSPoint(x:75,y:23))
            surface.testLand()
            check(surface.direction.x<0 && surface.direction.y<0 && surface.isStationary,
                  "Opposite quadrant, both axes, link stopped")
            surface.testHover(NSPoint(x:80,y:31))
            surface.testKeyWindow=false
            NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:win)
            check(surface.isStationary && !surface.hasLiveSurface && surface.direction == .zero,
                  "Loss of key window clears target and drawable")
        } else {print("  SKIP Live planet: no Metal device. Still fallback checked.")}
        surface.removeFromSuperview()
        check(!surface.hasLocalArea && box.trackingAreas.count==before && surface.isStationary,
              "Dismantling viewport releases region, timer and delegates")
    }
}
