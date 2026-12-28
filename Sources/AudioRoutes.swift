import CoreAudio
import Observation
import CryptoKit
import Foundation

struct AudioRoute:Identifiable,Equatable,Sendable {
    let id:UInt32
    let token:String
    let name:String
    let transport:UInt32
    let hasOutput:Bool
    let hasInput:Bool
    let inputMuted:Bool?
    let outputMuted:Bool?
    let gain:Float?
    var isBuiltIn:Bool { transport==kAudioDeviceTransportTypeBuiltIn }
    var symbol:String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth,kAudioDeviceTransportTypeBluetoothLE:"headphones"
        case kAudioDeviceTransportTypeUSB:"cable.connector"
        case kAudioDeviceTransportTypeHDMI,kAudioDeviceTransportTypeDisplayPort:"display"
        case kAudioDeviceTransportTypeAirPlay:"airplayaudio"
        default: hasOutput ? "speaker.wave.2" : "mic"
        }
    }
}

struct RouteList:Equatable,Sendable {
    var devices=[AudioRoute]()
    var output:UInt32=0
    var input:UInt32=0
    var outputs:[AudioRoute] {devices.filter(\.hasOutput)}
    var inputs:[AudioRoute] {devices.filter(\.hasInput)}
    var playing:AudioRoute? {outputs.first{$0.id==output}}
    var mic:AudioRoute? {devices.first{$0.hasInput && $0.id==input}}
    func firstChoice(_ tokens:[String])->AudioRoute? {
        for token in tokens {
            if let device=outputs.first(where:{$0.token==token}) {return device}
        }
        return nil
    }
    func onLoss(since older:RouteList,priorities:[String])->AudioRoute? {
        guard let old=older.playing,priorities.contains(old.token),
              !outputs.contains(where:{$0.token==old.token}),let leader=firstChoice(priorities),
              leader.id != output else {return nil}
        return leader
    }
    func connectedPriority(since older:RouteList, priorities:[String])->AudioRoute? {
        guard !older.outputs.isEmpty,let leader=firstChoice(priorities),leader.id != output,
              !older.outputs.contains(where:{$0.token==leader.token}) else {return nil}
        return leader
    }
}

enum RouteEdit:Equatable {
    case select, selectInput(previousID:UInt32), inputMute(Bool), outputMute(Bool), gain(Float)
}

protocol Routing {
    func snapshot()->RouteList
    func attempt(_ operation:RouteEdit,device:AudioRoute)->Bool
}

