// Optional proof tool, not bundled in either application.
import Foundation
import CoreGraphics
import Metal
import ImageIO
import UniformTypeIdentifiers

@main
struct RenderMatrix {
    enum Failure:Error {case args,texture,content,export}
    static func main() throws {
        let options=CommandLine.arguments
        guard options.count==2 || (options.count==3 && options[2]=="--proofs") else {throw Failure.args}
        let output=URL(fileURLWithPath:options[1],isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let gpu=try MatrixScene()
        func draw(_ mark:StudioMark,edge:Int,small:Bool=false,aim:SIMD2<Float> = .zero,tag:String="")throws {
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:edge,height:edge,mipmapped:false)
            d.usage = .renderTarget
            d.storageMode = .shared
            guard let texture=gpu.device.makeTexture(descriptor:d) else {throw Failure.texture}
            let depth=try gpu.depthTexture(edge)
            let command=try gpu.encode(to:texture,depthTexture:depth,mark:mark,aim:aim,compact:small)
            command.commit()
            command.waitUntilCompleted()
            if let error=command.error {throw error}
            var pixels=[UInt8](repeating:0,count:edge*edge*4)
            pixels.withUnsafeMutableBytes{data in
                texture.getBytes(data.baseAddress!,bytesPerRow:edge*4,from:MTLRegionMake2D(0,0,edge,edge),mipmapLevel:0)
            }
            var lit=0,edgeCount=0,cold=0,warm=0
            for i in stride(from:0,to:pixels.count,by:4) {
                guard max(pixels[i],pixels[i+1],pixels[i+2])<=pixels[i+3] else {throw Failure.content}
                if pixels[i+3]>64 {
                    lit+=1
                    if Int(pixels[i])>Int(pixels[i+2])+35 {cold+=1}
                    if Int(pixels[i+2])>Int(pixels[i])+35 {warm+=1}
                    let x=i/4%edge,y=i/4/edge
                    if min(x,y,edge-1-x,edge-1-y)<2 {edgeCount+=1}
                }
            }
            let name=mark.asset+(small ? "Small":"")+tag
            let url=output.appendingPathComponent(name).appendingPathExtension("png")
            guard let rgb=CGColorSpace(name:CGColorSpace.sRGB),
                  let data=CGDataProvider(data:Data(pixels) as CFData),
                  let img=CGImage(width:edge,height:edge,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:edge*4,
                                  space:rgb,bitmapInfo:[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue)],
                                  provider:data,decode:nil,shouldInterpolate:true,intent:.defaultIntent),
                  let out=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil) else {
                throw Failure.export
            }
            CGImageDestinationAddImage(out,img,nil)
            guard CGImageDestinationFinalize(out) else {throw Failure.export}
            print(name,"coverage",lit*100/edge/edge,"edge pixels",edgeCount,"copper",warm,"blue",cold,
                  "gpu-ms",String(format:"%.3f",1000*(command.gpuEndTime-command.gpuStartTime)))
            guard lit>edge*edge/50,cold>100,warm>100,edgeCount==0 else {throw Failure.content}
        }
        for mark in StudioMark.allCases where mark.isMatrix {
            try draw(mark,edge:848)
            try draw(mark,edge:320,small:true)
        }
        if options.count==3 {
            for mark in StudioMark.allCases where mark.isMatrix {
                for i in -2...2 {for j in -2...2 {
                    try draw(mark,edge:352,aim:.init(Float(i)*0.525,Float(j)*0.525),tag:"-\(i)-\(j)")
                }}
            }
        }
    }
}
