// Offline reference frames. No generated code, cache, or graphics driver required to build the app.
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

@main
struct RenderPlanet {
    enum Failure: Error { case texture, export, content, arguments }
    static func main() {
        do { try export() }
        catch { print("Renderer failed",error); exit(1) }
    }
    private static func export() throws {
        let options = CommandLine.arguments
        guard options.count == 2 || (options.count == 3 && options[2] == "--proofs") else {
            throw Failure.arguments
        }
        let root = URL(fileURLWithPath: options[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let gpu = try PlanetMetal()
        func render(_ name: String, edge: Int, aa: Int, aim: SIMD2<Float> = .zero, icon: Bool = false) throws {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: edge, height: edge, mipmapped: false)
            d.usage = [.shaderWrite, .shaderRead]
            d.storageMode = .shared
            guard let texture = gpu.device.makeTexture(descriptor: d) else { throw Failure.texture }
            let job = try gpu.encode(to: texture, aim: aim, icon: icon, samples: aa)
            job.commit()
            job.waitUntilCompleted()
            if let error = job.error { throw error }
            var bytes = [UInt8](repeating: 0, count: edge*edge*4)
            bytes.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!, bytesPerRow: edge*4, from: MTLRegionMake2D(0,0,edge,edge), mipmapLevel: 0)
            }
            guard bytes[3] == 0, bytes[(edge/2*edge+edge/2)*4+3] == 255 else { throw Failure.content }
            var solid = 0
            for i in stride(from:0,to:bytes.count,by:4) {
                guard max(bytes[i],bytes[i+1],bytes[i+2])<=bytes[i+3] else { throw Failure.content }
                if bytes[i+3]==255 {solid+=1}
            }
            guard solid > edge*edge/4,solid < edge*edge*9/10 else { throw Failure.content }
            let ms = (job.gpuEndTime-job.gpuStartTime)*1000
            let url = root.appendingPathComponent(name).appendingPathExtension("png")
            guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
                  let data = CGDataProvider(data: Data(bytes) as CFData),
                  let cg = CGImage(width: edge, height: edge, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: edge*4,
                                   space: rgb, bitmapInfo: .init(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                   provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
                  let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw Failure.export
            }
            CGImageDestinationAddImage(out,cg,nil)
            guard CGImageDestinationFinalize(out) else { throw Failure.export }
            print(name,edge,"pixels",aa*aa,"rays per pixel",String(format:"%.2f ms on GPU",ms))
        }
        try render("Planet",edge:1024,aa:4,icon:true)
        try render("PlanetStill",edge:768,aa:3)
        if options.count == 3 {
            for y in -1...1 {
                for x in -1...1 {
                    try render("pose-\(x)-\(y)",edge:416,aa:1,aim:SIMD2(Float(x),Float(y)))
                }
            }
        }
    }
}
