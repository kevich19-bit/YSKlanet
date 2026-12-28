import Foundation
import CoreGraphics

@main
struct LayoutTests {
    static func main() {
        var count=0
        for width:CGFloat in [900,1024,1280,1440,1728,1920,2560,3840] {
            for height:CGFloat in [540,768,900,1080,1117,1440,2160] {
                for origin in [CGPoint.zero,CGPoint(x:-width,y:30),CGPoint(x:1728,y:-height),CGPoint(x:37,y:1117)] {
                    for gap:CGFloat in [0,8,16,24] {
                        for minimum in [CGSize.zero,CGSize(width:862,height:632)] {
                            let vis=CGRect(origin:origin,size:CGSize(width:width,height:height)).insetBy(dx:4,dy:23)
                            for mode in WindowLayout.allCases {
                                let rect=mode.frame(in:vis,gap:gap,minimum:minimum)
                                let flipped=WindowLayout.flip(rect,primaryTop:1117)
                                precondition(WindowLayout.flip(flipped,primaryTop:1117)==rect)
                                precondition(vis.contains(rect) && rect.width>0 && rect.height>0)
                                precondition(rect.width>=min(vis.width,minimum.width) && rect.height>=min(vis.height,minimum.height))
                                precondition(!mode.name(true).isEmpty && !mode.name(false).isEmpty)
                                count += 1
                            }
                            if minimum == .zero {
                                let left = WindowLayout.left.frame(in:vis,gap:gap)
                                let right = WindowLayout.right.frame(in:vis,gap:gap)
                                precondition(abs((right.minX-left.maxX)-gap)<=1)
                                precondition(WindowLayout.full.frame(in:vis,gap:gap)==vis.insetBy(dx:gap,dy:gap))
                            }
                        }
                    }
                }
            }
        }
        print("PASS Layout: \(count) fit and AX conversion cases across \(WindowLayout.allCases.count) layouts, 4 monitor locations and 4 gaps")
    }
}
