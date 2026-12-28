import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import Observation

struct ClipSummary:Sendable {
    enum Kind:Sendable {case image, movie, audio, capture}
    let kind:Kind
    var name:String
    var format:String
    var bytes:Int64=0
    var width=0
    var height=0
    var fps:Double?
    var seconds:Double?
    var audioTracks=0
    var codec=""
    var frame:CGImage?
    var frameTime:Double?
    var sizeText:String { width>0 && height>0 ? "\(width) × \(height)" : "—" }
    var rateText:String {fps.map{ String(format:"%.3f",$0).replacingOccurrences(of:"\\.?0+$",with:"",options:.regularExpression)+" fps" } ?? "—"}
    var durationText:String { seconds.map{StudioFile.timeString($0)} ?? "—" }
    var report:String {
        [name,format,codec,width>0 ? sizeText:"",fps == nil ? "":rateText,seconds == nil ? "":durationText,
         bytes>0 ? StudioFile.byteString(bytes):""].filter{!$0.isEmpty}.joined(separator:" · ")
    }
    static func captured(_ image:CGImage,name:String)->Self {
        ClipSummary(kind:.capture,name:name,format:"PNG",width:image.width,height:image.height,frame:image)
    }
}

enum FrameProcessor {
    enum Problem:Error {case unsupported,unreadable,tooBig,changing,noImage}
    static let maxStillBytes:Int64=80*1024*1024
    static let maxPixels=84_000_000
    static func sane(_ w:Int,_ h:Int)->Bool { w>0 && h>0 && w<=32768 && h<=32768 && w<=maxPixels/h }
    static func thumbnail(_ url:URL,stamp:FileStamp) throws -> ClipSummary {
        guard stamp.size<=maxStillBytes else {throw Problem.tooBig}
        guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let uti=CGImageSourceGetType(source),UTType(uti as String)?.conforms(to:.image)==true,
              let meta=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=meta[kCGImagePropertyPixelWidth] as? Int,let h=meta[kCGImagePropertyPixelHeight] as? Int
        else {throw Problem.unreadable}
        guard sane(w,h) else {throw Problem.tooBig}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceCreateThumbnailWithTransform:true,
                                    kCGImageSourceThumbnailMaxPixelSize:4096,
                                    kCGImageSourceShouldCacheImmediately:true]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else {throw Problem.noImage}
        let rotated=[5,6,7,8].contains(meta[kCGImagePropertyOrientation] as? Int ?? 1)
        return ClipSummary(kind:.image,name:url.lastPathComponent,format:UTType(uti as String)?.preferredFilenameExtension?.uppercased() ?? "Image",
                           bytes:stamp.size,width:rotated ? h:w,height:rotated ? w:h,frame:image)
    }
    static func asset(_ url:URL)->AVURLAsset {
        AVURLAsset(url:url,options:[
            AVURLAssetReferenceRestrictionsKey:AVAssetReferenceRestrictions.forbidAll.rawValue,
            AVURLAssetShouldSupportAliasDataReferencesKey:false,
            AVURLAssetAllowsCellularAccessKey:false,AVURLAssetAllowsExpensiveNetworkAccessKey:false,
            AVURLAssetAllowsConstrainedNetworkAccessKey:false])
    }
    static func videoFrame(_ asset:AVURLAsset,at seconds:Double,rate:Double?) async throws -> (CGImage,Double) {
        guard seconds.isFinite,(0...315_360_000).contains(seconds),asset.url.isFileURL else {throw Problem.unsupported}
        let generator=AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform=true
        generator.maximumSize=CGSize(width:4096,height:4096)
        let tolerance=CMTime(seconds:1/max(1,rate ?? 24),preferredTimescale:60_000)
        generator.requestedTimeToleranceBefore=tolerance
        generator.requestedTimeToleranceAfter=tolerance
        let shot=try await generator.image(at:CMTime(seconds:seconds,preferredTimescale:60_000))
        return (shot.image,shot.actualTime.seconds.isFinite ? shot.actualTime.seconds:seconds)
    }
    static func inspect(_ url:URL) async throws -> ClipSummary {
        let type=url.pathExtension.lowercased()
        guard StudioFile.readable.contains(type),url.isFileURL, let stamp=FileStamp.read(url),stamp.size>0 else {throw Problem.unsupported}
        if StudioFile.still.contains(type) {
            let frame=try thumbnail(url,stamp:stamp)
            guard FileStamp.read(url)==stamp else {throw Problem.changing}
            return frame
        }
        let source=asset(url)
        let video=try await source.loadTracks(withMediaType:.video)
        let audio=try await source.loadTracks(withMediaType:.audio)
        guard !video.isEmpty || !audio.isEmpty else {throw Problem.unsupported}
        let duration=try await source.load(.duration).seconds
        var info=ClipSummary(kind:video.isEmpty ? .audio:.movie,name:url.lastPathComponent,format:type.uppercased(),bytes:stamp.size)
        if duration.isFinite && duration>=0 && duration<315_360_000 {info.seconds=duration}
        info.audioTracks=audio.count
        if let track=video.first {
            let natural=try await track.load(.naturalSize)
            let transform=try await track.load(.preferredTransform)
            let bounds=CGRect(origin:.zero,size:natural).applying(transform)
            guard bounds.width.isFinite,bounds.height.isFinite,(1...32768).contains(bounds.width),
                  (1...32768).contains(bounds.height) else {throw Problem.tooBig}
            info.width=Int(bounds.width.rounded())
            info.height=Int(bounds.height.rounded())
            guard sane(info.width,info.height) else {throw Problem.tooBig}
            let fps=Double(try await track.load(.nominalFrameRate))
            if fps.isFinite,fps>0,fps<10000 {info.fps=fps}
            if let desc=try await track.load(.formatDescriptions).first {
                let code=CMFormatDescriptionGetMediaSubType(desc)
                let bytes=[24,16,8,0].map{ UInt8(truncatingIfNeeded:code >> $0) }
                if bytes.allSatisfy({ (32...126).contains($0) }) {info.codec=String(decoding:bytes,as:UTF8.self)}
            }
            try Task.checkCancellation()
            if let capture=try? await videoFrame(source,at:0,rate:info.fps) {
                info.frame=capture.0;info.frameTime=capture.1
            }
        }
        guard FileStamp.read(url)==stamp else {throw Problem.changing}
        return info
    }
    static let stillFormats:[String:UTType]=["jpg":.jpeg,"png":.png,"heic":.heic,"tiff":.tiff]
    static func pictureData(_ cg:CGImage,as type:String)->Data? {
        guard let format=stillFormats[type],sane(cg.width,cg.height) else {return nil}
        let output=NSMutableData()
        let identifier=format.identifier
        guard let destination=CGImageDestinationCreateWithData(output,identifier as CFString,1,nil) else {return nil}
        let options:[CFString:Any]=[kCGImageDestinationLossyCompressionQuality:0.94]
        CGImageDestinationAddImage(destination,cg,options as CFDictionary)
        guard CGImageDestinationFinalize(destination),output.length<=maxStillBytes else {return nil}
        return output as Data
    }
    static func codes(_ image:CGImage) throws ->String {
        guard sane(image.width,image.height) else {throw Problem.tooBig}
        let request=VNDetectBarcodesRequest()
        request.symbologies=[.qr,.aztec,.code128,.dataMatrix,.ean8,.ean13,.pdf417,.upce]
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
        var seen=Set<String>()
        var lines=[String]()
        for item in (request.results ?? []).prefix(16) {
            guard let value=item.payloadStringValue,value.utf8.count<=4096,!value.isEmpty,
                  seen.insert(value).inserted else {continue}
            // Payloads are inert text, never URL, shortcut, command or pasteboard actions.
            let plain=String(value.unicodeScalars.map{scalar in
                CharacterSet.controlCharacters.contains(scalar) || scalar.properties.generalCategory == .format ?
                    Character(" "):Character(scalar)
            })
            lines.append(plain)
        }
        return lines.joined(separator:"\n")
    }
    static func recognize(_ image:CGImage,russianFirst:Bool) throws -> String {
        guard sane(image.width,image.height) else {throw Problem.tooBig}
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection=true
        let languages=try request.supportedRecognitionLanguages()
        let order=russianFirst ? ["ru-RU","en-US"]:["en-US","ru-RU"]
        let matching=order.filter{languages.contains($0)}
        if !matching.isEmpty {request.recognitionLanguages=matching}
        let handler=VNImageRequestHandler(cgImage:image,options:[:])
        try handler.perform([request])
        let lines=(request.results ?? []).prefix(2000).compactMap{$0.topCandidates(1).first?.string}
        return String(lines.joined(separator:"\n").prefix(64_000))
    }
}