// Reads Core Audio HAL properties only. No audio taps, capture sessions or microphone samples.
struct SystemRouting:Routing {
    private let system=AudioObjectID(kAudioObjectSystemObject)
    private let input=kAudioDevicePropertyScopeInput
    private let output=kAudioDevicePropertyScopeOutput
    private func property(_ selector:UInt32,_ scope:UInt32=kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector:selector,mScope:scope,mElement:kAudioObjectPropertyElementMain)
    }
    private func number(_ id:UInt32,_ selector:UInt32,_ scope:UInt32=kAudioObjectPropertyScopeGlobal)->UInt32? {
        var address=property(selector,scope)
        var size=UInt32(MemoryLayout<UInt32>.size)
        var result:UInt32=0
        guard AudioObjectHasProperty(id,&address),
              AudioObjectGetPropertyData(id,&address,0,nil,&size,&result)==noErr,size==4 else {return nil}
        return result
    }
    private func writable(_ id:UInt32,_ selector:UInt32,_ scope:UInt32)->Bool {
        var address=property(selector,scope)
        var yes:DarwinBoolean=false
        return AudioObjectHasProperty(id,&address) &&
               AudioObjectIsPropertySettable(id,&address,&yes)==noErr && yes.boolValue
    }
    private func text(_ id:UInt32,_ selector:UInt32)->String? {
        var address=property(selector)
        var unmanaged:Unmanaged<CFString>?
        var count=UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id,&address,0,nil,&count,&unmanaged)==noErr,
              let value=unmanaged?.takeRetainedValue() else { return nil }
        return value as String
    }
    private func hasChannels(_ id:UInt32,_ scope:UInt32)->Bool {
        var key=property(kAudioDevicePropertyStreams,scope)
        var bytes:UInt32=0
        return AudioObjectGetPropertyDataSize(id,&key,0,nil,&bytes)==noErr && bytes >= 4
    }
    private func mute(_ id:UInt32,_ scope:UInt32)->Bool? {
        guard writable(id,kAudioDevicePropertyMute,scope) else {return nil}
        return number(id,kAudioDevicePropertyMute,scope).map{$0 != 0}
    }
    private func device(_ id:UInt32)->AudioRoute? {
        guard id>0,number(id,kAudioDevicePropertyDeviceIsAlive)==1,
              let name=text(id,kAudioObjectPropertyName), let key=text(id,kAudioDevicePropertyDeviceUID),!key.isEmpty else {return nil}
        let plays=hasChannels(id,output) && number(id,kAudioDevicePropertyDeviceCanBeDefaultDevice,output)==1
        let records=hasChannels(id,input) && number(id,kAudioDevicePropertyDeviceCanBeDefaultDevice,input)==1
        guard plays || records else { return nil }
        let transport=number(id,kAudioDevicePropertyTransportType) ?? 0
        var gain:Float?
        if plays && writable(id,kAudioDevicePropertyVolumeScalar,output),
           let bits=number(id,kAudioDevicePropertyVolumeScalar,output) {
            let value=Float(bitPattern:bits)
            if value.isFinite && (0...1).contains(value) {gain=value}
        }
        // Never surface or persist hardware UIDs. The digest only correlates routes during this launch.
        let token=SHA256.hash(data:Data(key.utf8)).map{String(format:"%02x",$0)}.joined()
        return AudioRoute(id:id,token:token,name:CleanInput.title(name,max:100),transport:transport,
                          hasOutput:plays,hasInput:records,inputMuted:records ? mute(id,input) : nil,
                          outputMuted:plays ? mute(id,output) : nil,gain:gain)
    }
    func snapshot()->RouteList {
        var key=property(kAudioHardwarePropertyDevices)
        var size:UInt32=0
        guard AudioObjectGetPropertyDataSize(system,&key,0,nil,&size)==noErr,
              size%4==0,(4...4096).contains(size) else {return RouteList()}
        var ids=[UInt32](repeating:0,count:Int(size/4))
        let status=ids.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(system,&key,0,nil,&size,buffer.baseAddress!)
        }
        guard status==noErr else {return RouteList()}
        return RouteList(devices:ids.prefix(Int(size/4)).compactMap(device),
                         output:number(system,kAudioHardwarePropertyDefaultOutputDevice) ?? 0,
                         input:number(system,kAudioHardwarePropertyDefaultInputDevice) ?? 0)
    }
    private func write(_ value:UInt32,to id:UInt32,_ selector:UInt32,_ scope:UInt32)->Bool {
        guard writable(id,selector,scope) else {return false}
        var address=property(selector,scope)
        var target=value
        return AudioObjectSetPropertyData(id,&address,0,nil,4,&target)==noErr
    }
    func attempt(_ operation:RouteEdit,device requested:AudioRoute)->Bool {
        guard let item=device(requested.id),item.token==requested.token else { return false }
        let id=item.id
        switch operation {
        case .select:
            guard item.hasOutput else {return false}
            return write(id,to:system,kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal)
        case .selectInput(let previousID):
            guard item.hasInput,number(system,kAudioHardwarePropertyDefaultInputDevice)==previousID else {return false}
            return write(id,to:system,kAudioHardwarePropertyDefaultInputDevice,kAudioObjectPropertyScopeGlobal)
        case .inputMute(let b):
            guard item.inputMuted != nil,number(system,kAudioHardwarePropertyDefaultInputDevice)==id else {return false}
            return write(b ? 1:0,to:id,kAudioDevicePropertyMute,input)
        case .outputMute(let b):
            guard item.outputMuted != nil,number(system,kAudioHardwarePropertyDefaultOutputDevice)==id else {return false}
            return write(b ? 1:0,to:id,kAudioDevicePropertyMute,output)
        case .gain(let value):
            guard item.gain != nil, value.isFinite,(0...1).contains(value),
                  number(system,kAudioHardwarePropertyDefaultOutputDevice)==id else {return false}
            return write(value.bitPattern,to:id,kAudioDevicePropertyVolumeScalar,output)
        }
    }
}

