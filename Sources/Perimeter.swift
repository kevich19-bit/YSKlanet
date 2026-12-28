import CoreGraphics
import Foundation

enum PerimeterStyle:String,CaseIterable,Codable,Sendable {
    case copper, aurora, frost, garland, meteors, progress
    var holiday:Bool { self == .frost || self == .garland }
    var colors:[Int] {
        switch self {
        case .copper: [0xA34119,0xF39450,0xFFDEAD,0xFF7729,0xB5441C]
        case .aurora: [0x1B60C1,0x45E3CE,0x75C6FF,0xA597FF,0x396DEF]
        case .frost: [0x70ABEB,0xB4E5FF,0xFAFDFF,0x9DE9FF,0x689DF4]
        case .garland: [0xFA8954,0xFFD98B,0x80EDD0,0xFF7463,0xFFB343]
        case .meteors: [0x3B61FD,0x77ACF8,0xC4E2FF,0xFFA969,0xDA6430]
        case .progress: [0xF3884A,0xFFCD97,0xFFF0D1,0xFEAD65,0xEA6E30]
        }
    }
    func label(_ ru:Bool)->String {
        switch self {
        case .copper:ru ? "Медь":"Copper"
        case .aurora:ru ? "Сияние":"Aurora"
        case .frost:ru ? "Снежинки":"Snow"
        case .garland:ru ? "Гирлянда":"Lights"
        case .meteors:ru ? "Метеоры":"Meteors"
        case .progress:ru ? "Прогресс":"Progress"
        }
    }
    func summary(_ ru:Bool)->String {
        switch self {
        case .copper:ru ? "Узкая полоса с тёплым металлическим бликом.":"A fine line with a warm metallic glint."
        case .aurora:ru ? "Мягкий переход от бирюзы к фиолетовому.":"Slowly shifting teal and violet light."
        case .frost:ru ? "Снежинки движутся по краю и не перекрывают центр.":"Ice crystals drift along the edge, leaving the center clear."
        case .garland:ru ? "Цветные огоньки медленно загораются по очереди.":"A string of colored lights with a gentle chase."
        case .meteors:ru ? "Короткие следы с холодным свечением.":"Short luminous streaks with cool tails."
        case .progress:ru ? "Для задач, у которых известен процент выполнения.":"For activities with a known percentage."
        }
    }
}

enum EdgeSide:Int,CaseIterable,Sendable,Hashable {
    case left, right, bottom, top
    var vertical:Bool {self == .left || self == .right}
    var insetDirection:CGPoint {
        switch self {
        case .left: CGPoint(x:1,y:0)
        case .right:CGPoint(x:-1,y:0)
        case .bottom:CGPoint(x:0,y:1)
        case .top:CGPoint(x:0,y:-1)
        }
    }
}

enum PerimeterPlacement:String,CaseIterable,Codable,Sendable {
    case sides,frame,horizontal,left,right,bottom
    var edges:[EdgeSide] {
        switch self {
        case .sides:[.left,.right]
        case .frame:EdgeSide.allCases
        case .horizontal:[.bottom,.top]
        case .left:[.left]
        case .right:[.right]
        case .bottom:[.bottom]
        }
    }
    func label(_ ru:Bool)->String {
        switch self {
        case .sides:ru ? "По бокам":"Sides"
        case .frame:ru ? "Весь периметр":"All edges"
        case .horizontal:ru ? "Сверху и снизу":"Top and bottom"
        case .left:ru ? "Слева":"Left"
        case .right:ru ? "Справа":"Right"
        case .bottom:ru ? "Снизу":"Bottom"
        }
    }
}

enum ProgressSource:String,CaseIterable,Identifiable,Codable,Sendable {
    case automatic,pinned,timer,conversion,comparison,jobs
    var id:String {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .automatic:ru ? "Автоматически":"Automatic"
        case .pinned:ru ? "Закреплённая задача":"Pinned task"
        case .timer:ru ? "Таймер":"Countdown"
        case .conversion:ru ? "Экспорт видео":"Video export"
        case .comparison:ru ? "Проверка файлов":"File review"
        case .jobs:ru ? "Статус агента":"Agent task"
        }
    }
}

