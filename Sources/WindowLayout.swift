import Foundation
import CoreGraphics

// Shared geometry. All inputs and outputs use AppKit's bottom-left coordinates.
// Accessibility flips the vertical axis relative to the primary display only.
enum WindowLayout: String, CaseIterable, Identifiable {
    case left, right, full, center, top, bottom, topLeft, topRight, bottomLeft, bottomRight
    case oneThird, twoThirds, lastThird, lastTwoThirds, middleThird
    case northWest, northMid, northEast, southWest, southMid, southEast
    case firstQuarter, secondQuarter, thirdQuarter, fourthQuarter
    case firstThree, lastThree, middleHalf, compact, cinema
    var id: String { rawValue }
    var fraction: CGRect {
        let third = 1.0/3
        switch self {
        case .northWest: return CGRect(x:0,y:0.5,width:third,height:0.5)
        case .northMid: return CGRect(x:third,y:0.5,width:third,height:0.5)
        case .northEast: return CGRect(x:third*2,y:0.5,width:third,height:0.5)
        case .southWest: return CGRect(x:0,y:0,width:third,height:0.5)
        case .southMid: return CGRect(x:third,y:0,width:third,height:0.5)
        case .southEast: return CGRect(x:third*2,y:0,width:third,height:0.5)
        case .firstQuarter: return CGRect(x:0,y:0,width:0.25,height:1)
        case .secondQuarter: return CGRect(x:0.25,y:0,width:0.25,height:1)
        case .thirdQuarter: return CGRect(x:0.5,y:0,width:0.25,height:1)
        case .fourthQuarter: return CGRect(x:0.75,y:0,width:0.25,height:1)
        case .firstThree: return CGRect(x:0,y:0,width:0.75,height:1)
        case .lastThree: return CGRect(x:0.25,y:0,width:0.75,height:1)
        case .middleHalf: return CGRect(x:0.25,y:0,width:0.5,height:1)
        case .compact: return CGRect(x:0.25,y:0.16,width:0.5,height:0.68)
        case .cinema: return CGRect(x:0,y:0.125,width:1,height:0.75)
        case .left: return CGRect(x:0,y:0,width:0.5,height:1)
        case .right: return CGRect(x:0.5,y:0,width:0.5,height:1)
        case .full: return CGRect(x:0,y:0,width:1,height:1)
        case .center: return CGRect(x:0.1,y:0.1,width:0.8,height:0.8)
        case .top: return CGRect(x:0,y:0.5,width:1,height:0.5)
        case .bottom: return CGRect(x:0,y:0,width:1,height:0.5)
        case .topLeft: return CGRect(x:0,y:0.5,width:0.5,height:0.5)
        case .topRight: return CGRect(x:0.5,y:0.5,width:0.5,height:0.5)
        case .bottomLeft: return CGRect(x:0,y:0,width:0.5,height:0.5)
        case .bottomRight: return CGRect(x:0.5,y:0,width:0.5,height:0.5)
        case .oneThird: return CGRect(x:0,y:0,width:third,height:1)
        case .twoThirds: return CGRect(x:0,y:0,width:third*2,height:1)
        case .lastThird: return CGRect(x:third*2,y:0,width:third,height:1)
        case .lastTwoThirds: return CGRect(x:third,y:0,width:third*2,height:1)
        case .middleThird: return CGRect(x:third,y:0,width:third,height:1)
        }
    }
    func name(_ russian:Bool) -> String {
        switch self {
        case .northWest: russian ? "Верх ⅙ · 1" : "Top ⅙ · 1"
        case .northMid: russian ? "Верх ⅙ · 2" : "Top ⅙ · 2"
        case .northEast: russian ? "Верх ⅙ · 3" : "Top ⅙ · 3"
        case .southWest: russian ? "Низ ⅙ · 1" : "Low ⅙ · 1"
        case .southMid: russian ? "Низ ⅙ · 2" : "Low ⅙ · 2"
        case .southEast: russian ? "Низ ⅙ · 3" : "Low ⅙ · 3"
        case .firstQuarter: "¼ · 1"
        case .secondQuarter: "¼ · 2"
        case .thirdQuarter: "¼ · 3"
        case .fourthQuarter: "¼ · 4"
        case .firstThree: russian ? "Слева ¾" : "Left ¾"
        case .lastThree: russian ? "Справа ¾" : "Right ¾"
        case .middleHalf: russian ? "Центр ½" : "Center ½"
        case .compact: russian ? "Компакт" : "Compact"
        case .cinema: russian ? "Широкое" : "Wide"
        case .left: russian ? "Слева" : "Left"
        case .right: russian ? "Справа" : "Right"
        case .full: russian ? "Развернуть" : "Maximize"
        case .center: russian ? "По центру" : "Center"
        case .top: russian ? "Сверху" : "Top"
        case .bottom: russian ? "Снизу" : "Bottom"
        case .topLeft: russian ? "Слева вверху" : "Top left"
        case .topRight: russian ? "Справа вверху" : "Top right"
        case .bottomLeft: russian ? "Слева внизу" : "Bottom left"
        case .bottomRight: russian ? "Справа внизу" : "Bottom right"
        case .oneThird: russian ? "Слева ⅓" : "Left ⅓"
        case .twoThirds: russian ? "Слева ⅔" : "Left ⅔"
        case .lastThird: russian ? "Справа ⅓" : "Right ⅓"
        case .lastTwoThirds: russian ? "Справа ⅔" : "Right ⅔"
        case .middleThird: russian ? "Центр ⅓" : "Middle ⅓"
        }
    }
    func frame(in visible:CGRect,gap:CGFloat,minimum:CGSize = .zero) -> CGRect {
        let g = min(32,max(0,gap),visible.width/10,visible.height/10)
        let area = visible.insetBy(dx:g,dy:g)
        let f = fraction
        let w = min(visible.width,max(minimum.width,((area.width+g)*f.width-g).rounded(.down)))
        let h = min(visible.height,max(minimum.height,((area.height+g)*f.height-g).rounded(.down)))
        let x = area.minX + (area.width + g) * f.midX - (w + g)/2
        let y = area.minY + (area.height + g) * f.midY - (h + g)/2
        return CGRect(x: min(visible.maxX-w,max(visible.minX,x.rounded())),
                      y: min(visible.maxY-h,max(visible.minY,y.rounded())),width:w,height:h)
    }
    static func flip(_ rect:CGRect, primaryTop:CGFloat) -> CGRect {
        CGRect(x:rect.minX,y:primaryTop-rect.maxY,width:rect.width,height:rect.height)
    }
}