@MainActor @Observable
final class SoundDesk {
    enum MicFeedback:Equatable {
        case checking,muted,failed
        var icon:String {
            switch self {case .checking:"ellipsis.circle";case .muted:"mic.slash.fill";case .failed:"exclamationmark.triangle.fill"}
        }
        func label(_ ru:Bool)->String {
            switch self {
            case .checking:ru ? "Проверка системного входа":"Checking default input"
            case .muted:ru ? "Системный вход отключён":"Default input is muted"
            case .failed:ru ? "Отключение входа не подтверждено":"Mute not confirmed"
            }
        }
    }
    @ObservationIgnored private var recentInput:String?
    @ObservationIgnored private var requestedAt:ContinuousClock.Instant?
    private(set) var routes=RouteList()
    private(set) var priorities=[String]()
    private(set) var priorityNames=[String:String]()
    private(set) var pending=false
    private(set) var failed=false
    private(set) var previous:String?
    private(set) var previousInput:String?
    var onConnect=false
    var onLoss=false
    @ObservationIgnored private let engine:any Routing
    @ObservationIgnored private var verification:Task<Void,Never>?
    init(_ engine:any Routing = SystemRouting()) {self.engine=engine}
    func prefer(_ item:AudioRoute) {
        guard item.hasOutput else {return}
        let key=item.token
        if let position=priorities.firstIndex(of:key) {
            priorities.remove(at:position)
            priorityNames.removeValue(forKey:key)
        } else if priorities.count<8 {
            priorities.append(key)
            priorityNames[key]=item.name
        }
        if priorities.isEmpty {onConnect=false;onLoss=false}
    }
    func remove(key:String) {
        priorities.removeAll{$0==key};priorityNames.removeValue(forKey:key)
        if priorities.isEmpty {onConnect=false;onLoss=false}
    }
    func clearPreferences() {
        priorities=[]; priorityNames=[:];onConnect=false;onLoss=false
    }
    func promote(_ key:String) {
        guard let i=priorities.firstIndex(of:key),i>0 else {return}
        priorities.swapAt(i,i-1)
    }
    func refresh(allowRoute:Bool=false) {
        let old=routes
        let updated=engine.snapshot()
        if updated != old {routes=updated}
        if onConnect,allowRoute,!pending,let item=updated.connectedPriority(since:old,priorities:priorities) {
            apply(.select,to:item)
        } else if onLoss,allowRoute,!pending,let item=updated.onLoss(since:old,priorities:priorities) {
            apply(.select,to:item)
        }
    }
    /// A shortcut can only mute. Repeated presses can never unmute.
    func quietInput(expected:AudioRoute?=nil) {
        guard !pending else {return}
        requestedAt = .now
        refresh()
        guard let mic=routes.mic,let muted=mic.inputMuted,
              expected==nil || (expected?.id==mic.id && expected?.token==mic.token)
        else {recentInput=nil;return}
        recentInput=mic.token
        if !muted {apply(.inputMute(true),to:mic)}
    }
    func feedback(at now:ContinuousClock.Instant = .now)->MicFeedback? {
        guard let asked=requestedAt,asked<=now,now<asked.advanced(by:.seconds(4)) else {return nil}
        guard let mic=routes.mic,mic.token==recentInput else {return .failed}
        if pending {return .checking}
        return mic.inputMuted==true ? .muted:.failed
    }
    func preferred() {
        if let item=routes.firstChoice(priorities){apply(.select,to:item)}
    }
    func undo() {
        guard let previous,let item=routes.outputs.first(where:{$0.token==previous}) else {return}
        apply(.select,to:item)
    }
    func apply(_ edit:RouteEdit,to item:AudioRoute) {
        guard !pending else {return}
        let current=engine.snapshot()
        routes=current
        guard let valid=current.devices.first(where:{$0.id==item.id && $0.token==item.token}) else { failed=true;return }
        switch edit {
        case .select:
            guard valid.hasOutput else {failed=true;return}
            if valid.id==current.output {failed=false;return}
        case .selectInput(let previousID):
            guard valid.hasInput,current.input==previousID else {failed=true;return}
            if valid.id==current.input {failed=false;return}
        case .inputMute: guard valid.inputMuted != nil,valid.id==current.input else {failed=true;return}
        case .outputMute: guard valid.outputMuted != nil,valid.id==current.output else {failed=true;return}
        case .gain(let gain): guard gain.isFinite,(0...1).contains(gain),valid.gain != nil,valid.id==current.output else {failed=true;return}
        }
        guard engine.attempt(edit,device:valid) else {failed=true;return}
        failed=false;pending=true
        verification=Task { [weak self] in
            for _ in 0..<6 {
                try? await Task.sleep(for:.milliseconds(180))
                guard !Task.isCancelled,let self else {return}
                self.refresh()
                let result = self.routes.devices.first{$0.id==item.id && $0.token==item.token}
                let ok:Bool = switch edit {
                case .select: result != nil && self.routes.output==item.id
                case .selectInput: result != nil && self.routes.input==item.id
                case .outputMute(let b): result?.outputMuted==b && self.routes.output==item.id
                case .inputMute(let b): result?.inputMuted==b && self.routes.input==item.id
                case .gain(let value): abs((result?.gain ?? -3)-value)<0.035 && self.routes.output==item.id
                }
                if ok {
                    if edit == .select {self.previous=current.playing?.token}
                    if case .selectInput=edit {self.previousInput=current.mic?.token}
                    self.pending=false
                    return
                }
            }
            self?.failed=true
            self?.pending=false
        }
    }
    func stop() {verification?.cancel(); verification=nil;pending=false;recentInput=nil;requestedAt=nil}
    #if EDGE_PREVIEWS
    func illustrate() {
        let speakers=AudioRoute(id:10,token:"main",name:"MacBook Pro",transport:kAudioDeviceTransportTypeBuiltIn,hasOutput:true,hasInput:true,inputMuted:false,outputMuted:false,gain:0.45)
        let headphones=AudioRoute(id:11,token:"phones",name:"Studio Headphones",transport:kAudioDeviceTransportTypeBluetooth,hasOutput:true,hasInput:false,inputMuted:nil,outputMuted:false,gain:0.62)
        let display=AudioRoute(id:12,token:"display",name:"Studio Display",transport:kAudioDeviceTransportTypeDisplayPort,hasOutput:true,hasInput:false,inputMuted:nil,outputMuted:nil,gain:nil)
        let studio=AudioRoute(id:13,token:"input",name:"Studio USB",transport:kAudioDeviceTransportTypeUSB,hasOutput:false,hasInput:true,inputMuted:false,outputMuted:nil,gain:nil)
        routes=RouteList(devices:[headphones,speakers,display,studio],output:11,input:10)
        clearPreferences();prefer(headphones);prefer(speakers)
    }
    #endif
}
