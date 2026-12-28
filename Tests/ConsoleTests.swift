import AppKit
import CoreAudio

private final class FakeHAL:Routing {
    var state=RouteList()
    var attempts=0
    var mutes=[Bool]()
    var accept=true
    func snapshot()->RouteList {state}
    func attempt(_ operation:RouteEdit,device:AudioRoute)->Bool {
        attempts+=1
        guard accept else {return false}
        if case .inputMute(let on)=operation {
            mutes.append(on)
            state.devices=state.devices.map {d in
                guard d.id==device.id else {return d}
                return AudioRoute(id:d.id,token:d.token,name:d.name,transport:d.transport,hasOutput:d.hasOutput,
                                  hasInput:d.hasInput,inputMuted:on,outputMuted:d.outputMuted,gain:d.gain)
            }
        }
        if operation == .select { state.output=device.id }
        if case .selectInput=operation {state.input=device.id}
        return true
    }
}

@MainActor
enum ConsoleTests {
    static func run(_ check:(Bool,String)->Void) async {
        let routes=SystemRouting().snapshot()
        print("  Read-only HAL probe. Outputs \(routes.outputs.count), default present \(routes.playing != nil), input mute support \(routes.mic?.inputMuted != nil), gain support \(routes.playing?.gain != nil)")
        check(Set(routes.devices.map(\.id)).count == routes.devices.count,"HAL route identities unique")
        check(routes.outputs.allSatisfy{ !$0.token.isEmpty && $0.hasOutput },"HAL output capability and opaque token")
        let hw=PeripheralDesk()
        hw.sample(now:1)
        _=hw.enumerate(routes,now:1)
        print("  Available GPU usage \(hw.gpu != nil), interface counters \(LinkTotals.read().interfaces.count), peripheral rows \(hw.list.count), with battery \(hw.list.filter{$0.percent != nil}.count)")
        let sw=AppSwitcher()
        sw.refresh()
        check(sw.choices.allSatisfy{$0.id>1 && $0.owner != .current && $0.owner.activationPolicy == .regular},"Switcher excludes self and system agents")
        print("  Visible app choices \(sw.choices.count). No external activation, hide or quit in this test.")
        let start=LinkTotals(interfaces:["en0":.init(received:101,sent:80)])
        let end=LinkTotals(interfaces:["en0":.init(received:501,sent:100),"en1":.init(received:800,sent:30)])
        check(end.rates(since:start,seconds:2)==[200,10],"Aggregate counter deltas exclude new links")
        check(start.rates(since:end,seconds:2)==nil && end.rates(since:start,seconds:0)==nil,"No fictional transfer on counter reset")
        check(Accessory.level(-1)==nil && Accessory.level(75,150)==50 && Accessory.level(101)==nil,"Battery bounds")
        let d=Accessory(id:"1",name:"Test",kind:.powered,percent:18)
        let low=Accessory(id:"1",name:"Test",kind:.powered,percent:15)
        hw.alerts=true
        check(!hw.updateSnapshot([d],now:1),"Initial snapshot is silent")
        check(hw.updateSnapshot([low],now:2) && hw.event == .low(low),"Low battery threshold crossed")
        check(!hw.updateSnapshot([low],now:3),"No repeated battery alert")
        hw.expire(now:12)
        check(hw.event==nil,"Accessory banner timeout")
        check(hw.updateSnapshot([],now:13) && hw.event == .left(low),"Peripheral removal")
        check(hw.updateSnapshot([d],now:14) && hw.event == .joined(d),"Peripheral connection")
        hw.alerts=false
        check(hw.event==nil && !hw.updateSnapshot([],now:15),"Accessory opt-out")
        let speaker=AudioRoute(id:10,token:"speaker",name:"Speaker",transport:kAudioDeviceTransportTypeBuiltIn,hasOutput:true,hasInput:false,inputMuted:nil,outputMuted:false,gain:0.3)
        let phones=AudioRoute(id:20,token:"phones",name:"Headset",transport:kAudioDeviceTransportTypeBluetooth,hasOutput:true,hasInput:true,inputMuted:false,outputMuted:nil,gain:nil)
        let fake=FakeHAL()
        fake.state=RouteList(devices:[speaker],output:10,input:0)
        let audio=SoundDesk(fake)
        audio.refresh()
        audio.prefer(phones)
        fake.state.devices.append(phones)
        audio.refresh(allowRoute:true)
        check(!audio.onConnect && fake.attempts==0,"No default routing side effects")
        audio.onConnect=true
        audio.refresh(allowRoute:true)
        check(fake.attempts==0,"A connected priority never forces a manual route back")
        fake.state.devices=[speaker]
        audio.refresh(allowRoute:true)
        fake.state.devices=[speaker,phones]
        audio.refresh(allowRoute:true)
        try? await Task.sleep(for:.milliseconds(340))
        check(fake.attempts==1 && audio.routes.output==20 && audio.previous=="speaker" && !audio.pending,"Priority arrival with readback")
        audio.undo()
        try? await Task.sleep(for:.milliseconds(340))
        check(fake.attempts==2 && audio.routes.output==10,"Rollback restores last available output")
        audio.apply(.gain(.nan),to:speaker)
        audio.apply(.gain(1.5),to:speaker)
        audio.apply(.inputMute(true),to:phones)
        check(fake.attempts==2,"Reject invalid volume and stale input")
        fake.accept=false
        audio.apply(.select,to:phones)
        check(audio.failed && fake.attempts==3 && !audio.pending,"Denied hardware route fails closed")
        fake.state.devices=[speaker]
        audio.apply(.select,to:phones)
        check(audio.failed && fake.attempts==3,"A disconnected device cannot be selected")
        audio.clearPreferences()
        check(audio.priorities.isEmpty && !audio.onConnect,"Reset opt-in route list")
        let mic=AudioRoute(id:40,token:"desk",name:"Mic",transport:kAudioDeviceTransportTypeUSB,hasOutput:false,hasInput:true,inputMuted:false,outputMuted:nil,gain:nil)
        let backup=AudioRoute(id:30,token:"backup",name:"Dock",transport:kAudioDeviceTransportTypeDisplayPort,hasOutput:true,hasInput:false,inputMuted:nil,outputMuted:nil,gain:nil)
        fake.accept=true
        fake.state=RouteList(devices:[speaker,phones,mic,backup],output:20,input:40)
        audio.refresh()
        audio.apply(.selectInput(previousID:1),to:phones)
        audio.apply(.selectInput(previousID:40),to:speaker)
        check(fake.attempts==3 && audio.failed,"Cannot change input from a stale confirmation or output-only selection")
        audio.apply(.selectInput(previousID:40),to:phones)
        try? await Task.sleep(for:.milliseconds(340))
        check(fake.attempts==4 && audio.previousInput=="desk" && audio.routes.input==20,"Input selection confirmed by readback")
        audio.apply(.selectInput(previousID:20),to:mic)
        try? await Task.sleep(for:.milliseconds(340))
        check(audio.routes.input==40 && audio.previousInput=="phones","Confirmed input undo")
        audio.prefer(phones);audio.prefer(backup);audio.onLoss=true
        fake.state=RouteList(devices:[speaker,mic,backup],output:10,input:40)
        audio.refresh(allowRoute:true)
        try? await Task.sleep(for:.milliseconds(340))
        check(audio.routes.output==30 && audio.routes.input==40 && audio.previous=="speaker","Opt-in disconnect fallback uses only an available favorite")
        audio.clearPreferences()
        check(!audio.onLoss && !audio.onConnect,"Reset both route behaviors")
        let micSystem=FakeHAL()
        micSystem.state=RouteList(devices:[mic,phones],output:20,input:40)
        let conference=SoundDesk(micSystem)
        conference.quietInput(expected:phones)
        check(micSystem.attempts==0 && conference.feedback() == .failed,"Stale compact input selection cannot mute another mic")
        conference.quietInput()
        check(micSystem.mutes==[true] && conference.feedback() == .checking,"One-way mute waits for hardware confirmation")
        try? await Task.sleep(for:.milliseconds(350))
        check(conference.feedback() == .muted && !conference.pending,"Mute icon only after readback")
        conference.quietInput()
        check(micSystem.attempts==1 && micSystem.mutes==[true] && conference.feedback() == .muted,"A second mute cannot enable a microphone")
        check(conference.feedback(at:.now.advanced(by:.seconds(5)))==nil,"Menu feedback expires")
        micSystem.state.input=20;conference.refresh()
        check(conference.feedback() == .failed,"A new input revokes mute confirmation")
        micSystem.state.devices=[mic,phones];micSystem.state.input=40;micSystem.accept=false
        conference.quietInput()
        check(conference.feedback() == .failed && micSystem.mutes==[true],"Denied mute does not show success")
        conference.stop()
        check(conference.feedback()==nil,"Mute notice clears at lock")
        for notice in [SoundDesk.MicFeedback.muted,.checking,.failed] {
            check(NSImage(systemSymbolName:notice.icon,accessibilityDescription:nil) != nil && !notice.label(true).isEmpty,"Mute feedback glyph")
        }
        let receipt=Bundle.main.url(forResource:"Windows",withExtension:"sha256")
        let fixture=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/YSKlanet Windows.app")
        print("  Sibling readable in current location: \(FileManager.default.isReadableFile(atPath:WindowCompanion.sibling.path)), sibling verified: \(WindowCompanion.verify(WindowCompanion.sibling,receipt:receipt))")
        check(WindowCompanion.verify(fixture,receipt:receipt),"Separate window utility pinned by executable, Info.plist and resource seal plus signature")
        check(!WindowCompanion.verify(fixture,receipt:Bundle.main.url(forResource:"Planet",withExtension:"png")),"Mismatched receipt blocks companion launch")
        check(!WindowCompanion.verify(WindowCompanion.sibling,receipt:nil),"Missing companion receipt blocks launch")
        if let receipt,let original=BoundedRead.bytes(receipt,limit:195),original.count==195 {
            let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            do {
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
                defer {try? FileManager.default.removeItem(at:folder)}
                let path=folder.appendingPathComponent("manifest.txt")
                for offset in [0,65,130] {
                    var wrong=original
                    wrong[offset]=wrong[offset]==48 ? 49:48
                    try wrong.write(to:path)
                    check(!WindowCompanion.verify(fixture,receipt:path),"A mismatch in each receipt line fails closed")
                }
                try original.prefix(130).write(to:path)
                check(!WindowCompanion.verify(fixture,receipt:path),"Old two-field receipt cannot launch the new companion")
                try original.write(to:path)
                let link=folder.appendingPathComponent("receipt-link.txt")
                try FileManager.default.createSymbolicLink(at:link,withDestinationURL:path)
                check(!WindowCompanion.verify(fixture,receipt:link),"Receipt must be a regular file")
                let mounted=folder.appendingPathComponent(WindowCompanion.name,isDirectory:true)
                try FileManager.default.copyItem(at:fixture,to:mounted)
                let icon=mounted.appendingPathComponent("Contents/Resources/Planet.icns")
                try Data("changed".utf8).write(to:icon,options:.atomic)
                check(!WindowCompanion.verify(mounted,receipt:path),"Altered helper resource is rejected by strict signature checks")
            } catch {check(false,"Could not run bundle seal tests")}
        } else {check(false,"Three-line application and resource receipt")}
    }
}
