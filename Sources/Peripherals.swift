import AppKit
import Observation
import IOKit
import IOKit.ps
import Metal
import Darwin

struct Accessory:Equatable,Identifiable,Sendable {
    enum Kind:String,Sendable {case display, usb, powered, audio}
    let id:String
    var name:String
    var kind:Kind
    var percent:Int?
    var detail=""
    var low:Bool {percent.map{$0<=15} ?? false}
    var icon:String {
        switch kind {
        case .audio:"headphones"
        case .display:"display"
        case .usb:"cable.connector"
        case .powered:low ? "battery.25percent" : "battery.75percent"
        }
    }
    static func level(_ value:Int?,_ maximum:Int? = 100)->Int? {
        guard let n=value,let m=maximum,n>=0,m>0,n<=m else {return nil}
        return Int((Double(n)/Double(m)*100).rounded())
    }
}
enum AccessoryEvent:Equatable {
    case joined(Accessory), left(Accessory), low(Accessory)
    var item:Accessory {
        switch self {case .joined(let d),.left(let d),.low(let d):d}
    }
    static func difference(_ old:[Accessory],_ new:[Accessory])->Self? {
        for d in new where d.low {
            if let before=old.first(where:{$0.id==d.id}),!before.low,before.percent != nil {return .low(d)}
        }
        if let n=new.first(where:{n in !old.contains{$0.id==n.id}}) {return .joined(n)}
        if let o=old.first(where:{o in !new.contains{$0.id==o.id}}) {return .left(o)}
        return nil
    }
}

// Read-only registry lookups. No HID event queues, raw input, pairing or serial numbers.
enum HardwareInfo {
    private static func visit(_ service:String,body:(io_registry_entry_t)->Void) {
        guard let request=IOServiceMatching(service) else {return}
        var iterator:io_iterator_t=0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,request,&iterator)==KERN_SUCCESS else {return}
        defer {IOObjectRelease(iterator)}
        for _ in 0..<128 {
            let item=IOIteratorNext(iterator)
            guard item != 0 else {break}
            body(item)
            IOObjectRelease(item)
        }
    }
    private static func read(_ item:io_registry_entry_t,_ key:String)->AnyObject? {
        IORegistryEntryCreateCFProperty(item,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
    }
    private static func supplies()->[Accessory] {
        guard let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else{return []}
        var result=[Accessory]()
        for source in list.prefix(64) {
            guard let item=IOPSGetPowerSourceDescription(info,source)?.takeUnretainedValue() as? [String:Any],
                  let kind=item[kIOPSTypeKey] as? String,kind != kIOPSInternalBatteryType,
                  item[kIOPSIsPresentKey] as? Bool != false,
                  let label=item[kIOPSNameKey] as? String else {continue}
            let percent=Accessory.level(item[kIOPSCurrentCapacityKey] as? Int,item[kIOPSMaxCapacityKey] as? Int)
            let name=CleanInput.title(label,max:80)
            if !name.isEmpty {result.append(Accessory(id:"power-"+name,name:name,kind:.powered,percent:percent))}
        }
        return result
    }
    static func accessories()->[Accessory] {
        var devices=supplies()
        for cls in ["AppleDeviceManagementHIDEventService","AppleBluetoothHIDKeyboard","AppleBluetoothHIDMouse","IOHIDDevice","IOUSBHostDevice"] {
            visit(cls) { e in
                let usb=cls=="IOUSBHostDevice"
                guard (read(e,"Built-In") as? Bool) != true,
                      (read(e,"BuiltIn") as? Bool) != true else {return}
                let level=Accessory.level((read(e,"BatteryPercent") as? NSNumber)?.intValue)
                guard usb || level != nil else {return}
                guard let label=(read(e,usb ? "USB Product Name" : "Product") as? String) else {return}
                let name=CleanInput.title(label,max:80)
                guard !name.isEmpty, !name.localizedCaseInsensitiveContains("Internal"),
                      !name.localizedCaseInsensitiveContains("Built-in") else {return}
                if let i=devices.firstIndex(where:{$0.name==name}) {
                    if devices[i].percent==nil,let level {devices[i].percent=level;devices[i].kind = .powered}
                    return
                }
                devices.append(Accessory(id:"registry-"+name,name:name,kind:usb ? .usb:.powered,percent:level))
            }
        }
        return devices
    }
    struct Graphics:Equatable {
        var load:Double?
        var rendering:Double?
        var tiling:Double?
        mutating func include(_ counters:[String:Any]) {
            func raised(_ current:Double?,_ key:String)->Double? {
                guard let value=(counters[key] as? NSNumber)?.doubleValue,
                      value.isFinite,(0...100).contains(value) else {return current}
                return max(current ?? value,value)
            }
            load=raised(load,"Device Utilization %")
            rendering=raised(rendering,"Renderer Utilization %")
            tiling=raised(tiling,"Tiler Utilization %")
        }
    }
    static func graphics()->Graphics {
        var state=Graphics()
        visit("IOAccelerator"){ e in
            if let values=read(e,"PerformanceStatistics") as? [String:Any] {state.include(values)}
        }
        return state
    }
}

