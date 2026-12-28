import AppKit

// The icons and their labels are live Finder items, not part of this artwork.
let args = CommandLine.arguments
precondition(args.count == 3)
let brand = NSImage(contentsOfFile: args[1])!
func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

let w = 720, h = 480
for scale in 1...2 {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w*scale, pixelsHigh: h*scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    func rect(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
        NSRect(x:x, y:CGFloat(h)-top-height, width:width, height:height)
    }
    func label(_ value: String, _ x: CGFloat, _ top: CGFloat, _ size: CGFloat,
               _ weight: NSFont.Weight, _ color: Int, centered: Bool = false) {
        let attrs: [NSAttributedString.Key:Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: rgb(color)
        ]
        let s = value as NSString
        let box = s.size(withAttributes: attrs)
        s.draw(at: NSPoint(x: x-(centered ? box.width/2 : 0), y:CGFloat(h)-top-box.height),withAttributes:attrs)
    }
    NSGradient(starting:rgb(0xFFFFFF),ending:rgb(0xEFF3F8))!.draw(in:rect(0,0,720,480),angle:-90)
    NSGradient(starting:rgb(0x081627),ending:rgb(0x182F4A))!.draw(in:rect(0,0,720,70),angle:0)
    brand.draw(in:rect(19,5,60,60),from:.zero,operation:.sourceOver,fraction:1)
    label("YSKlanet",84,21,22,.bold,0xF5F8FC)
    label("7.1.1",194,26,15,.semibold,0xFFAB70)
    label("macOS 14+    /    Apple Silicon + Intel",441,27,13,.medium,0xDBE5F3)
    let ink = 0x112A44, quiet = 0x425974
    label("Перетащите в «Программы»",360,107,19,.semibold,ink,centered:true)
    label("Drag to Applications",360,135,15,.medium,quiet,centered:true)
    let line = NSBezierPath()
    line.lineWidth = 3.5
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    line.move(to: NSPoint(x:227,y:300))
    line.line(to: NSPoint(x:493,y:300))
    line.move(to: NSPoint(x:478,y:314))
    line.line(to: NSPoint(x:493,y:300))
    line.line(to: NSPoint(x:478,y:286))
    rgb(0xBD531A).setStroke()
    line.stroke()
    rgb(0xC6D1DD).setFill()
    rect(38,269,644,1).fill()
    label("По желанию",360,319,17,.semibold,ink,centered:true)
    label("Окна и датчики — перенесите",360,344,14,.regular,quiet,centered:true)
    label("помощник в ту же папку.",360,363,14,.regular,quiet,centered:true)
    label("Optional · Drag the helper to the same",360,396,13,.medium,quiet,centered:true)
    label("folder for window tools and sensors.",360,414,13,.medium,quiet,centered:true)
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    let path = URL(fileURLWithPath:args[2]).appendingPathComponent("finder-\(scale)x.png")
    try image.representation(using:.png,properties:[:])!.write(to:path)
}
