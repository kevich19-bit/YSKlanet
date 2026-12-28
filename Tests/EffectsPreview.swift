#if EDGE_PREVIEWS
import AppKit
import ImageIO

// Renders the app's own vector animation in an offscreen context. No display sampling.
@MainActor
enum EffectsPreview {
    static func render() throws {
        let output = URL(fileURLWithPath:".build/Previews/turns.gif")
        let total = 96
        guard let dest = CGImageDestinationCreateWithURL(output as CFURL,"com.compuserve.gif" as CFString,total,nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let info = [kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]]
        CGImageDestinationSetProperties(dest,info as CFDictionary)
        let effects = TurnEffect.allCases.filter { $0 != .off }
        let names=effects.map{$0.names.0}
        let height=246*((effects.count+4)/5)
        let frame = CGRect(x:0,y:0,width:1050,height:height)
        let canvas = TurnCanvas(frame:NSRect(x:0,y:0,width:202,height:184))
        canvas.point = CGPoint(x:101,y:92)
        canvas.amount = 0.53
        for n in 0..<total {
            try autoreleasepool {
                guard let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1050,pixelsHigh:height,
                    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
                    let context = NSGraphicsContext(bitmapImageRep:bitmap) else { throw CocoaError(.coderInvalidValue) }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                let c = context.cgContext
                NSColor(srgbRed:0.03,green:0.09,blue:0.16,alpha:1).setFill()
                frame.fill()
                let position = n/24
                canvas.vertical = position == 1 || position == 3
                canvas.direction = position < 2 ? 1 : -1
                canvas.progress = min(1,Double(n%24)/17.0)
                for (i,effect) in effects.enumerated() {
                    let x = Double(i%5)*210
                    c.saveGState()
                    c.translateBy(x:0,y:Double(height-246*(1+i/5)))
                    if !i.isMultiple(of:5) {
                        NSColor.white.withAlphaComponent(0.17).setFill()
                        NSRect(x:x,y:19,width:1,height:208).fill()
                    }
                    c.saveGState()
                    c.translateBy(x:x+4,y:50)
                    c.clip(to:canvas.bounds)
                    c.beginTransparencyLayer(auxiliaryInfo:nil)
                    canvas.kind = effect
                    canvas.draw(canvas.bounds)
                    c.endTransparencyLayer()
                    c.restoreGState()
                    let label = names[i] as NSString
                    let font=(PlanetType.ui.face(16,weight:675) as NSFont?) ?? .systemFont(ofSize:16,weight:.medium)
                    let attrs:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor.white]
                    let size = label.size(withAttributes:attrs)
                    label.draw(at:NSPoint(x:x+105-size.width/2,y:24),withAttributes:attrs)
                    let arrow = NSBezierPath()
                    for (n,p) in [(0,0),(0,-23),(5,-18),(10,-28),(14,-26),(9,-16),(17,-16)].enumerated() {
                        let spot = NSPoint(x:x+105+Double(p.0),y:142+Double(p.1))
                        if n == 0 { arrow.move(to:spot) } else { arrow.line(to:spot) }
                    }
                    arrow.close()
                    arrow.lineWidth = 2
                    NSColor.black.setStroke()
                    arrow.stroke()
                    NSColor.white.setFill()
                    arrow.fill()
                    c.restoreGState()
                }
                NSGraphicsContext.restoreGraphicsState()
                guard let image = bitmap.cgImage else { throw CocoaError(.coderInvalidValue) }
                CGImageDestinationAddImage(dest,image,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.04]] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
#endif

#if EDGE_PREVIEWS
import SwiftUI
struct EdgeProof:View {
    var body:some View {
        VStack(spacing:16) {
            ForEach([PerimeterStyle.frost,.garland,.aurora],id:\.self){style in
                HStack(spacing:16) {
                    ForEach([false,true],id:\.self) {light in
                        ZStack {
                            (light ? Color(hex:0xDFE8ED):Color(hex:0x0B192B))
                            PerimeterPreview(options:.preset(style),moving:false,progress:nil)
                            Text(style.label(true)).font(.planet(20,675)).foregroundStyle(light ? Color(hex:0x17293F):Color.white)
                        }.clipShape(RoundedRectangle(cornerRadius:10))
                    }
                }
            }
        }.padding(16).background(Color(hex:0x070E18))
    }
}
#endif