struct PerimeterOptions:Codable,Equatable,Sendable {
    private var feed:ProgressSource?
    var source:ProgressSource {
        get {feed ?? .automatic}
        set {feed = newValue == .automatic ? nil:newValue}
    }
    var enabled=false
    var style=PerimeterStyle.copper
    var placement=PerimeterPlacement.sides
    var follow=true
    var reverse=false
    var pulse=true
    var safeArea=true
    var behind=false
    var intensity=0.61
    var width=0.45
    var speed=0.44
    var usesCursor:Bool {enabled && follow}
    var points:CGFloat { (10+width.limited(0.1...1,fallback:0.45)*42).rounded() }
    mutating func sanitize() {
        let baseline = PerimeterOptions()
        for key in [\Self.intensity,\.width,\.speed] {
            self[keyPath:key] = self[keyPath:key].limited(0.1...1,fallback:baseline[keyPath:key])
        }
    }
    static func preset(_ style:PerimeterStyle) -> Self {
        var p=Self()
        p.enabled=true
        p.style=style
        switch style {
        case .copper:p.width=0.32
        case .aurora:p.width=0.8
        case .frost:p.placement = .frame;p.width=0.80;p.intensity=0.83
        case .garland:p.placement = .frame;p.speed=0.36;p.width=0.52;p.intensity=0.72
        case .meteors:p.speed=0.62
        case .progress:p.placement = .bottom;p.width=0.17;p.follow=false;p.pulse=false;p.intensity=0.90
        }
        return p
    }
}

/// A band has local coordinates (length, inset), with inset measured towards the user's work.
/// Only the strips need transparent windows. No window contents or input are captured here.
struct EdgeBand:Equatable,Sendable {
    let edge:EdgeSide
    let frame:CGRect
    var length:CGFloat {edge.vertical ? frame.height:frame.width}
    var breadth:CGFloat {edge.vertical ? frame.width:frame.height}
    func xy(_ distance:CGFloat,_ inset:CGFloat)->CGPoint {
        switch edge {
        case .left:CGPoint(x:inset,y:distance)
        case .right:CGPoint(x:breadth-inset,y:distance)
        case .bottom:CGPoint(x:distance,y:inset)
        case .top:CGPoint(x:distance,y:breadth-inset)
        }
    }
    func size(_ distance:CGFloat,_ inset:CGFloat)->CGSize {
        edge.vertical ? CGSize(width:inset,height:distance):CGSize(width:distance,height:inset)
    }
    func rect(_ distance:CGFloat,_ inset:CGFloat,_ span:CGFloat,_ depth:CGFloat)->CGRect {
        let center=xy(distance+span/2,inset+depth/2)
        let size=size(span,depth)
        return CGRect(x:center.x-size.width/2,y:center.y-size.height/2,width:size.width,height:size.height)
    }
    func projection(_ global:CGPoint)->CGFloat {
        let v=edge.vertical ? global.y-frame.minY:global.x-frame.minX
        return v.isFinite ? min(length,max(0,v)):length*0.5
    }
    static func layout(_ prefs:PerimeterOptions,in area:CGRect)->[Self] {
        guard prefs.enabled,!area.isNull,!area.isInfinite,!area.isEmpty,
              area.origin.x.isFinite,area.origin.y.isFinite,area.width.isFinite,area.height.isFinite,
              area.width>=96,area.height>=96,area.width<=32768,area.height<=32768 else {return []}
        let depth=min(prefs.points,floor(min(area.width,area.height)*0.12))
        return prefs.placement.edges.map{edge in
            var frame=area
            if edge.vertical {
                frame.size.width=depth
                if edge == .right {frame.origin.x=area.maxX-depth}
            } else {
                frame.size.height=depth
                if edge == .top {frame.origin.y=area.maxY-depth}
            }
            return Self(edge:edge,frame:frame)
        }
    }
}
