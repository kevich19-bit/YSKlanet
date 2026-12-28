import Foundation

/// A mechanical wheel detent is expressed in points. Never use this for a trackpad.
struct WheelPolicy: Equatable, Sendable {
    var reverse = false
    var horizontal = false
    var linear = false
    var ease = false
    var gain = 1.0

    func steps(ticks: Int64, points: Int64) -> [Int32] {
        let signal = ticks == 0 ? points : ticks
        guard signal != 0, gain.isFinite else { return [] }
        let base = linear ? 18.0 : (points == 0 ? abs(Double(ticks)) * 10 : abs(Double(points)))
        let distance = Int32(min(480.0, max(1.0, (base * min(3,max(0.25,gain))).rounded())))
        let sign:Int32 = (signal < 0) != reverse ? -1 : 1
        guard ease, distance >= 5 else { return [distance * sign] }
        // Integral of a cubic ease-out. Integer remainders stay in the last step.
        var last:Int32 = 0
        return (1...6).compactMap { i in
            let remaining = 1 - Double(i)/6
            let next = Int32((Double(distance) * (1 - remaining * remaining * remaining)).rounded())
            defer { last = next }
            return next == last ? nil : (next - last) * sign
        }
    }
}

struct PressGuard:Sendable {
    private var last:TimeInterval?
    private var token:UInt64 = 0
    mutating func reject(_ id:UInt64, at now:TimeInterval, milliseconds:Int) -> Bool {
        guard now.isFinite else {return false}
        if let last, now >= last && now - last < Double(max(0,min(110,milliseconds))) / 1000 && id == token {
            return true
        }
        token = id
        last = now
        return false
    }
}

/// Physical groups are layout-independent. No text or translated characters
/// are needed. Tab, return, Escape and navigation keys always pass through.
enum BounceGroup:String,CaseIterable,Identifiable,Sendable {
    case printable,letters,space,delete,custom
    var id:String {rawValue}
    func includes(_ code:UInt16,selection:[UInt16]=[])->Bool {
        switch self {
        case .printable:return code<51 && ![36,48].contains(code)
        case .letters:return (0...17).contains(code) || (30...47).contains(code) && code != 36
        case .space:return code==49
        case .delete:return code==51
        case .custom:return selection.contains(code) && KeyboardPositions.allowed.contains(code)
        }
    }
    func label(_ ru:Bool)->String {
        switch self {
        case .printable:ru ? "Печатные":"Printable"
        case .letters:ru ? "Буквенный ряд":"Letter rows"
        case .space:ru ? "Пробел":"Space"
        case .delete:ru ? "Удаление":"Delete"
        case .custom:ru ? "По клавишам":"Selected keys"
        }
    }
}

/// Physical ANSI positions picked from the on-screen grid. Only explicit selections are saved.
enum KeyboardPositions {
    struct Key:Identifiable,Sendable {
        let id:UInt16
        let label:String
    }
    static let maximum=8
    static let rows:[[Key]]=[
        ([50,18,19,20,21,23,22,26,28,25,29,27,24] as [UInt16],"`1234567890-="),
        ([12,13,14,15,17,16,32,34,31,35,33,30,42],"QWERTYUIOP[]\\"),
        ([0,1,2,3,5,4,38,40,37,41,39],"ASDFGHJKL;'"),
        ([6,7,8,9,11,45,46,43,47,44],"ZXCVBNM,./"),
        ([49,51],"␣⌫")
    ].map {codes,text in zip(codes,text).map{Key(id:$0.0,label:String($0.1))}}
    static let allowed=Set(rows.flatMap{$0.map(\.id)})
    static func checked(_ raw:[UInt16])->[UInt16] {
        var seen=Set<UInt16>()
        return Array(raw.filter{allowed.contains($0) && seen.insert($0).inserted}.prefix(maximum)).sorted()
    }
}

/// A standalone side-modifier tap is local to the key window and must end
/// before 270 ms. Any chord, pointer press or focus change cancels it.
struct ModifierTap:Sendable {
    private(set) var began:TimeInterval?
    mutating func down(_ time:TimeInterval) {
        began=time.isFinite && time>=0 ? time:nil
    }
    mutating func finish(_ time:TimeInterval)->Bool {
        defer {began=nil}
        guard let began,time.isFinite else {return false}
        return (0.012...0.27).contains(time-began)
    }
    mutating func acceptDigit(at time:TimeInterval)->Bool {
        defer {began=nil}
        guard let began,time.isFinite else {return false}
        return (0...2).contains(time-began)
    }
    mutating func cancel() {began=nil}
}

struct ThreeFingerTap:Sendable {
    private(set) var began:TimeInterval?
    private var points:[Int:CGPoint] = [:]
    private var cancelled = false
    mutating func update(_ contacts:[Int:CGPoint], at now:TimeInterval) -> Bool {
        if contacts.isEmpty {
            defer {self = Self()}
            guard let began else { return false }
            return !cancelled && points.count == 3 && now >= began && now - began <= 0.30
        }
        if began == nil {began = now}
        for (finger,point) in contacts {
            if let original = points[finger] {
                if hypot(point.x-original.x,point.y-original.y) > 0.038 {cancelled = true}
            } else if points.count < 3 {
                points[finger] = point
            } else { cancelled = true }
        }
        if points.count == 3 && contacts.count == 3 {sawThree = true}
        if points.count == 3 && !sawThree {cancelled = true}
        return false
    }
    private var sawThree = false
}

/// A hover action fires once. Crossing the radius, starting a drag or entering
/// the gallery invalidates the decision. Coordinates remain in memory.
struct HoverDwell:Sendable {
    private var anchor:CGPoint?
    private var since:TimeInterval = 0
    private var activated=false
    mutating func ready(at point:CGPoint, now:TimeInterval, delay:TimeInterval,
                        blocked:Bool, radius:CGFloat = 5) -> Bool {
        guard !blocked,point.x.isFinite,point.y.isFinite,now.isFinite,delay.isFinite else {
            self=Self();return false
        }
        guard let anchor,now>=since,hypot(point.x-anchor.x,point.y-anchor.y)<=radius else {
            self.anchor=point;since=now;activated=false;return false
        }
        guard !activated,now-since>=max(0.15,delay) else {return false}
        activated=true
        return true
    }
}

enum PeekGeometry {
    static func place(anchor:CGPoint,size:CGSize,frame:CGRect,visible:CGRect)->CGRect {
        let w=min(visible.width,max(1,size.width))
        let h=min(visible.height,max(1,size.height))
        let threshold=max(82,visible.minY-frame.minY+24)
        var x=anchor.x-w/2
        var y=anchor.y+22
        if anchor.y>frame.minY+threshold {
            y=anchor.y-h/2
            x=anchor.x<frame.midX ? anchor.x+25 : anchor.x-w-25
        }
        return CGRect(x:min(visible.maxX-w,max(visible.minX,x)),
                      y:min(visible.maxY-h,max(visible.minY,y)),width:w,height:h)
    }
    static func nearDock(_ point:CGPoint,frame:CGRect,visible:CGRect)->Bool {
        let edge=CGFloat(124)
        return frame.contains(point) && (point.y-frame.minY<max(edge,visible.minY-frame.minY+32)
            || point.x-frame.minX<max(edge,visible.minX-frame.minX+32)
            || frame.maxX-point.x<max(edge,frame.maxX-visible.maxX+32))
    }
    static func similar(_ a:CGRect,_ b:CGRect)->Bool {
        abs(a.minX-b.minX)<=4 && abs(a.minY-b.minY)<=4 &&
        abs(a.width-b.width)<=4 && abs(a.height-b.height)<=4
    }
}