@Observable @MainActor
final class MediaDesk {
    enum State {case idle, reading, frame, text, exporting, capture}
    enum Warning {case read, size, changed, empty, text, save, shot}
    private(set) var access:LocalAccess?
    private(set) var summary:ClipSummary?
    private(set) var state:State = .idle
    var warning:Warning?
    var text=""
    private var original:CGImage?
    private(set) var codeResult=false
    var adjusted:Bool {original != nil}
    var position=0.0
    var busy:Bool {state != .idle}
    @ObservationIgnored private var currentTask:Task<Void,Never>?
    @ObservationIgnored private var picture:WindowPicture?
    func load(_ file:LocalAccess) {
        clear()
        guard file.kind == .file,!file.closed else {file.close();warning = .read;return}
        state = .reading;access=file
        let url=file.url
        currentTask=Task { [weak self] in
            do {
                let summary=try await FrameProcessor.inspect(url)
                guard !Task.isCancelled,let self else {return}
                self.summary=summary
                if summary.kind == .image {file.close();self.access=nil}
                self.state = .idle
            } catch {
                guard !Task.isCancelled,let self else {return}
                file.close();self.access=nil
                switch error {
                case FrameProcessor.Problem.tooBig: self.warning = .size
                case FrameProcessor.Problem.changing: self.warning = .changed
                default:self.warning = .read
                }
                self.state = .idle
            }
        }
    }
    func resetWithImage(_ image:CGImage,name:String) {
        clear()
        summary = .captured(image,name:name)
    }
    func step(_ delta:Int) {
        guard !busy,let info=summary,info.kind == .movie,let length=info.seconds,
              length.isFinite,length>0,let fps=info.fps,fps.isFinite,fps>0,[-1,1].contains(delta) else {return}
        let at=info.frameTime ?? position
        position=min(max(0,length-1/fps),max(0,at+Double(delta)/fps))
        getFrame()
    }
    func getFrame() {
        guard !busy,let file=access,!file.closed,let info=summary,info.kind == .movie,let length=info.seconds else {return}
        let url=file.url
        let at=min(max(0,length-1/(info.fps ?? 30)),max(0,position))
        state = .frame;warning=nil
        currentTask=Task { [weak self] in
            let capture=await Task.detached(priority:.userInitiated){
                guard let stamp=FileStamp.read(url) else {return nil as (CGImage,Double)?}
                let result=try? await FrameProcessor.videoFrame(FrameProcessor.asset(url),at:at,rate:info.fps)
                return stamp==FileStamp.read(url) ? result:nil
            }.value
            guard !Task.isCancelled,let self else {return}
            self.state = .idle
            guard let capture else {self.warning = .read;return}
            self.text="";self.original=nil;self.codeResult=false
            self.summary?.frame=capture.0
            self.summary?.frameTime=capture.1
        }
    }
    @discardableResult
    func replaceFrame(_ prior:CGImage,with result:CGImage)->Bool {
        guard !busy,let frame=summary?.frame,frame === prior,
              result.width<=4096,result.height<=4096 else {return false}
        if original==nil {original=frame}
        summary?.frame=result
        text="";warning=nil;codeResult=false
        return true
    }
    func restoreFrame() {
        guard !busy,let original else {return}
        summary?.frame=original
        self.original=nil;text="";warning=nil;codeResult=false
    }
    func rotate(mirror:Bool=false) {
        guard !busy,let image=summary?.frame else {return}
        state = .frame;warning=nil
        currentTask=Task { [weak self] in
            let result=await Task.detached(priority:.userInitiated){
                FrameCanvas.flatten(image,marks:[],quarterTurns:mirror ? 0:1,mirror:mirror)
            }.value
            guard let self,!Task.isCancelled else {return}
            state = .idle
            guard let result,replaceFrame(image,with:result) else {warning = .read;return}
        }
    }
    func ocr(ru:Bool,barcodes:Bool=false) {
        guard !busy,let image=summary?.frame else {return}
        state = .text;warning=nil
        currentTask=Task { [weak self] in
            let result=await Task.detached(priority:.userInitiated){
                try? barcodes ? FrameProcessor.codes(image):FrameProcessor.recognize(image,russianFirst:ru)
            }.value
            guard !Task.isCancelled,let self else {return}
            self.state = .idle
            guard let result else {self.warning = .text;return}
            self.codeResult=barcodes
            self.text=result
            if result.isEmpty {self.warning = .empty}
        }
    }
    func copyImage(using model:EdgeModel) {
        guard !busy,let image=summary?.frame else {return}
        state = .exporting;warning=nil
        currentTask=Task { [weak self,weak model] in
            let data=await Task.detached(priority:.userInitiated){FrameProcessor.pictureData(image,as:"png")}.value
            guard !Task.isCancelled,let self,let model else {return}
            state = .idle
            guard let data,!model.suspended,model.settingsVisible,NSApp.isActive else {warning = .save;return}
            let board=NSPasteboard.general
            board.clearContents()
            if board.setData(data,forType:.png) {model.flash(model.l("Кадр скопирован","Frame copied"))}
            else {warning = .save}
        }
    }
    func export(_ ext:String,using model:EdgeModel) {
        guard !busy,let image=summary?.frame else {return}
        state = .exporting;warning=nil
        currentTask=Task { [weak self,weak model] in
            let data=await Task.detached(priority:.userInitiated){FrameProcessor.pictureData(image,as:ext)}.value
            guard !Task.isCancelled,let self,let model else {return}
            self.state = .idle
            guard let data else {self.warning = .save;return}
            model.saveAs(data,name:"YSKlanet",ext:ext)
        }
    }
    var hasUnexportedWork:Bool {adjusted || summary?.kind == .capture || !text.isEmpty}
    func cancelCapture() {if state == .capture {picture?.cancel()}}
    func capture(ru:Bool) {
        guard !busy else {return}
        state = .capture;warning=nil
        let session=WindowPicture()
        picture=session
        session.start { [weak self] result in
            guard let self else {return}
            self.picture=nil;self.state = .idle
            switch result {
            case .success(let image): self.resetWithImage(image,name:ru ? "Снимок окна":"Window capture")
            case .cancel: break
            case .failure: self.warning = .shot
            }
        }
    }
    func clear() {
        currentTask?.cancel();currentTask=nil
        picture?.cancel();picture=nil
        access?.close();access=nil
        original=nil;codeResult=false
        summary=nil;text="";position=0;warning=nil;state = .idle
    }
    #if EDGE_PREVIEWS
    func illustrate(_ frame:CGImage) {
        summary=ClipSummary(kind:.movie,name:"Сборка · дубль 04.mov",format:"MOV",bytes:83_146_102,
                            width:3840,height:2160,fps:60,seconds:38.52,audioTracks:1,codec:"hvc1",frame:frame,frameTime:8.75)
        position=8.75
    }
    #endif
}
