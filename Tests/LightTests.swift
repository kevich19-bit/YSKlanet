import Foundation
import CoreImage

enum LightTests {
    static func run(software:Bool)->Bool {
        guard let cs=CGColorSpace(name:CGColorSpace.extendedLinearSRGB) else {return false}
        let context=CIContext(options:[.workingColorSpace:cs,.useSoftwareRenderer:software,.cacheIntermediates:false])
        let area=CGRect(x:0,y:0,width:16,height:2)
        var cases=0
        for value in [0.0,0.5,1.0,1.3,3] {
            guard let rgba=CIColor(red:value,green:value,blue:value,alpha:1,colorSpace:cs) else {return false}
            let source=CIImage(color:rgba).cropped(to:area)
            for request in [0.0,1,1.25,1.5,2,3,Double.nan,Double.infinity] {
                for split in [0.0,0.25,0.5,0.75,1,Double.nan] {
                    let result=LightComparison.frame(source,in:area,peak:request,split:split)
                    guard result.extent==area else {return false}
                    let gain=request.isFinite ? min(2,max(1,request)):1
                    let cut=split.isFinite ? Int(split*16):16
                    var pixels=[Float](repeating:0,count:16*2*4)
                    pixels.withUnsafeMutableBytes {p in
                        context.render(result,toBitmap:p.baseAddress!,rowBytes:16*16,bounds:area,format:.RGBAf,colorSpace:cs)
                    }
                    for column in 0..<16 {
                        if (1..<16).contains(cut) && abs(Double(column)+0.5-Double(cut))<1 {continue}
                        let expected=Float(min(1,value)*(column>=cut ? gain:1))
                        for y in 0...1 {
                            let index=4*(16*y+column)
                            for c in 0..<3 {
                                guard abs(pixels[index+c]-expected)<0.008 else {
                                    print("FAIL EDR: rgb",pixels[index+c],"want",expected,"source",value,"request",request,"split",split,"column",column)
                                    return false
                                }
                            }
                            guard pixels[index+3]==1 else {
                                print("FAIL EDR: alpha",pixels[index+3],"source",value,"request",request,"split",split,"column",column)
                                return false
                            }
                            cases+=1
                        }
                    }
                }
            }
        }
        for width in [0.0,1,600,1512,3024,3840,6016,Double.infinity,Double.nan] {
            for x in [-1.0,0,45,300,800,5500,7000,Double.nan] {
                let v=LightComparison.position(x,width:width)
                if width>=1 && width.isFinite && x.isFinite {
                    guard v==min(0.94,max(0.06,x/width)) else {return false}
                } else if v != nil {return false}
            }
        }
        print("PASS EDR: \(cases) linear pixels, SDR ceiling, gains, split and nonfinite inputs; 72 divider positions; software=\(software)")
        return cases==7200
    }
}
