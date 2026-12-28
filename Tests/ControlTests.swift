import AppKit
import CoreAudio
import CoreText
import SwiftUI

@main @MainActor
struct ControlsSuite {
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite=ControlRunner()
        app.delegate=suite
        withExtendedLifetime(suite) {app.run()}
    }
}

@MainActor private final class ControlRunner:NSObject,NSApplicationDelegate {
    private var count=0
    private var errors=[String]()
    func applicationDidFinishLaunching(_ note:Notification) {Task {await run()}}
    private func check(_ ok:Bool,_ what:String) {
        count+=1
        if !ok {print("FAIL \(what)");errors.append(what)}
    }
    private func reversibleTests() {
        typealias State=PreferenceChoice.State
        final class Memory {
            var value=State.unspecified
            var writes=0
            var fail=false
            func probe()->State {value}
            func change(_ expected:State,_ new:State)->Bool {
                guard !fail,expected==value else {return false}
                value=new;writes+=1;return true
            }
        }
        let name="studio.ysk.test.regression."+UUID().uuidString
        guard let memory=UserDefaults(suiteName:name) else {check(false,"Create isolated suite");return}
        defer {memory.removePersistentDomain(forName:name)}
        let fake=Memory()
        func make(_ setting:PreferenceChoice)->SystemToggle {
            SystemToggle(setting,defaults:memory,probe:fake.probe,save:fake.change)
        }
        let order=make(.ordering)
        check(order.current==nil && order.undo==nil,"No automatic system settings reads or changes")
        order.refresh()
        order.adjust(from:.unspecified,to:.off)
        check(order.canRestore && fake.value == .off && !order.active,"Pin order with restoration receipt")
        order.stop()
        check(fake.writes==1 && fake.value == .off,"Dock preference lasts until explicit undo")
        let reopened=make(.ordering)
        reopened.refresh()
        reopened.restore()
        check(fake.value == .unspecified && fake.writes==2 && reopened.undo==nil,"Restore unset preference exactly")
        for a in [State.denied,.unspecified,.off,.on] {
            for b in [State.denied,.unspecified,.off,.on] {
                check(PreferenceChoice.tracking.allowed(a,b)==([State.off,.on].contains(a) && [State.off,.on].contains(b) && a != b),"Valid pointer transition")
            }
        }
        let pointer=make(.tracking)
        pointer.refresh()
        pointer.adjust(from:.unspecified,to:.on)
        check(fake.writes==2 && pointer.undo==nil,"Unsupported mouse flag remains unchanged")
        fake.value = .off;pointer.refresh()
        pointer.adjust(from:.off,to:.on,term:.long,now:2)
        check(pointer.active && pointer.until==1802 && pointer.canRestore,"Mouse session capped at 30 min")
        pointer.tick(1802)
        check(!pointer.active && fake.writes==4 && fake.value == .off,"Mouse restored on timer")
        pointer.adjust(from:.off,to:.on,now:3)
        fake.value = .off
        pointer.stop()
        check(pointer.outcome == .external && fake.writes==5 && pointer.undo==nil,"External switch takes precedence")
        pointer.adjust(from:.off,to:.on,now:4)
        fake.fail=true
        pointer.stop()
        check(pointer.outcome == .failed && pointer.undo != nil && !pointer.active,"Preserve interrupted restoration")
        fake.fail=false
        let recovery=make(.tracking)
        check(recovery.undo != nil && !recovery.active && fake.writes==6,"No automatic write at launch")
        recovery.refresh();recovery.restore()
        check(recovery.undo==nil && fake.writes==7 && fake.value == .off,"Recover mouse preference after interruption")
        for option:PreferenceChoice in [.ordering,.tracking] {
            for term in AdjustmentTerm.allCases {
                let setting=make(option)
                setting.refresh()
                setting.adjust(from:.off,to:.on,term:term,now:100)
                if option == .tracking && term == .keep {
                    check(!setting.active && setting.undo==nil && fake.value == .off,"Disallow persistent mouse override")
                    continue
                }
                check(setting.canRestore && fake.value == .on,"Save matching receipt")
                let recovered=make(option)
                check(recovered.awaitingRecovery == (term != .keep) && !recovered.active,"Describe interrupted session without writing")
                if let seconds=term.seconds {
                    setting.tick(100+Double(seconds)-0.25)
                    check(setting.active && setting.trial == (term == .trial),"Temporary setting duration")
                    setting.tick(100+Double(seconds))
                } else {
                    setting.tick(999_999)
                    check(setting.session == (term == .session),"No implicit timer")
                    setting.stop()
                    if term == .keep {setting.restore()}
                }
                check(fake.value == .off && setting.undo==nil && !setting.active,"Restore original")
            }
            let demo=make(option)
            demo.refresh();demo.adjust(from:.off,to:.on,term:.trial,now:1)
            let count=fake.writes
            demo.acceptTrial(.session,now:6)
            check(demo.session && !demo.trial && fake.writes==count,"Pin preview without writing twice")
            demo.stop()
            demo.adjust(from:.off,to:.on,term:.trial,now:10)
            demo.acceptTrial(.session,now:40)
            check(fake.value == .off && !demo.active,"Late confirmation cannot prolong preview")
            demo.adjust(from:.off,to:.on,term:.trial,now:10)
            fake.value = .off
            demo.acceptTrial(.session,now:15)
            check(demo.outcome == .external && !demo.active && demo.undo==nil,"External change wins during trial")
        }
        for choice in [PreferenceChoice.tracking,.ordering] {
            var writes=0
            let interrupted=SystemToggle(choice,defaults:memory,probe:fake.probe,save:{from,to in
                writes+=1
                let result=fake.change(from,to)
                return writes==1 ? false:result
            })
            interrupted.refresh()
            interrupted.adjust(from:.off,to:.on,term:.trial,now:10)
            check(interrupted.active && interrupted.outcome == .failed && fake.value == .on,
                  "Maintain a timer after an unacknowledged but applied write")
            interrupted.acceptTrial(.session,now:19)
            check(interrupted.trial && !interrupted.session,"An unconfirmed trial cannot become a session")
            interrupted.tick(40)
            check(interrupted.outcome == .restored && fake.value == .off && writes==2 && !interrupted.active,
                  "Restore unconfirmed temporary settings exactly once")
            let change=make(choice)
            change.refresh()
            change.adjust(from:.off,to:.on,term:.session,now:90)
            fake.value = .denied
            change.stop()
            check(change.awaitingRecovery && !change.canRestore && !change.active,
                "Surface a recovery request while the driver cannot be read")
            let restored=make(choice)
            fake.value = .off
            restored.refresh()
            check(restored.outcome == .external && restored.undo==nil && fake.value == .off,
                  "Drop stale marker without overwriting an outside change on relaunch")
        }
        memory.set(try? JSONEncoder().encode(ReversibleToggle(before:.denied,after:.off)),forKey:PreferenceChoice.tracking.key)
        check(make(.tracking).undo==nil,"Reject invalid preference records")
        memory.set(Data(repeating:1,count:512),forKey:PreferenceChoice.ordering.key)
        check(make(.ordering).undo==nil,"Reject oversized preference record")
    }
    private func wheelOptionsTests() {
        for chord in MiddleChord.allCases {
            var profile=WheelProfile()
            profile.middleChord=chord;profile.wheel=false
            let expected:CGEventMask=chord == .off ? 0:[CGEventType.leftMouseDown,.leftMouseDragged,.leftMouseUp]
                .reduce(0){$0 | (CGEventMask(1)<<$1.rawValue)}
            check(profile.mask==expected,"Physical left press, movement only while held, and release")
            var pair=MiddlePair()
            for other in MiddleChord.allCases {
                check(pair.begin(chord,flags:other.flags)==(chord != .off && chord==other),"Exact modifier match")
            }
            guard chord != .off else {continue}
            check(pair.begin(chord,flags:chord.flags),"Arm middle pair")
            let point=CGPoint(x:120,y:25)
            let pairs:[(CGEventType,CGEventType)]=[(.leftMouseDown,.otherMouseDown),(.leftMouseDragged,.otherMouseDragged),(.leftMouseUp,.otherMouseUp)]
            for (input,output) in pairs {
                guard let event=CGEvent(mouseEventSource:nil,mouseType:input,mouseCursorPosition:point,mouseButton:.left) else {
                    check(false,"Construct isolated mouse event");continue
                }
                event.flags=input == .leftMouseDown ? chord.flags:[]
                check(pair.convert(event) && event.type==output,"Rewrite in place, no post")
                check(event.getIntegerValueField(.mouseEventButtonNumber)==2 && event.location==point,"No pointer movement")
                check(event.flags.intersection(chord.flags).isEmpty,"Strip configured modifiers")
            }
            check(!pair.down,"End chord exactly on up")
        }
        check(ZoomCommands.bundles.contains("com.apple.Preview") && !ZoomCommands.bundles.contains("com.apple.Preview.evil"),"Exact bundle match")
        check(ZoomCommands.title("Увеличить",increase:true) && !ZoomCommands.title("Увеличить",increase:false),"Direction check")
        check(!ZoomCommands.title("Увеличить размер шрифта",increase:true) && !ZoomCommands.title("Zoom In…",increase:true),"Do not press approximate matches")
        for flags in -1..<16 {
            check((ZoomCommands.shortcut("=",flags:flags) != nil)==(flags==0 || flags==1),"No unrelated modifiers")
            check(ZoomCommands.shortcut("q",flags:flags)==nil,"No unrelated command")
        }
        for chord in ZoomChord.allCases {
            for rate in ZoomRate.allCases {
                for reverse in [true,false] {
                    var route=ZoomMotion(),profile=WheelProfile()
                    profile.zoom=true;profile.zoomRate=rate;profile.zoomChord=chord;profile.zoomReversed=reverse
                    func input(_ now:Double,_ y:Int64=1,_ x:Int64=0,_ phase:Int64=0,_ momentum:Int64=0,
                               ok:Bool=true,pid:pid_t=191,flags:CGEventFlags?=nil)->ZoomMotion.Decision {
                        route.route(pid:pid,time:now,flags:flags ?? chord.flags,continuous:phase != 0 || momentum != 0,
                                    phase:phase,momentum:momentum,x:x,y:y,profile:profile,permitted:ok)
                    }
                    check(input(2,ok:false) == .pass && input(2,flags:[]) == .pass,"Unmatched or unmodified scroll passes through")
                    check(input(2) == .step(!reverse),"First zoom")
                    check(input(2.01) == .absorb && input(2.01,-1) == .step(reverse),"Throttle repeated input but permit direction changes")
                    check(input(2.02,-1,pid:192) == .step(reverse),"App change resets prior throttling")
                    check(input(2.03,20,1,1) == .pass,"Trackpad opt-in")
                    profile.trackpadZoom=true
                    check(input(3,30,40,1) == .pass,"Leave horizontal swipe intact")
                    check(input(3.1,10,1,1) == .absorb,"Start accumulating")
                    check(input(3.11,Int64(rate.rawValue)-10,0,2) == .step(!reverse),"Reach exact threshold")
                    check(input(3.2,0,0,4) == .absorb,"Consume end of handled gesture")
                    check(input(3.21,100,0,0,1) == .absorb && input(3.3,1,0,0,3) == .absorb,"Momentum never changes zoom")
                    check(input(3.31,10,0,0,1) == .pass,"Do not swallow unrelated inertial tails")
                    check(input(4,.min,.max,1) == .pass && input(.nan) == .pass,"Oversized and invalid input")
                }
            }
        }
    }
    private func groupTests() {
        var roster=QuitRoster<Int>()
        var letters=[Int]()
        let submit:(inout QuitRoster<Int>,UUID,Double)->Void={r,id,now in
            r.submit(id,at:now,allowed:{$0>0},send:{letters.append($0);return $0 != 4})
        }
        roster.prepare(at:10)
        check(roster.review==nil,"No empty quit group")
        for i in [1,1,2,3,4,5,6,7,8] {roster.add(i)}
        check(roster.chosen==[1,2,3,4,5,6],"Quit group uses up to six unique choices")
        roster.prepare(at:3)
        guard let original=roster.review else {check(false,"Group summary");return}
        roster.remove(3)
        submit(&roster,original.id,6)
        check(letters.isEmpty && roster.review==nil,"Selection edits invalidate outstanding quit request")
        roster.prepare(at:8)
        submit(&roster,roster.review!.id,68)
        check(letters.isEmpty && roster.message?.sent==0,"Confirmation expires after one minute")
        roster.prepare(at:20)
        let fresh=roster.review!.id
        submit(&roster,UUID(),21)
        check(letters.isEmpty,"Unknown group ID cannot submit")
        submit(&roster,fresh,22)
        check(letters==[1,2,4,5,6] && roster.message?.sent==4 && roster.message?.total==5,"Report sent counts without claiming exit")
        submit(&roster,fresh,23)
        check(letters.count==5,"A confirmation can be used once only")
        roster.add(9);roster.add(-1)
        roster.prepare(at:80)
        submit(&roster,roster.review!.id,81)
        check(letters.count==5 && roster.message?.sent==0,"Changed identities prevent dispatch")
        roster.prepare(at:90)
        let stale=roster.review!.id
        roster.clear()
        submit(&roster,stale,90)
        check(letters.count==5 && roster.chosen.isEmpty && roster.message==nil,"Discard pending requests at session end")
    }
    private func driveTests() async {
        let sensor=DriveHealth()
        final class Focus {var active=false}
        let focus=Focus()
        sensor.run(isActive:{focus.active},sample:{preconditionFailure("Inactive read")})
        check(!sensor.busy && sensor.value==nil,"Inactive window does not request SMART")
        focus.active=true
        let gate=DispatchSemaphore(value:0)
        sensor.run(isActive:{focus.active},sample:{
            _=gate.wait(timeout:.now()+2)
            return DeviceVitals(diskPowerOnHours:15)
        })
        check(sensor.busy,"One drive request in flight")
        sensor.run(isActive:{true},sample:{preconditionFailure("Concurrent read")})
        focus.active=false
        gate.signal()
        for _ in 0..<100 where sensor.busy {try? await Task.sleep(for:.milliseconds(10))}
        check(!sensor.busy && sensor.measured==nil && sensor.value==nil,"Drop reply after focus loss")
        focus.active=true
        let pause=DispatchSemaphore(value:0)
        sensor.run(isActive:{focus.active},sample:{
            _=pause.wait(timeout:.now()+2)
            return DeviceVitals(diskPowerOnHours:19)
        })
        sensor.clear()
        check(!sensor.busy && sensor.measured==nil,"Cancellation clears the previous request")
        sensor.run(isActive:{focus.active},sample:{DeviceVitals(diskPowerOnHours:21)})
        for _ in 0..<100 where sensor.busy {try? await Task.sleep(for:.milliseconds(10))}
        pause.signal()
        try? await Task.sleep(for:.milliseconds(60))
        check(sensor.value?.diskPowerOnHours==21 && sensor.measured != nil,"Earlier request cannot replace latest reading")
        sensor.clear()
        check(sensor.value==nil && sensor.measured==nil && !sensor.busy,"Leave summary with no cached drive reading")
    }

