import CoreGraphics
import Foundation

/// Unit coordinates, upper left origin for both the still editor and live region.
struct ImageZone:Equatable,Sendable {
    let a:CGPoint
    let b:CGPoint
    static let whole=ImageZone(a:.zero,b:CGPoint(x:1,y:1))
    var rect:CGRect {CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(b.x-a.x),height:abs(b.y-a.y))}
    var valid:Bool {
        [a.x,a.y,b.x,b.y].allSatisfy{$0.isFinite && (0...1).contains($0)}
    }
    static func drag(_ start:CGPoint,_ end:CGPoint,within box:CGRect)->ImageZone? {
        guard box.width.isFinite,box.height.isFinite,box.width>=1,box.height>=1,box.contains(start),
              [end.x,end.y].allSatisfy(\.isFinite) else {return nil}
        func unit(_ p:CGPoint)->CGPoint {
            CGPoint(x:min(1,max(0,(p.x-box.minX)/box.width)),y:min(1,max(0,(p.y-box.minY)/box.height)))
        }
        let zone=ImageZone(a:unit(start),b:unit(end))
        return zone.valid ? zone:nil
    }
    static func center(ratio:CGFloat,in size:CGSize)->ImageZone {
        guard ratio.isFinite,(0.2...5).contains(ratio),size.width.isFinite,size.height.isFinite,size.width>0,size.height>0
        else {return .whole}
        let image=size.width/size.height
        let w=min(1,ratio/image),h=min(1,image/ratio)
        return ImageZone(a:.init(x:(1-w)/2,y:(1-h)/2),b:.init(x:(1+w)/2,y:(1+h)/2))
    }
    func inBox(_ bounds:CGRect)->CGRect {
        CGRect(x:bounds.minX+rect.minX*bounds.width,y:bounds.minY+rect.minY*bounds.height,
               width:rect.width*bounds.width,height:rect.height*bounds.height)
    }
    func pixels(_ image:CGImage)->CGRect? {
        guard valid,rect.width>0,rect.height>0 else {return nil}
        let frame=CGRect(x:0,y:0,width:image.width,height:image.height)
        let result=inBox(frame).integral.intersection(frame)
        guard !result.isNull,result.width>0,result.height>0 else {return nil}
        return result
    }
    func crop(_ image:CGImage)->CGImage? {
        guard let bounds=pixels(image) else {return nil}
        if self == .whole {return image}
        return image.cropping(to:bounds)
    }
}

enum FrameInstrument:String,CaseIterable,Identifiable,Sendable {
    case crop,mask,outline,arrow
    var id:String {rawValue}
    var icon:String {
        switch self {case .crop:"crop";case .mask:"rectangle.fill";case .outline:"rectangle";case .arrow:"arrow.up.right"}
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .crop:ru ? "Кадрировать":"Crop"
        case .mask:ru ? "Закрыть":"Mask"
        case .outline:ru ? "Рамка":"Outline"
        case .arrow:ru ? "Стрелка":"Arrow"
        }
    }
}

struct FrameMark:Equatable,Sendable {
    let kind:FrameInstrument
    let zone:ImageZone
    func visible(in size:CGSize)->Bool {
        let w=zone.rect.width*size.width,h=zone.rect.height*size.height
        return zone.valid && (kind == .arrow ? hypot(w,h)>5:w>=3 && h>=3)
    }
    func arrow(in box:CGRect,thickness:CGFloat)->CGPath {
        let p=CGPoint(x:box.minX+zone.a.x*box.width,y:box.minY+zone.a.y*box.height)
        let q=CGPoint(x:box.minX+zone.b.x*box.width,y:box.minY+zone.b.y*box.height)
        let direction=atan2(q.y-p.y,q.x-p.x)
        let wing=min(hypot(q.x-p.x,q.y-p.y)*0.45,thickness*4.8)
        let path=CGMutablePath();path.move(to:p);path.addLine(to:q)
        for theta in [direction-0.52,direction+0.52] {
            path.move(to:q)
            path.addLine(to:CGPoint(x:q.x-cos(theta)*wing,y:q.y-sin(theta)*wing))
        }
        return path
    }
}

enum FrameCanvas {
    static let limit=32
    static func stroke(in size:CGSize)->CGFloat {
        min(22,max(1.5,min(size.width,size.height)/158))
    }
    static func zone(_ marks:[FrameMark])->ImageZone {marks.last(where:{$0.kind == .crop})?.zone ?? .whole}
    static func maskBox(_ zone:ImageZone,in box:CGRect)->CGRect {
        zone.inBox(box).integral.insetBy(dx:-1,dy:-1).intersection(box)
    }
    /// Render to a fresh bitmap, so a saved image has no layers, previous pixels,
    /// embedded preview or inherited file metadata. Opaque masks are always last.
    static func flatten(_ input:CGImage,marks:[FrameMark],quarterTurns:Int=0,mirror:Bool=false)->CGImage? {
        guard input.width<=4096,input.height<=4096,marks.count<=limit,
              marks.allSatisfy({$0.zone.valid}),let crop=zone(marks).pixels(input),
              let image=input.cropping(to:crop),let color=CGColorSpace(name:CGColorSpace.sRGB) else {return nil}
        let turns=((quarterTurns%4)+4)%4
        let w=turns%2==0 ? image.width:image.height,h=turns%2==0 ? image.height:image.width
        guard let output=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:color,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else {return nil}
        output.translateBy(x:CGFloat(w)/2,y:CGFloat(h)/2)
        output.rotate(by:-CGFloat(turns) * .pi / 2)
        if mirror {output.scaleBy(x:-1,y:1)}
        output.translateBy(x:-crop.width/2,y:-crop.height/2)
        output.interpolationQuality = .none
        output.draw(image,in:CGRect(origin:.zero,size:crop.size))
        output.translateBy(x:-crop.minX,y:crop.height+crop.minY)
        output.scaleBy(x:1,y:-1)
        let full=CGRect(x:0,y:0,width:input.width,height:input.height)
        let ink=CGColor(red:1,green:0.46,blue:0.12,alpha:1)
        let width=stroke(in:full.size)
        output.setStrokeColor(ink);output.setLineWidth(width)
        output.setLineCap(.round);output.setLineJoin(.round)
        for mark in marks {
            switch mark.kind {
            case .arrow:
                output.addPath(mark.arrow(in:full,thickness:width))
                output.strokePath()
            case .outline:output.stroke(mark.zone.inBox(full))
            case .crop,.mask:break
            }
        }
        output.setAllowsAntialiasing(false)
        output.setShouldAntialias(false)
        output.setBlendMode(.copy)
        output.setFillColor(CGColor(red:0,green:0,blue:0,alpha:1))
        for mark in marks where mark.kind == .mask {
            guard mark.zone.rect.width>0,mark.zone.rect.height>0 else {return nil}
            output.fill(maskBox(mark.zone,in:full))
        }
        return output.makeImage()
    }
}
