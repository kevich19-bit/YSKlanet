import AppKit

enum ZoomChord:String,CaseIterable,Identifiable {
    case option="⌥",command="⌘",commandOption="⌘⌥"
    var id:String {rawValue}
    var flags:CGEventFlags {
        switch self {
        case .option:.maskAlternate
        case .command:.maskCommand
        case .commandOption:[.maskCommand,.maskAlternate]
        }
    }
}

enum MiddleChord:String,CaseIterable,Identifiable {
    case off="",shiftOption="⇧⌥",commandOption="⌘⌥",commandShift="⇧⌘"
    var id:String {rawValue}
    var flags:CGEventFlags {
        switch self {
        case .off:[]
        case .shiftOption:[.maskShift,.maskAlternate]
        case .commandOption:[.maskCommand,.maskAlternate]
        case .commandShift:[.maskCommand,.maskShift]
        }
    }
    func matches(_ flags:CGEventFlags)->Bool {self != .off && self.flags==flags}
}

/// One physical press, same pointer location, no posting or creation of
/// button events. Preserve the pairing even if modifiers change during a drag.
struct MiddlePair {
    private(set) var chord=MiddleChord.off
    var down:Bool {chord != .off}
    mutating func begin(_ requested:MiddleChord,flags:CGEventFlags)->Bool {
        chord=requested.matches(flags) ? requested:.off
        return down
    }
    mutating func convert(_ event:CGEvent)->Bool {
        guard down else {return false}
        let incoming=event.type
        switch incoming {
        case .leftMouseDown:event.type = .otherMouseDown
        case .leftMouseUp:event.type = .otherMouseUp
        case .leftMouseDragged:event.type = .otherMouseDragged
        default:return false
        }
        event.setIntegerValueField(.mouseEventButtonNumber,value:2)
        event.flags.subtract(chord.flags)
        if incoming == .leftMouseUp {chord = .off}
        return true
    }
}

enum ZoomRate:Int,CaseIterable,Identifiable {
    case fine=70,regular=44,fast=26
    var id:Int {rawValue}
    var interval:Double {
        switch self {
        case .fine:0.165
        case .regular:0.095
        case .fast:0.065
        }
    }
    func label(_ ru:Bool)->String {
        switch self {
        case .fine:ru ? "Точный":"Fine"
        case .regular:ru ? "Обычный":"Normal"
        case .fast:ru ? "Быстрый":"Fast"
        }
    }
}

struct ZoomMotion {
    enum Decision:Equatable {case pass,absorb,step(Bool)}
    private var last = -Double.infinity
    private var points=0.0
    private var direction=0
    private var lastInput = -Double.infinity
    private var owner:pid_t=0
    private var gesture=false
    private var momentumUntil=0.0

    mutating func route(pid:pid_t,time:TimeInterval,flags:CGEventFlags,
                        continuous:Bool,phase:Int64,momentum:Int64,x:Int64,y:Int64,
                        profile:WheelProfile,permitted:Bool)->Decision {
        guard pid>1,time.isFinite,time>=0,profile.zoom else {self=Self();return .pass}
        if owner != pid || time<lastInput || time-lastInput>0.85 {self=Self();owner=pid}
        lastInput=time
        if continuous && momentum != 0 {
            let suppress=gesture && time<=momentumUntil && profile.trackpadZoom
            if momentum==3 {gesture=false}
            return suppress ? .absorb:.pass
        }
        if phase==1 || phase==128 {gesture=false;points=0}
        if continuous && (phase==4 || phase==8) {
            points=0
            let consumed=gesture
            if phase==8 {gesture=false}
            return consumed ? .absorb:.pass
        }
        guard flags==profile.zoomChord.flags,permitted,x==0 || (continuous && abs(Double(y))>abs(Double(x))*2.5),
              y != 0,continuous ? (profile.trackpadZoom && (phase==1 || phase==2)):
                (phase==0 && momentum==0) else {points=0;return .pass}
        let nextDirection=y>0 ? 1:-1
        if direction != nextDirection {points=0;last = -Double.infinity}
        direction=nextDirection
        let threshold=Double(profile.zoomRate.rawValue)
        if continuous {
            gesture=true;momentumUntil=time+0.78
            points=min(2*threshold,points+min(threshold,abs(Double(y))))
            if points<threshold {return .absorb}
        }
        guard time-last>=profile.zoomRate.interval else {return .absorb}
        last=time
        points=continuous ? points-threshold:0
        return .step((nextDirection>0) != profile.zoomReversed)
    }
}