    private func run() async {
        await driveTests()
        groupTests()
        reversibleTests()
        check(HistoryMenu.supports("com.apple.finder") && HistoryMenu.supports("com.apple.Safari") && !HistoryMenu.supports(nil) && !HistoryMenu.supports("com.apple.Terminal"),"History menu application boundary")
        check(HistoryMenu.root("Переход",finder:true) && HistoryMenu.root("History",finder:false) && !HistoryMenu.root("File",finder:false),"Allowed menu roots only")
        for back in [false,true] {
            check(HistoryMenu.key(back ? "[":"]",code:nil,modifiers:0,back:back) && HistoryMenu.key(nil,code:back ? 33:30,modifiers:0,back:back),"Physical or symbolic bracket")
            check(!HistoryMenu.key(back ? "[":"]",code:12,modifiers:0,back:back) && !HistoryMenu.key(nil,code:back ? 33:30,modifiers:1,back:back),"Reject unrelated commands")
            check(HistoryMenu.valid(back ? "Назад":"Вперёд",back:back) && !HistoryMenu.valid("Delete",back:back),"Only exact bilingual menu labels")
        }
        let desk=ConsoleModel()
        check(!desk.busy && !desk.polling,"All helpers start inactive")
        desk.needsActivation=true
        check(desk.readingHint != nil && !desk.polling,"Inactive window gives an actionable hint without polling")
        desk.cancelStart()
        check(desk.readingHint==nil && !desk.requestingFocus,"Cancel pending sensor start clears activation hint")
        check(planetOwnedApp(-1)==0 && planetOwnedApp(0)==0 && planetOwnedApp(1)==0,"No synthetic PID, kernel or launchd targets")
        check(!desk.mixer.active && desk.mixer.chosen==nil && Mixer.capacity==3,"Mixer opt-in and limited")
        if #available(macOS 14.2,*) {
            let config=MixHardware.configuration(8731)
            check(config.processes == [8731] && !config.isExclusive && config.isPrivate &&
                  config.muteBehavior == .mutedWhenTapped,"Private, inclusive single process tap recipe")
            if #available(macOS 26,*) {check(!config.isProcessRestoreEnabled,"Never follow relaunch")}
            let recipe=MixHardware.recipe(tapUID:"TEST")
            let taps=recipe[kAudioAggregateDeviceTapListKey] as? [[String:Any]]
            check(recipe[kAudioAggregateDeviceIsPrivateKey] as? Bool==true &&
                  recipe[kAudioAggregateDeviceSubDeviceListKey]==nil && taps?.count==1 &&
                  taps?.first?[kAudioSubTapUIDKey] as? String=="TEST","Aggregate contains one tap and no microphone")
            check(MixHardware.object(for:0)==nil && MixHardware.object(for:getpid())==nil,"Ignore self and kernel before Core Audio lookup")
            var frame=AudioStreamBasicDescription()
            frame.mSampleRate=48000;frame.mFormatID=kAudioFormatLinearPCM
            frame.mFormatFlags=kAudioFormatFlagIsFloat;frame.mBitsPerChannel=32
            frame.mBytesPerFrame=8;frame.mChannelsPerFrame=2
            check(MixHardware.compatible(frame),"Interleaved stereo Float32")
            frame.mFormatFlags |= kAudioFormatFlagIsNonInterleaved
            check(!MixHardware.compatible(frame),"Invalid stereo stride blocked")
            frame.mBytesPerFrame=4
            check(MixHardware.compatible(frame),"Planar Float32")
            for rate in [0.0,Double.nan,Double.infinity,22050,192000] {
                frame.mSampleRate=rate
                check(!MixHardware.compatible(frame),"Reject incompatible sample rate")
            }
        }
        check(!desk.headset.live && desk.headset.pending==nil && desk.headset.target==nil,"Bluetooth rule off without device lookup")
        let fixture="00-A1-B2-C3-D4-E5"
        check(SleepOutput.canonical("00:a1:b2:c3:d4:e5:output")==fixture && SleepOutput.canonical(fixture)==fixture,
              "Normalize exact Bluetooth output UID")
        for broken in ["",fixture+":input",fixture+"extra","000011112222","00-00-00-00-00-00",
                       "FF:FF:FF:FF:FF:FF","00:A1:B2:C3:D4-G5","00:A1:B2:C3:D4:E5:output:output"] {
            check(SleepOutput.canonical(broken)==nil,"Reject ambiguous device identity")
        }
        for minor:UInt32 in 0..<64 {
            check(SleepOutput.supported(major:4,minor:minor)==[1,2,6].contains(minor),"Only audio headset classes")
            check(!SleepOutput.supported(major:5,minor:minor),"Exclude all keyboards and pointing devices")
        }
        let start=ContinuousClock.now
        for limit in SleepBudget.Limit.allCases {
            var budget=SleepBudget(limit,now:start)
            check(budget.minutes(start)==60*limit.hours,"Show accurate limit")
            for idx in 0..<limit.rawValue {
                let step=start.advanced(by:.seconds(idx*2+1))
                check(budget.take(step),"Take first eligible sleep")
                check(!budget.take(step) && budget.attempts==limit.rawValue-idx-1,"Suppress duplicate notification before wake")
                budget.wake()
            }
            check(!budget.take(start.advanced(by:.seconds(60))),"Limit exhausted")
            var expires=SleepBudget(limit,now:start)
            let end=start.advanced(by:.seconds(3600*limit.hours))
            check(expires.minutes(end.advanced(by:.nanoseconds(-1)))==1 && expires.minutes(end)==0,"Closing boundary")
            check(!expires.take(end),"No action after deadline including sleep time")
        }
        for active in [nil,0,1,2,UInt32.max] as [UInt32?] {
            for idle in [nil,true,false] as [Bool?] {
                let reason=HeadsetOutcome.barrier(output:active,inputIdle:idle)
                check((reason==nil)==(active==0 && idle==true),"Both audio routes must have verified idle status")
                if let reason {check(reason != .requested && !reason.label(true).isEmpty,"Skip and show a useful reason")}
            }
        }
        check(HeadsetOutcome.barrier(output:1,inputIdle:true) == .outputBusy &&
              HeadsetOutcome.barrier(output:0,inputIdle:false) == .inputBusy,"Distinguish playback and microphone")
        let headset=SleepOutput(output:183,label:"Test",address:fixture)
        check(headset.sameHeadset(SleepOutput(output:221,label:"Test",address:fixture)),"Audio device IDs can change after reconnection")
        check(!headset.sameHeadset(SleepOutput(output:183,label:"Test",address:"22-22-22-22-22-22")),"No reuse after device change")
        check(!headset.sameHeadset(SleepOutput(output:183,label:"Other",address:fixture)),"Headset label changed")
        desk.headset.sleep()
        check(!desk.headset.live,"No device action without a rule")
        let me=getpid()
        check(planetOwnedApp(me) == 1,"Ownership probe on this test executable")
        var ram:UInt64=0;var threads:Int32=0
        check(planetAppUsage(me,&ram,&threads)==1 && ram>0 && threads>0,"Read process memory and threads for self")
        let a=YSKBoundPort(number:3456,family:4)
        let b=YSKBoundPort(number:3456,family:6)
        let c=YSKBoundPort(number:7800,family:4)
        let sample=BoundPort.list([b,a,a,b][...])
        check(sample?.map(\.family)==[4,6],"Split address families without duplicate rows")
        check(BoundPort.list([YSKBoundPort(number:0,family:4)][...])==nil,"Ignore port zero")
        check(BoundPort.list([YSKBoundPort(number:1,family:7)][...])==nil,"No unknown families")
        check(BoundPort.list([YSKBoundPort](repeating:a,count:129)[...])==nil,"Reject oversized snapshot")
        let updated=BoundPort.list([c,b][...]) ?? []
        check(PortDelta.compare(sample,to:updated,filter:"").map(\.change)==[.missing,.retained,.added],"Compare distinct manual snapshots")
        check(PortDelta.compare(sample,to:updated,filter:"78").map(\.change)==[.added],"Number prefix")
        check(PortDelta.compare(nil,to:updated,filter:"").allSatisfy{$0.change == .present},"No false baseline")
        for family in PortDelta.Family.allCases {
            for prefix in ["","3","3456","780","78000","x"] {
                for only in [false,true] {
                    let wanted=PortDelta.compare(sample,to:updated,filter:prefix).filter { row in
                        (family == .both || row.id.family==family.rawValue) && (!only || row.change != .retained)
                    }
                    check(PortDelta.compare(sample,to:updated,filter:prefix,family:family,changesOnly:only)==wanted,
                          "Family filter composes with number prefix and changed rows")
                }
            }
        }
        check(PortDelta.compare(nil,to:updated,filter:"",changesOnly:true).count==2,"Ignore changed-only without baseline")
        desk.inspector.filter="56";desk.inspector.family = .v6;desk.inspector.changesOnly=true
        desk.inspector.select(nil)
        check(desk.inspector.filter.isEmpty && desk.inspector.family == .both && !desk.inspector.changesOnly,
              "No stale filters on process switch")
        var ports=[YSKBoundPort](repeating:YSKBoundPort(),count:12)
        let result=ports.withUnsafeMutableBufferPointer{planetListeningPorts(me,$0.baseAddress,UInt32($0.count))}
        check(result==0,"Self has no TCP listeners")
        check(planetListeningPorts(1,&ports,12)==(-1),"Disallow launchd")
        check(planetListeningPorts(me,&ports,129)==(-1) && planetListeningPorts(me,nil,5)==(-1),"Enforce buffer bounds")
        check(LocalApplication(NSRunningApplication.current)==nil,"Never select this program for process actions")
        check(!desk.inspector.canForce && desk.rules.pending==nil,"Force and scheduled exits disarmed")
        let play=(16<<16) | (10<<8)
        for group in 0...16 {
            for code in 0...26 {
                var signal=PlaySignal()
                signal.record(subtype:group,data:(code<<16) | (10<<8),stamp:100.0,now:100.1,started:90.0)
                check((signal.instant != nil)==(group==8 && code==16),"Only the play key system down signal")
            }
        }
        var signal=PlaySignal()
        for bad in [play+1,play+256,play-256,-1,Int.max] {
            signal.record(subtype:8,data:bad,stamp:8,now:8.1,started:7)
            check(signal.instant==nil,"Ignore other signals, releases and repeats")
        }
        for stamp in [Double.nan,-1,6.99,7.5,8.2,Double.infinity] {
            signal.record(subtype:8,data:play,stamp:stamp,now:8.1,started:7)
            check(signal.instant==nil,"No stale, implausible or future events")
        }
        for age in [-1,Double.nan,0.2,0.5,0.9,1.0,1.13,Double.infinity] {
            signal.record(subtype:8,data:play,stamp:8,now:8.1,started:7)
            check(signal.take(now:9,launchAge:age)==((0...1.12).contains(age)),"Launch follows a recent signal")
            check(!signal.take(now:9,launchAge:0),"Each hint at most once")
        }
        signal.record(subtype:8,data:play,stamp:8,now:8.1,started:7)
        signal.expire(at:10.001)
        check(signal.instant==nil,"Discard hint after two seconds")
        for p in MusicPolicy.allCases {
            check(p.accepts(active:true,correlated:true)==(p == .anyLaunch),"Keep active player unless explicitly requested")
            check(p.accepts(active:false,correlated:false)==(p != .play),"Respect missing play event")
        }
        desk.rules.armMusic(seconds:600,policy:.play)
        check(desk.rules.musicDeadline==0 && desk.rules.refused,"Missing observer never falls back to all launches")
        desk.rules.armMusic(seconds:600,policy:.background)
        check(desk.rules.musicDeadline>0 && desk.rules.policy == .background,"Allow explicit background-only mode")
        check(!desk.rules.musicSkipped && !desk.rules.sent && desk.rules.pending==nil,"Arming never requests a quit")
        desk.rules.stop()
        check(desk.rules.musicDeadline==0 && !desk.rules.sawPlay && !desk.rules.musicSkipped,"Stop and discard media state")
        check(!desk.hover.gallery.shown && !desk.hover.gallery.thumbnails && desk.hover.photoApp==nil,"No capture at launch")
        if let defaults=UserDefaults(suiteName:"ysklanet.windowlang.test."+UUID().uuidString) {
            check(ConsoleModel.usesRussian(defaults,locales:["ru-RU"]),"First launch uses Mac language")
            defaults.set("en",forKey:ConsoleModel.localeKey)
            check(!ConsoleModel.usesRussian(defaults,locales:["ru-RU"]),"Explicit English wins")
            defaults.set("ru",forKey:ConsoleModel.localeKey)
            check(ConsoleModel.usesRussian(defaults,locales:["en-US"]),"Explicit Russian wins")
            defaults.removeObject(forKey:ConsoleModel.localeKey)
        }
        for choice in InterfaceFace.allCases {
            let ct=choice.resolved(20,675)
            let set=CTFontCopyCharacterSet(ct)
            check([0x0451,0x0429,0x0419,0x2116].allSatisfy{CFCharacterSetIsCharacterMember(set,UInt16($0))},
                  "Helper Cyrillic · \(choice.family)")
        }
        for face in PlanetType.allCases {
            for weight in [400,525,650,700] {
                guard let ct=face.face(15,weight:weight) else {check(false,"Face \(face)");continue}
                let set=CTFontCopyCharacterSet(ct)
                check((CTFontCopyFamilyName(ct) as String).replacingOccurrences(of:" ",with:"")==face.rawValue,"Family \(face)")
                check(CFCharacterSetIsCharacterMember(set,0x0416)==(face != .mark),"Cyrillic \(face)")
                let variation=CTFontCopyVariation(ct) as? [NSNumber:NSNumber]
                let axes=CTFontCopyVariationAxes(ct) as? [[String:Any]]
                let axis=axes?.first {($0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber)?.intValue==0x77676874}
                let standard=(axis?[kCTFontVariationAxisDefaultValueKey as String] as? NSNumber)?.intValue
                let actual=variation?[NSNumber(value:0x77676874)]?.intValue ?? standard
                check(actual==weight,"Weight \(face) \(weight)")
            }
        }
        let noKeys:[CGEventType]=[.keyDown,.keyUp,.flagsChanged,.mouseMoved,.leftMouseDragged,.rightMouseDown]
        for wheel in [true,false] {for zoom in [true,false] {for debounce in [0,25,55] {
            for middle in WheelButtonAction.allCases {
                let profile=WheelProfile(bounce:debounce,wheel:wheel,zoom:zoom,middle:middle)
                func matches(_ type:CGEventType)->Bool {profile.mask & (1 << type.rawValue) != 0}
                check(noKeys.allSatisfy{!matches($0)},"No keyboard or movement in event subscription")
                check(matches(.scrollWheel)==(wheel || zoom),"Wheel event scope")
                check(matches(.leftMouseDown)==(debounce>0) && matches(.leftMouseDown)==matches(.leftMouseUp),"Debounce pairs")
                check(matches(.otherMouseDown)==(middle != .standard) && matches(.otherMouseDown)==matches(.otherMouseUp),"Side button pairs")
                check(profile.action(2)==middle && profile.action(5) == .standard && profile.action(0) == .standard,"Button boundaries")
            }
        }}}
        wheelOptionsTests()
        var exclusions=WheelExceptions()
        for bad in [nil, "", "../", "com.foo\n", "a b", String(repeating:"A",count:256)] as [String?] {
            check(!exclusions.canAdd(bad),"Invalid bundle cannot silently change exclusion scope")
        }
        exclusions.add("COM.Example.Mixed",name:"One")
        exclusions.add("com.example.MIXED",name:"Another")
        check(exclusions.list.count==1 && !WheelExceptions.accepts("Com.Example.Mixed",omitting:exclusions.ids),
              "Exclusion ignores case, duplicates and process relaunch")
        check(WheelExceptions.accepts("com.example.mixed-suffix",omitting:exclusions.ids) &&
              !WheelExceptions.accepts(nil,omitting:exclusions.ids) && WheelExceptions.accepts(nil,omitting:[]),
              "Match whole bundle only and leave unknown apps unaffected by an exclusion rule")
        for i in 0..<18 {exclusions.add("org.example.\(i)",name:"Sample \(i)")}
        let previous=exclusions.ids
        exclusions.remove("com.example.mixed")
        check(exclusions.list.count==7 && previous.count==8 && previous.contains("com.example.mixed") &&
              !exclusions.ids.contains("com.example.mixed"),"A running session freezes a bounded exclusion set")
        for pid:pid_t in [2,18,65536,Int32.max] {
            check(WheelExceptions.matchesTarget(0,front:pid) && WheelExceptions.matchesTarget(Int64(pid),front:pid) &&
                  !WheelExceptions.matchesTarget(Int64(pid)+1,front:pid) && !WheelExceptions.matchesTarget(-1,front:pid),
                  "Do not affect events known to be destined to a different process")
        }
        var cooling=CoolingRecord()
        check(FanSnapshot(count:-3,values:[]) == .unavailable,"Unavailable sensor")
        check(FanSnapshot(count:0,values:[]) == .passive,"No fans")
        check(FanSnapshot(count:3,values:Array(repeating:1,count:6)) == .unavailable,"Unknown assembly")
        check(FanSnapshot(count:2,values:[0,1,2]) == .unavailable,"Truncated sensor payload")
        check(FanSnapshot(count:1,values:[-1,1499,5000,0,0,0]) == .unavailable,"No fake zero")
        let idle=FanIndicator(0,read:0,lower:1499,upper:5348)
        check(idle.rpm==0 && idle.fraction==0 && idle.maximum==5348,"Idle fan below spin range")
        check(FanIndicator(0,read:9200,lower:.max,upper:.min).maximum==nil,"Impossible range discarded")
        for i in 1...400 {
            cooling.append(.init(count:2,values:[Int32(i),1499,5348,-1,1499,5776]))
            check(cooling.samples.count==min(60,i) && cooling.peak(0)==i && cooling.peak(1)==nil,"Bounded tachometer history")
        }
        check(cooling.history(0).first==341,"Expired readings removed")
        cooling.append(.init(count:1,values:[25,0,0,0,0,0]))
        check(cooling.samples.count==1 && cooling.peak(1)==nil,"Sensor change resets graph")
        cooling.append(.unavailable)
        check(cooling.samples.isEmpty && cooling.marks.isEmpty,"No stale values")
        let fanStart=Date(timeIntervalSince1970:1_800_000_000)
        let stoppedReading=FanSnapshot(count:2,values:[0,1499,5348,-1,1499,5776])
        let activeReading=FanSnapshot(count:2,values:[1000,1499,5348,2569,1499,5776])
        cooling.append(stoppedReading,at:fanStart)
        cooling.append(activeReading,at:fanStart.addingTimeInterval(3))
        cooling.append(activeReading,at:fanStart.addingTimeInterval(16))
        check(cooling.mean(0)==667 && cooling.mean(1)==2569 && cooling.peak(1)==2569,
              "Observed means include true zero and skip missing sensors")
        check(cooling.x(0)==0 && cooling.x(1)==3.0/16.0 && cooling.x(2)==1 && cooling.duration==16,
              "Timestamp scales are not sample indices")
        check(!cooling.connected(0) && cooling.connected(1) && !cooling.connected(2) &&
              !cooling.connected(-1) && !cooling.connected(3),"Leave a gap after delayed samples")
        cooling.append(stoppedReading,at:fanStart)
        check(cooling.duration==0 && cooling.samples.count==1 && cooling.mean(1)==nil,"Reverse clock clears history")
        cooling.append(activeReading,at:fanStart.addingTimeInterval(601))
        check(cooling.marks.count==1 && cooling.x(0)==1,"New sensing session after a long break")
        cooling.append(stoppedReading,at:Date(timeIntervalSinceReferenceDate:.nan))
        check(cooling.last==nil && cooling.samples.isEmpty,"Invalid clock clears readings safely")
        for idx in 0..<240 {
            cooling.append(idx.isMultiple(of:2) ? stoppedReading:activeReading,at:fanStart.addingTimeInterval(Double(idx*3)))
        }
        check(cooling.samples.count==60 && cooling.marks.count==60 && cooling.duration==177 &&
              cooling.mean(0)==500 && cooling.history(1).compactMap{$0}.count==30,"Time and temperature-independent sample windows stay aligned")
        for p in ConsolePage.allCases {
            check(!p.name(true).isEmpty && !p.name(false).isEmpty,"Translation \(p)")
            check(NSImage(systemSymbolName:p.symbol,accessibilityDescription:nil) != nil,"Symbol \(p)")
        }
        let screen=NSScreen.screens.first!
        let win=NSWindow(contentRect:NSRect(x:screen.frame.maxX+5500,y:0,width:906,height:688),
                         styleMask:[.borderless],backing:.buffered,defer:false)
        let view=NSHostingView(rootView:ControlDesk(desk:desk).preferredColorScheme(.dark))
        view.sizingOptions=[]
        win.contentView=view
        win.orderFrontRegardless()
        try? await Task.sleep(for:.milliseconds(220))
        for (ru,width,height,prefix) in [(true,906,688,""),(true,780,554,"small-"),(false,780,554,"en-")] {
            desk.ru=ru
            win.setFrame(NSRect(x:screen.frame.maxX+5500,y:0,width:CGFloat(width),height:CGFloat(height)),display:true)
            for (index,page) in (ConsolePage.allCases+[.arrange]).enumerated() {
                desk.summaryShown=false
                desk.pausedReadings=false
                if index == ConsolePage.allCases.count {
                    desk.summaryShown=true
                    try? await Task.sleep(for:.milliseconds(70))
                    let original=desk.page
                    desk.drive.run(isActive:{true},sample:{DeviceVitals(diskPowerOnHours:90)})
                    desk.traffic.start {
                        TrafficSnapshot(roster:[(72,"Fixture")],readings:[
                            72:TrafficCounts(tcp4:1,tcp6:0,udp4:0,udp6:0,links:["en0"],partial:false)
                        ])
                    }
                    for _ in 0..<100 where desk.drive.busy || desk.traffic.snapshot==nil {
                        try? await Task.sleep(for:.milliseconds(10))
                    }
                    check(desk.drive.value?.diskPowerOnHours==90 && desk.traffic.snapshot?.rows.count==1,"Summary fixture active")
                    NotificationCenter.default.post(name:NSApplication.didResignActiveNotification,object:NSApp)
                    check(desk.summaryShown && desk.page==original && desk.pausedReadings,"Focus loss keeps the selected summary open")
                    check(desk.drive.value==nil && desk.traffic.snapshot==nil && !desk.traffic.live,"Focus loss clears sensitive readings")
                    NotificationCenter.default.post(name:NSApplication.didBecomeActiveNotification,object:NSApp)
                    check(!desk.traffic.live && !desk.cooling.live && !desk.drive.busy && desk.readingHint != nil,"No implicit restart on return")
                } else {
                    desk.page=page
                }
                try? await Task.sleep(for:.milliseconds(180))
                view.layoutSubtreeIfNeeded();view.displayIfNeeded()
                let label="control-"+prefix+(desk.summaryShown ? "summary":page.rawValue)
                check(view.bounds.width==CGFloat(width) && view.bounds.height==CGFloat(height),"Frame \(label)")
                guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {check(false,label);continue}
                view.cacheDisplay(in:view.bounds,to:bitmap)
                guard let data=bitmap.representation(using:.png,properties:[:]) else {check(false,label);continue}
                do {
                    try data.write(to:URL(fileURLWithPath:".build/Previews/\(label).png"),options:.atomic)
                    check(data.count>5000,"Snapshot \(label)")
                } catch {check(false,"Write \(label)")}
            }
        }
        win.orderOut(nil)
        desk.clear()
        check(!desk.busy && desk.inspector.selection==nil && desk.sets.members.isEmpty,"No sessions after cleanup")
        print("\(errors.isEmpty ? "PASS":"FAIL") Companion: \(count) checks · \(errors.count) failures · \((ConsolePage.allCases.count+1)*3) native snapshots")
        exit(errors.isEmpty ? 0:1)
    }
}
