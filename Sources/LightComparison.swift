import CoreImage
import Foundation

/// A split SDR/EDR study inside our own rendering surface. The source might
/// itself be HDR, so clamp *both* regions in linear space before presentation.
enum LightComparison {
    static func position(_ x:Double,width:Double)->Double? {
        guard width.isFinite,width>=1,x.isFinite else {return nil}
        return min(0.94,max(0.06,x/width))
    }
    static func frame(_ source:CIImage,in area:CGRect,peak:Double,split:Double)->CIImage {
        guard !area.isInfinite,!area.isEmpty,!area.isNull,area.minX.isFinite,area.minY.isFinite,
              area.maxX.isFinite,area.maxY.isFinite else {return CIImage.empty()}
        let target=peak.isFinite ? min(2,max(1,peak)):1
        let ratio=split.isFinite ? min(1,max(0,split)):1
        let line=round(area.minX+area.width*ratio)
        let right=CGRect(x:line,y:area.minY,width:max(0,area.maxX-line),height:area.height)
        let normal=source.applyingFilter("CIColorClamp",parameters:["inputMaxComponents":CIVector(x:1,y:1,z:1,w:1)])
            .cropped(to:area)
        guard !right.isEmpty else {return normal}
        let lifted=source.applyingFilter("CIExposureAdjust",parameters:[kCIInputEVKey:log2(target)])
            .applyingFilter("CIColorClamp",parameters:["inputMaxComponents":CIVector(x:target,y:target,z:target,w:1)])
            .cropped(to:right)
        if line<=area.minX {return lifted.cropped(to:area)}
        let rule=CIImage(color:CIColor(red:0.98,green:0.32,blue:0.09))
            .cropped(to:CGRect(x:line-1,y:area.minY,width:2,height:area.height))
        return rule.composited(over:lifted.composited(over:normal)).cropped(to:area)
    }
}
