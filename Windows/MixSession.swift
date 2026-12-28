import AppKit
import CoreAudio
import Observation

/// Resolve only the app a person picked. Do not enumerate system audio clients.
@available(macOS 14.2,*)
enum MixHardware {
    static let system=AudioObjectID(kAudioObjectSystemObject)
    static func address(_ selector:UInt32,_ scope:UInt32=kAudioObjectPropertyScopeGlobal)->AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector:selector,mScope:scope,mElement:kAudioObjectPropertyElementMain)
    }
    static func number(_ id:UInt32,_ selector:UInt32)->UInt32? {
        var request=address(selector)
        var size:UInt32=4
        var number:UInt32=0
        guard AudioObjectGetPropertyData(id,&request,0,nil,&size,&number)==noErr,size==4 else {return nil}
        return number
    }
    static var output:UInt32 {number(system,kAudioHardwarePropertyDefaultOutputDevice) ?? 0}
    static func object(for pid:pid_t)->UInt32? {
        guard pid>1,pid != getpid() else {return nil}
        var request=address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var length:UInt32=4, object:UInt32=0
        var process=pid
        guard AudioObjectGetPropertyData(system,&request,4,&process,&length,&object)==noErr,
              length==4,object>0,number(object,kAudioProcessPropertyPID)==UInt32(pid) else {return nil}
        return object
    }
    static func singleOutput(_ object:UInt32,_ device:UInt32)->Bool {
        var request=address(kAudioProcessPropertyDevices,kAudioObjectPropertyScopeOutput)
        var length:UInt32=0
        var actual:UInt32=0
        guard device>0,number(object,kAudioProcessPropertyIsRunningOutput)==1,
              AudioObjectGetPropertyDataSize(object,&request,0,nil,&length)==noErr,length==4,
              AudioObjectGetPropertyData(object,&request,0,nil,&length,&actual)==noErr,
              length==4,actual==device else {return false}
        return true
    }
    static func format(_ id:UInt32,tap:Bool)->AudioStreamBasicDescription? {
        var stream=AudioStreamBasicDescription()
        let bytes=UInt32(MemoryLayout.size(ofValue:stream))
        var size=bytes
        var query=tap ? address(kAudioTapPropertyFormat):address(kAudioDevicePropertyStreamFormat,kAudioObjectPropertyScopeInput)
        guard AudioObjectGetPropertyData(id,&query,0,nil,&size,&stream)==noErr,size==bytes,compatible(stream) else {return nil}
        return stream
    }
    static func compatible(_ stream:AudioStreamBasicDescription)->Bool {
        let f=stream.mFormatFlags
        let separate=f & kAudioFormatFlagIsNonInterleaved != 0
        return stream.mFormatID==kAudioFormatLinearPCM && f & kAudioFormatFlagIsFloat != 0 &&
          f & kAudioFormatFlagIsBigEndian == 0 && stream.mChannelsPerFrame==2 && stream.mBitsPerChannel==32 &&
          stream.mBytesPerFrame==(separate ? 4:8) && stream.mSampleRate.isFinite &&
          (44100...96000).contains(stream.mSampleRate)
    }
    static func recipe(tapUID:String)->[String:Any] {
        let source:[String:Any]=[kAudioSubTapUIDKey:tapUID,kAudioSubTapDriftCompensationKey:true]
        return [kAudioAggregateDeviceUIDKey:"studio.ysk.mix."+UUID().uuidString,
                kAudioAggregateDeviceNameKey:"YSKlanet · App Mix",
                kAudioAggregateDeviceIsPrivateKey:true,kAudioAggregateDeviceIsStackedKey:false,
                kAudioAggregateDeviceTapAutoStartKey:true,kAudioAggregateDeviceTapListKey:[source]]
    }
    static func configuration(_ object:UInt32)->CATapDescription {
        let tap=CATapDescription(stereoMixdownOfProcesses:[object])
        tap.name="YSKlanet · Session"
        tap.isExclusive=false
        tap.isPrivate=true
        tap.muteBehavior = .mutedWhenTapped
        if #available(macOS 26,*) {tap.isProcessRestoreEnabled=false}
        return tap
    }
}

enum MixIssue:Error {case unsupported, gone, noOutput, unavailable, format, timeout, route, interrupted}