/// Commands must match an exact menu, localized label, shortcut, owner and
/// enabled state. Never substitute arbitrary actions from the front app.
enum ZoomCommands {
    static let bundles:Set<String>=[
        "com.apple.Safari","com.apple.SafariTechnologyPreview","com.apple.Preview",
        "com.google.Chrome","com.google.Chrome.beta","org.chromium.Chromium",
        "org.mozilla.firefox","org.mozilla.firefoxdeveloperedition","com.microsoft.edgemac",
        "com.brave.Browser","com.vivaldi.Vivaldi","com.operasoftware.Opera",
        "company.thebrowser.Browser","org.mozilla.zen","app.zen-browser.zen"
    ]
    static let roots:Set<String>=["View","Вид","Просмотр","Darstellung","Ansicht","Présentation","Affichage",
                                  "Visualización","Ver","Vista","Visualizza","Visualização","表示"]
    static func shortcut(_ key:String,flags:Int)->Bool? {
        guard flags==0 || flags==1 else {return nil}
        switch key {
        case "+","=":return true
        case "-","−":return false
        default:return nil
        }
    }
    private static let larger:Set<String>=["Zoom In","Увеличить","Приблизить","Увеличить масштаб",
        "Vergrößern","Einzoomen","Zoom avant","Agrandir","Acercar","Ampliar","Aumentar zoom",
        "Ingrandisci","Aumenta zoom","Mais zoom","拡大","ズームイン"]
    private static let smaller:Set<String>=["Zoom Out","Уменьшить","Отдалить","Уменьшить масштаб",
        "Verkleinern","Auszoomen","Zoom arrière","Réduire","Alejar","Reducir","Reducir zoom",
        "Riduci","Riduci zoom","Menos zoom","縮小","ズームアウト"]
    static func title(_ text:String,increase:Bool)->Bool {(increase ? larger:smaller).contains(text)}
}
/// Session-only exclusions. Track a bundle across relaunches, never a path or a stream of activity.
struct WheelExceptions:Equatable {
    struct Entry:Identifiable,Equatable {let id:String;let name:String}
    private(set) var list=[Entry]()
    static let ceiling=8
    var ids:Set<String> {Set(list.map(\.id))}
    static func canonical(_ bundle:String?) -> String? {
        guard let bundle,(1...255).contains(bundle.utf8.count),
              bundle.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                                       (48...57).contains($0) || [45,46,95].contains($0) }) else {return nil}
        return bundle.lowercased()
    }
    func canAdd(_ bundle:String?) -> Bool {
        guard list.count<Self.ceiling,let id=Self.canonical(bundle) else {return false}
        return !list.contains{$0.id==id}
    }
    mutating func add(_ bundle:String?,name:String) {
        guard canAdd(bundle),let id=Self.canonical(bundle),!name.isEmpty else {return}
        list.append(Entry(id:id,name:String(name.prefix(96))))
    }
    mutating func remove(_ id:String) {list.removeAll{$0.id==id}}
    static func accepts(_ bundle:String?,omitting:Set<String>)->Bool {
        if omitting.isEmpty {return true}
        guard let id=canonical(bundle) else {return false}
        return !omitting.contains(id)
    }
    static func matchesTarget(_ target:Int64,front:pid_t)->Bool {
        front>1 && (target==0 || target==Int64(front))
    }
}