extension LinkTotals {
    /// The general column of <net/if_mib.h> contains counters without IP or hardware addresses.
    static func read() -> Self {
        snapshot { rows, length in
            var path: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFALLDATA, 0, IFDATA_GENERAL]
            let count = UInt32(path.count)
            return Darwin.sysctl(&path, count, rows.baseAddress, &length, nil, 0) == 0 ? 0 : errno
        }
    }
}

@Observable @MainActor
final class PeripheralDesk {
    var alerts=false {didSet { if alerts != oldValue { primed=false; event=nil } }}
    private(set) var list=[Accessory]()
    private(set) var event:AccessoryEvent?
    private(set) var gpu:Double?
    private(set) var gpuName=""
    private(set) var graphics=HardwareInfo.Graphics()
    private(set) var links=SessionLinks()
    private(set) var trajectory=[Double]()
    private(set) var traffic=[Double]()
    private(set) var peaks=[Double]()
    @ObservationIgnored private var previous:LinkTotals?
    @ObservationIgnored private var primed=false
    @ObservationIgnored private var lastTime=0.0
    @ObservationIgnored private var dismissAt=0.0
    var hasNetworkBaseline:Bool {previous != nil}
    func resetSamples() {
        previous=nil;traffic=[];trajectory=[];peaks=[];gpu=nil;gpuName=""
        graphics=HardwareInfo.Graphics();links=SessionLinks()
    }
    func sample(now:Double,graphicsEnabled:Bool=true,networkEnabled:Bool=true) {
        if graphicsEnabled {
            if gpuName.isEmpty {gpuName=MTLCreateSystemDefaultDevice()?.name ?? "—"}
            graphics=HardwareInfo.graphics()
            gpu=graphics.load
            if let gpu {trajectory=Array((trajectory+[gpu]).suffix(45))}
        } else {
            gpuName="";gpu=nil;graphics=HardwareInfo.Graphics();trajectory=[]
        }
        guard networkEnabled else {
            previous=nil;traffic=[];peaks=[];links=SessionLinks();lastTime=0
            return
        }
        let totals=LinkTotals.read()
        links.append(totals,prior:previous,interval:now-lastTime)
        if let previous,let speed=totals.rates(since:previous,seconds:now-lastTime) {
            traffic=speed
            peaks=Array((peaks+[speed[0]+speed[1]]).suffix(45))
        } else {traffic=[]}
        previous=totals
        lastTime=now
    }
    func enumerate(_ routes:RouteList,now:Double) -> Bool {
        var items=HardwareInfo.accessories()
        for route in routes.outputs where !route.isBuiltIn && !items.contains(where:{$0.name==route.name}) {
            items.append(Accessory(id:"audio-"+route.token,name:route.name,kind:.audio))
        }
        for screen in NSScreen.screens {
            guard let id=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {continue}
            if CGDisplayIsBuiltin(id.uint32Value) != 0 {continue}
            let detail="\(Int(screen.frame.width)) × \(Int(screen.frame.height)) pt"
            items.append(Accessory(id:"screen-\(id)",name:screen.localizedName,kind:.display,detail:detail))
        }
        var unique=Set<String>()
        return updateSnapshot(items.filter{unique.insert($0.id).inserted},now:now)
    }
    func updateSnapshot(_ items:[Accessory],now:Double)->Bool {
        let change=primed && alerts ? AccessoryEvent.difference(list,items) : nil
        primed=true
        if items != list {list=items}
        if let change {
            event=change;dismissAt=now+8
            return true
        }
        return false
    }
    func expire(now:Double) {
        if event != nil && now>=dismissAt {event=nil}
    }
    func suspend() {primed=false; event=nil;list=[]; resetSamples()}
    #if EDGE_PREVIEWS
    func illustrate() {
        list=[Accessory(id:"demo-a",name:"Studio Mouse",kind:.powered,percent:68),
              Accessory(id:"demo-b",name:"Studio Display",kind:.display,detail:"2560 × 1440 pt"),
              Accessory(id:"demo-c",name:"Studio Hub",kind:.usb)]
        gpu=21;gpuName="Apple GPU"
        graphics=HardwareInfo.Graphics(load:21,rendering:17,tiling:4)
        let a=LinkTotals(interfaces:["en0":.init(received:1,sent:1)])
        let b=LinkTotals(interfaces:["en0":.init(received:5_600_001,sent:430_001)])
        links.append(b,prior:a,interval:2)
        trajectory=(0..<45).map{ 24 + 6*sin(Double($0)/3) }
        traffic=[2_800_000,215_000]
        peaks=(0..<45).map{ 1_000_000 + abs(1_220_000 * cos(Double($0)/5)) }
    }
    #endif
}