enum WindowGrid:Int,CaseIterable,Identifiable {
    case two=2, three, four, six=6, lead=7
    var id:Int {rawValue}
    var slots:[WindowLayout] {
        switch self {
        case .two: [.left,.right]
        case .three: [.oneThird,.middleThird,.lastThird]
        case .four: [.topLeft,.topRight,.bottomLeft,.bottomRight]
        case .six: [.northWest,.northMid,.northEast,.southWest,.southMid,.southEast]
        case .lead: [.twoThirds,.northEast,.southEast]
        }
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .two:ru ? "Два столбца":"Two columns"
        case .three:ru ? "Три столбца":"Three columns"
        case .four: "2 × 2"
        case .six: "3 × 2"
        case .lead:ru ? "Основное и два справа":"Large with two on right"
        }
    }
}

struct WorkspaceFrame:Equatable,Sendable {
    let relative:CGRect
    init?(_ rect:CGRect,in screen:CGRect) {
        guard rect.width>=1,rect.height>=1,screen.width>=1,screen.height>=1,
              [rect.minX,rect.minY,rect.width,rect.height,screen.minX,screen.minY,screen.width,screen.height]
                .allSatisfy({$0.isFinite}),
              rect.intersects(screen) else {return nil}
        relative=CGRect(x:(rect.minX-screen.minX)/screen.width,y:(rect.minY-screen.minY)/screen.height,
                        width:rect.width/screen.width,height:rect.height/screen.height)
    }
    func restored(in area:CGRect)->CGRect {
        let w=min(area.width,max(1,(area.width*relative.width).rounded()))
        let h=min(area.height,max(1,(area.height*relative.height).rounded()))
        return CGRect(x:min(area.maxX-w,max(area.minX,(area.minX+area.width*relative.minX).rounded())),
                      y:min(area.maxY-h,max(area.minY,(area.minY+area.height*relative.minY).rounded())),
                      width:w,height:h)
    }
}