@MainActor
final class MixSession {
    private var process:UInt32=0
    private var device:UInt32=0
    private var tapID:UInt32=0
    private var input:UInt32=0
    private var engine:OpaquePointer?
    private var ticks:(UInt32,UInt32)=(0,0)
    private var lastSound:Double=0
    private var lastActivity:Double=0
    private var errors:UInt32=0
    private var sampleRate:Double=0
    var peak:Int {Int(planetMixPeak(engine))}
    func adjust(_ value:Int) {planetMixGain(engine,Int32(clamping:value))}
    func play(_ app:LocalApplication,gain:Int) throws {
        guard #available(macOS 14.2,*) else {throw MixIssue.unsupported}
        guard engine==nil,tapID==0,app.available,app.launched != nil else {throw MixIssue.gone}
        device=MixHardware.output
        guard device != 0,let object=MixHardware.object(for:app.id),MixHardware.singleOutput(object,device)
        else {throw MixIssue.noOutput}
        process=object
        var success=false
        defer {if !success {stop()}}
        let request=MixHardware.configuration(object)
        guard app.available,MixHardware.object(for:app.id)==object,!request.isExclusive,request.isPrivate,
              request.processes == [object],AudioHardwareCreateProcessTap(request,&tapID)==noErr,tapID != 0
        else {throw MixIssue.unavailable}
        guard let format=MixHardware.format(tapID,tap:true) else {throw MixIssue.format}
        let options=MixHardware.recipe(tapUID:request.uuid.uuidString)
        guard AudioHardwareCreateAggregateDevice(options as CFDictionary,&input)==noErr,input != 0 else {throw MixIssue.unavailable}
        guard let stream=MixHardware.format(input,tap:false),stream.mSampleRate==format.mSampleRate else {throw MixIssue.format}
        sampleRate=format.mSampleRate
        guard app.available,MixHardware.object(for:app.id)==object,device==MixHardware.output,
              MixHardware.singleOutput(object,device) else {throw MixIssue.route}
        engine=planetMixStart(input,device,sampleRate,Int32(clamping:gain))
        guard engine != nil else {throw MixIssue.unavailable}
        guard app.available,MixHardware.object(for:app.id)==object,device==MixHardware.output else {throw MixIssue.route}
        lastActivity=ProcessInfo.processInfo.systemUptime
        lastSound=lastActivity
        success=true
    }
    func validate(_ app:LocalApplication,now:Double)->MixIssue? {
        guard #available(macOS 14.2,*),let engine,app.available,
              MixHardware.object(for:app.id)==process else {return .gone}
        guard device==MixHardware.output,MixHardware.format(input,tap:false)?.mSampleRate==sampleRate else {return .route}
        if MixHardware.singleOutput(process,device) {lastSound=now}
        else if MixHardware.number(process,kAudioProcessPropertyIsRunningOutput)==1 {return .route}
        let next=(planetMixInput(engine),planetMixOutput(engine))
        if next.0 != ticks.0 && next.1 != ticks.1 {lastActivity=now}
        ticks=next
        let faults=planetMixErrors(engine)
        defer {errors=faults}
        if now-lastActivity>3 || (faults &- errors)>15 {return .interrupted}
        if now-lastSound>12 {return .noOutput}
        return nil
    }
    func stop() {
        planetMixStop(engine);engine=nil
        if input != 0 {AudioHardwareDestroyAggregateDevice(input);input=0}
        if #available(macOS 14.2,*),tapID != 0 {AudioHardwareDestroyProcessTap(tapID);tapID=0}
        process=0;device=0
    }
}

@Observable @MainActor
final class AppFader:Identifiable {
    let id=UUID()
    let app:LocalApplication
    let until:TimeInterval
    var value=60 {didSet {update()}}
    var muted=false {didSet {update()}}
    private(set) var meter=0
    private let session=MixSession()
    init(_ target:LocalApplication,minutes:Int) throws {
        app=target
        until=ProcessInfo.processInfo.systemUptime+Double(min(30,max(1,minutes))*60)
        try session.play(target,gain:60)
    }
    private func update() {session.adjust(muted ? 0:max(0,min(100,value)))}
    func check(_ now:Double)->MixIssue? {
        if until<=now {return .timeout}
        meter=muted ? 0:session.peak*value/100
        return session.validate(app,now:now)
    }
    func release() {session.stop()}
}

@Observable @MainActor
final class Mixer {
    static let capacity=3
    var chosen:LocalApplication?
    var pending:LocalApplication?
    var minutes=10
    var issue:MixIssue?
    private(set) var strips=[AppFader]()
    var active:Bool {!strips.isEmpty}
    func canAdd(_ app:LocalApplication)->Bool {
        strips.count<Self.capacity && !strips.contains{$0.app.id==app.id} && app.available && app.launched != nil
    }
    func connectFader(_ app:LocalApplication) {
        pending=nil
        guard chosen==app,canAdd(app) else {issue = .gone;return}
        issue=nil
        do {
            let item=try AppFader(app,minutes:minutes)
            strips.append(item);chosen=nil
        } catch {issue=(error as? MixIssue) ?? .unavailable}
    }
    func dismiss(_ item:AppFader) {
        item.release()
        strips.removeAll{$0===item}
    }
    func tick(_ now:Double) {
        for item in strips {
            if let error=item.check(now) {dismiss(item);issue=error}
        }
    }
    func stop() {
        for item in strips {item.release()}
        strips=[];chosen=nil;pending=nil;issue=nil
    }
}
