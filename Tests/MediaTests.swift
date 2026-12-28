import AppKit
import AVFoundation
import CoreVideo
import CoreImage
import ImageIO

@MainActor
enum MediaTests {
    private static func textImage()->CGImage {
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1180,pixelsHigh:340,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSColor.white.setFill()
        CGRect(x:0,y:0,width:1180,height:340).fill()
        ("PLANET STUDIO 2026" as NSString).draw(at:CGPoint(x:75,y:190),withAttributes:[.font:NSFont.systemFont(ofSize:73),.foregroundColor:NSColor.black])
        ("МОНТАЖ ВЫПУСКА" as NSString).draw(at:CGPoint(x:75,y:64),withAttributes:[.font:NSFont.systemFont(ofSize:73),.foregroundColor:NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.cgImage!
    }

    private static func checkStereo(_ tone:[Float],_ expected:[Double],_ check:(Bool,String)->Void) {
        let n=AVAudioFrameCount(AudioBands.window)
        let stereo=AVAudioFormat(standardFormatWithSampleRate:44100,channels:2)!
        let buffer=AVAudioPCMBuffer(pcmFormat:stereo,frameCapacity:n+1)!
        let parts=buffer.floatChannelData!
        check(AudioBands.peaks(buffer).isEmpty,"Empty spectrum frame rejected")
        buffer.frameLength=n
        for i in tone.indices {parts[0][i]=tone[i];parts[1][i] = -tone[i]}
        check(AudioBands.peaks(buffer)==expected,"Opposite stereo phases retain their spectrum")
        for i in tone.indices {parts[0][i]=0}
        check(AudioBands.peaks(buffer)==expected,"Signal only on right retains its level")
        for i in tone.indices {parts[0][i]=tone[i];parts[1][i]=0}
        check(AudioBands.peaks(buffer)==expected,"Signal only on left retains its level")
        buffer.frameLength=128
        let stub=Array(tone.prefix(128))+[Float](repeating:0,count:AudioBands.window-128)
        check(AudioBands.peaks(buffer)==AudioBands.analyze(stub,rate:44100),"Short spectrum frame is zero padded")
        buffer.frameLength=n+1
        check(AudioBands.peaks(buffer).isEmpty,"Frame longer than the analysis window rejected")
        let interleaved=AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:44100,channels:2,interleaved:true)!
        let packed=AVAudioPCMBuffer(pcmFormat:interleaved,frameCapacity:n)!
        packed.frameLength=n
        check(AudioBands.peaks(packed).isEmpty,"Interleaved channels rejected before pointer access")
        let format=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:44100,channels:1,interleaved:false)!
        let short=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:n)!
        short.frameLength=n
        check(AudioBands.peaks(short).isEmpty,"Non-float samples rejected before pointer access")
    }

    private static func editor(_ check:(Bool,String)->Void) async throws {
        let surface=CGRect(x:20,y:10,width:160,height:80)
        let zone=ImageZone.drag(CGPoint(x:100,y:50),CGPoint(x:280,y:120),within:surface)
        check(zone?.rect==CGRect(x:0.5,y:0.5,width:0.5,height:0.5),"Clamp drag within the image")
        check(ImageZone.drag(.zero,CGPoint(x:120,y:20),within:surface)==nil,"Reject drag from letterbox")
        check(ImageZone.drag(.zero,CGPoint(x:120,y:20),within:.zero)==nil,"Reject empty bounds")
        for r:CGFloat in [1,16/9,9/16,4/3] {
            let frame=ImageZone.center(ratio:r,in:surface.size).inBox(surface)
            check(abs(frame.width/frame.height-r)<0.0001 && surface.contains(frame),"Centered crop \(r)")
        }
        let space=CGColorSpace(name:CGColorSpace.sRGB)!
        let context=CGContext(data:nil,width:64,height:32,bitsPerComponent:8,bytesPerRow:0,space:space,
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)!
        context.setFillColor(red:0,green:1,blue:0,alpha:1);context.fill(CGRect(x:0,y:0,width:64,height:32))
        context.setFillColor(red:1,green:0,blue:0,alpha:1);context.fill(CGRect(x:0,y:16,width:64,height:16))
        let input=context.makeImage()!
        let cover=ImageZone(a:.init(x:0.25,y:0),b:.init(x:0.5,y:0.5))
        let mask=FrameMark(kind:.mask,zone:cover)
        let crop=FrameMark(kind:.crop,zone:ImageZone(a:.init(x:0.125,y:0.25),b:.init(x:0.875,y:1)))
        let arrow=FrameMark(kind:.arrow,zone:ImageZone(a:.zero,b:.init(x:1,y:1)))
        let frame=FrameCanvas.flatten(input,marks:[mask,crop,arrow])!
        check(frame.width==48 && frame.height==24,"Crop applied in native pixel coordinates")
        func pixel(_ cg:CGImage,x:Int,y:Int)->[UInt8] {
            guard let data=cg.dataProvider?.data,let raw=CFDataGetBytePtr(data) else {return []}
            let i=y*cg.bytesPerRow+x*4
            guard i>=0,i+4<=CFDataGetLength(data),cg.bitsPerPixel==32 else {return []}
            return Array(UnsafeBufferPointer(start:raw+i,count:4))
        }
        var opaque=true
        for y in 0..<8 {for x in 8..<24 {opaque=opaque && pixel(frame,x:x,y:y)==[0,0,0,255]}}
        check(opaque,"Mask overwrites each pixel even where an arrow crosses the cropped region")
        check(pixel(frame,x:40,y:1)==[255,0,0,255] && pixel(frame,x:5,y:19)==[0,255,0,255],"Crop maintains top-left orientation")
        let turned=FrameCanvas.flatten(input,marks:[mask],quarterTurns:1)!
        check(turned.width==32 && turned.height==64 && pixel(turned,x:27,y:23)==[0,0,0,255],"Rotate and mask align")
        let flipped=FrameCanvas.flatten(input,marks:[mask],mirror:true)!
        check(pixel(flipped,x:43,y:3)==[0,0,0,255],"Mirrored mask")
        check(FrameCanvas.flatten(input,marks:Array(repeating:mask,count:33))==nil,"Bound edit operations")
        let invalid=FrameMark(kind:.mask,zone:ImageZone(a:CGPoint(x:CGFloat.nan,y:0),b:.zero))
        check(FrameCanvas.flatten(input,marks:[invalid])==nil,"Reject invalid drawing coordinates")
        let png=FrameProcessor.pictureData(frame,as:"png")!
        let index=CGImageSourceCreateWithData(png as CFData,nil)!
        let reopened=CGImageSourceCreateImageAtIndex(index,0,nil)!
        let rgba=FrameCanvas.flatten(reopened,marks:[])!
        check(CGImageSourceGetCount(index)==1 && pixel(rgba,x:12,y:4)==[0,0,0,255],"Flat redaction survives PNG round trip")
        let editor=MediaDesk()
        editor.resetWithImage(input,name:"test")
        editor.text="STALE OCR"
        check(editor.replaceFrame(input,with:frame) && editor.adjusted && editor.text.isEmpty,"No stale OCR after a mask")
        check(!editor.replaceFrame(input,with:input),"Reject a stale editor result")
        editor.restoreFrame()
        check(!editor.adjusted && editor.summary?.frame===input,"Restore original")
        editor.clear()
        check(editor.summary==nil && !editor.adjusted,"Discard edit state")
        let qr=CIFilter(name:"CIQRCodeGenerator")!
        let payload="YSKlanet local fixture 5"
        qr.setValue(Data(payload.utf8),forKey:"inputMessage")
        let sample=qr.outputImage!.transformed(by:CGAffineTransform(scaleX:11,y:11))
        let white=CIImage(color:CIColor(red:1,green:1,blue:1)).cropped(to:sample.extent.insetBy(dx:-44,dy:-44))
        let bitmap=CIContext().createCGImage(sample.composited(over:white),from:white.extent)!
        let decoded=try await Task.detached {try FrameProcessor.codes(bitmap)}.value
        check(decoded==payload,"Vision QR decode from generated content, as text only")
    }

    private static func movie(_ url:URL) async throws {
        let writer=try AVAssetWriter(outputURL:url,fileType:.mov)
        let input=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:320,AVVideoHeightKey:180])
        input.transform=CGAffineTransform(a:0,b:1,c:-1,d:0,tx:180,ty:0)
        let adapter=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,
                sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:Int(kCVPixelFormatType_32BGRA),
                                             kCVPixelBufferWidthKey as String:320,kCVPixelBufferHeightKey as String:180])
        guard writer.canAdd(input) else {throw CocoaError(.fileWriteUnknown)}
        writer.add(input)
        guard writer.startWriting() else {throw CocoaError(.fileWriteUnknown)}
        writer.startSession(atSourceTime:.zero)
        for i in 0..<18 {
            for _ in 0..<180 where !input.isReadyForMoreMediaData {try await Task.sleep(for:.milliseconds(8))}
            var buf:CVPixelBuffer?
            guard input.isReadyForMoreMediaData,let pool=adapter.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault,pool,&buf)==kCVReturnSuccess,let buf
            else {throw CocoaError(.fileWriteUnknown)}
            CVPixelBufferLockBaseAddress(buf,[])
            memset(CVPixelBufferGetBaseAddress(buf),Int32(12*i),CVPixelBufferGetBytesPerRow(buf)*180)
            CVPixelBufferUnlockBaseAddress(buf,[])
            guard adapter.append(buf,withPresentationTime:CMTime(value:Int64(i),timescale:30)) else {throw CocoaError(.fileWriteUnknown)}
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {throw CocoaError(.fileWriteUnknown)}
    }
    static func run(_ check:(Bool,String)->Void) async {
        let shade=DisplayShade.layer(CGRect(x:-5000,y:-800,width:150,height:90),amount:1)
        check(shade.ignoresMouseEvents && !shade.canBecomeKey && shade.alphaValue==0.5,"Dim layer is capped, non-activating and click-through")
        check(DisplayShade.adjust(.nan)==0.22 && DisplayShade.adjust(-1)==0.05,"Dim level bounds")
        let small=WindowUse.preview.configure(width:2000,height:1511)
        let movieCfg=WindowUse.movie.configure(width:2160,height:3840)
        check(small?.width==640 && small?.height==482 && small?.showsCursor==false,"Small window feed is bounded and cursor-free")
        check(movieCfg?.height==1920 && movieCfg?.width==1080 && movieCfg?.capturesAudio==false && small?.capturesAudio==false,"Portrait window limits and silent configuration")
        if #available(macOS 15.0,*) {
            check(movieCfg?.captureMicrophone==false && small?.captureMicrophone==false,"No microphone in either mode")
        }
        for preset in RecordingSetup.Preset.allCases {
            var profile=RecordingSetup(preset:preset,pointer:true,clicks:true,duration:86400)
            let sample=WindowUse.movie.configure(width:7200,height:4800,setup:profile)
            check(sample?.width==preset.edge && sample?.minimumFrameInterval.timescale==preset.fps && profile.limit==300,
                  "Limit recording resolution, frame rate and duration "+preset.rawValue)
            if #available(macOS 15,*) {
                check(sample?.showMouseClicks==true && sample?.showsCursor==true &&
                      sample?.capturesAudio==false && sample?.captureMicrophone==false,"Explicit clicks on recorded window")
                profile.pointer=false
                let hidden=WindowUse.movie.configure(width:900,height:520,setup:profile)
                check(hidden?.showMouseClicks==false && hidden?.showsCursor==false && hidden?.width==900,
                      "Hide clicks when pointer hidden, never upsample")
                check(WindowUse.preview.configure(width:900,height:520,setup:profile)?.showMouseClicks==false,
                      "No click annotations in island preview")
            }
        }
        let picker=WindowUse.pickerPolicy()
        check(picker.allowedPickerModes == [.singleWindow] && !picker.allowsChangingSelectedContent,"Only one explicitly selected window")
        check(WindowUse.maxSeconds==300 && WindowUse.preview.dimensions(width:.infinity,height:1)==nil,"Window session duration and dimension limits")
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files=FileManager.default
        do {
            try files.createDirectory(at:root,withIntermediateDirectories:false)
            defer {try? files.removeItem(at:root)}
            check(MovieDestination(root,suffix:"command")==nil,"Deny executable destinations")
            guard let slot=MovieDestination(root,suffix:"mov"),slot.ready else {
                check(false,"Private movie staging folder");return
            }
            check(slot.stage.node.mode & 0o077==0,"Owner-only staging")
            let bytes=Data("synthetic QA movie output".utf8)
            try bytes.write(to:slot.partial)
            let sealed=slot.seal()
            slot.release()
            check(sealed==slot.final && LocalNode.at(slot.stage.root)==nil &&
                  (LocalNode.at(slot.final)?.mode ?? 0) & 0o777==0o600,"Private movie file placed and stage retired")
            guard let collision=MovieDestination(root,suffix:"m4a"),collision.ready else {
                check(false,"Second stage");return
            }
            try bytes.write(to:collision.partial)
            let present=Data("already present".utf8)
            try present.write(to:collision.final)
            check(collision.seal()==nil && (try? Data(contentsOf:collision.final))==present,"Never overwrite a movie after a collision")
            collision.release()
            check((try? Data(contentsOf:collision.partial))==bytes,"Retain incomplete staged data for recovery")
            let source=root.appendingPathComponent("project.txt")
            let marks=Data("TEST 2026".utf8)
            try StudioFile.create(marks,at:source,extension:"txt")
            check((try? Data(contentsOf:source))==marks,"Create a new local text file")
            let protected=(try? StudioFile.create(Data("NEW".utf8),at:source,extension:"txt"))==nil
            check(protected && (try? Data(contentsOf:source))==marks,"No overwriting existing names")
            let link=root.appendingPathComponent("alias.txt")
            try files.createSymbolicLink(at:link,withDestinationURL:source)
            check((try? StudioFile.create(marks,at:link,extension:"txt"))==nil && FileStamp.read(link)==nil,"Do not follow symbolic links")
            for name in ["../escape.mov",".private.mov","lib.command","/name.txt","a:b.jpg","item\u{202e}.txt","bad\0name.txt"," "] {
                check(!StudioFile.component(name,allowed:StudioFile.watchable),"Reject unsafe component")
            }
            guard let stamp=FileStamp.read(source) else {throw CocoaError(.fileReadUnknown)}
            let moved=root.appendingPathComponent("renamed.txt")
            let target=FileMove(source:source,destination:moved,expected:stamp)
            check(!FileMove.allowedPair(source,root.appendingPathComponent("rename.command")),"Preserve safe extension")
            check(!FileMove(source:source,destination:link,expected:stamp).execute(),"No replacing a link")
            check(target.execute() && FileStamp.read(moved)==stamp,"Rename without overwrite")
            check(target.reverse().execute() && FileStamp.read(source)==stamp,"Reverse the move")
            let replacement=FileStamp(identity:0,size:stamp.size,modified:stamp.modified)
            check(!FileMove(source:source,destination:moved,expected:replacement).execute(),"Refuse changed identity")
            let test=ExportDesk()
            let folder=LocalAccess(root,kind:.folder)!
            let owner=UUID()
            check(test.add(folder,name:"render.mov",owner:owner,now:0),"Watch a future export by exact leaf name")
            let url=root.appendingPathComponent("render.mov")
            let w=test.items[0]
            check(!test.tick(now:1) && w.signal.phase == .waiting,"Missing target is not finished")
            try marks.write(to:url)
            check(!test.tick(now:2) && w.signal.phase == .growing,"Detect file creation")
            let h=try FileHandle(forWritingTo:url)
            try h.seekToEnd(); try h.write(contentsOf:marks);try h.close()
            check(!test.tick(now:3) && w.signal.rate==Double(marks.count),"Observed byte rate without claimed percentage")
            var ticks=0
            for n in 4...20 where test.tick(now:Double(n)) {ticks+=1}
            check(ticks==1 && w.signal.phase == .quiet,"Only one 15-second quiet event")
            try marks.write(to:url,options:.atomic)
            check(!test.tick(now:21) && w.signal.phase == .growing,"An atomic replacement reopens observation")
            test.suspend()
            check(!test.tick(now:100) && w.signal.phase == .growing,"Sleep is not completed work")
            check(!test.tick(now:21602) && w.signal.phase == .expired && folder.closed,"Access released after six hours")
            test.stop()
            w.signal.expected=Int64(marks.count)*3
            check(w.signal.eta==nil,"No time estimate without recent activity")
            var signal=ExportSignal(existing:FileStamp(identity:6,size:900,modified:1),now:0)
            signal.expected=1200
            signal.receive(FileStamp(identity:6,size:1000,modified:2),now:2)
            check(signal.eta==4,"Remaining time from known byte target")
            for bad in ["download.part","file.app.part","../book.pdf.crdownload","app.dmg.part","zip.zip.part.part",".file.mp4.part"] {
                check(DownloadPlan.finalName(bad)==nil,"Reject ambiguous automatic download")
            }
            check(DownloadPlan.finalName("file.pdf.crdownload")=="file.pdf","Valid browser transfer suffix")
            let d=root.resolvingSymlinksInPath().appendingPathComponent("Transfers",isDirectory:true)
            try files.createDirectory(at:d,withIntermediateDirectories:false)
            let transfers=ExportDesk()
            let access=LocalAccess(d,kind:.folder)!
            let baselineURL=d.appendingPathComponent("old.mov.part")
            try marks.write(to:baselineURL)
            transfers.arm(access,owner:owner)
            for _ in 0..<100 where transfers.observer.phase == .preparing {try await Task.sleep(for:.milliseconds(20))}
            check(transfers.observer.phase == .armed && transfers.items.isEmpty,"No existing downloads adopted")
            let transfer=d.appendingPathComponent("Launch.mov.crdownload")
            try marks.write(to:transfer)
            for _ in 0..<100 where transfers.items.isEmpty {
                try await Task.sleep(for:.milliseconds(20))
                _=transfers.tick(now:ProcessInfo.processInfo.systemUptime)
            }
            if let watch=transfers.items.first {
                let t=ProcessInfo.processInfo.systemUptime
                check(watch.temporary != nil && watch.title=="Launch.mov" && !transfers.observer.active,"Adopt just one new temporary file")
                var completion=false
                for n in 1...17 where transfers.tick(now:t+Double(n)) {completion=true}
                check(!completion,"Quiet provisional file cannot report success")
                try files.moveItem(at:transfer,to:watch.target)
                _=transfers.tick(now:t+18)
                check(watch.temporary==nil && watch.signal.phase == .growing,"Follow exact in-place rename")
                for n in 19...35 where transfers.tick(now:t+Double(n)) {completion=true}
                check(completion && watch.signal.phase == .quiet,"Only notify after quiet on the final name")
            } else {check(false,"File-system event delivered to a scoped folder")}
            transfers.stop()
            check(access.closed,"Release folder after transfer watch")
            let secondAccess=LocalAccess(d,kind:.folder)!
            transfers.arm(secondAccess,owner:owner)
            transfers.suspend()
            check(secondAccess.closed && !transfers.live,"Sleep cancels pending automatic watch")
            var baseline=ExportSignal(existing:stamp,now:0)
            for x in 1...23 {_=baseline.receive(stamp,now:Double(x))}
            check(baseline.phase == .baseline && baseline.share==nil,"An unchanged existing file never appears finished")
            try await editor(check)
            let text=textImage()
            let png=root.appendingPathComponent("text.png")
            try StudioFile.create(FrameProcessor.pictureData(text,as:"png")!,at:png,extension:"png")
            let report=try await FrameProcessor.inspect(png)
            check(report.width==1180 && report.height==340 && report.frame != nil,"Native ImageIO metadata")
            check(FrameProcessor.pictureData(text,as:"jpg") != nil && FrameProcessor.pictureData(text,as:"tiff") != nil && FrameProcessor.pictureData(text,as:"pdf")==nil,"Image re-encoding allowlist")
            check(!FrameProcessor.sane(Int.max,1) && !FrameProcessor.sane(32768,32768),"Oversized images rejected before decompression")
            let recognized=try await Task.detached {try FrameProcessor.recognize(text,russianFirst:true)}.value
            check(recognized.contains("2026") && recognized.uppercased().contains("STUDIO"),"Offline Vision Latin OCR")
            check(recognized.uppercased().contains("МОНТАЖ"),"Offline Vision Cyrillic OCR")
            let notice=await Task.detached {NoticeClip.recognize(png,ru:true)}.value
            check(notice?.text.uppercased().contains("МОНТАЖ")==true && notice?.text.contains("2026")==true &&
                  notice?.text.contains("\n")==false && notice?.shortened==false,"Native notice crop OCR from user-selected buffer")
            let bogus=root.appendingPathComponent("invalid-image.png")
            try Data("plain text".utf8).write(to:bogus)
            check(NoticeClip.recognize(bogus,ru:false)==nil,"No recognition of mislabeled data")
            let video=root.appendingPathComponent("fixture.mov")
            try await movie(video)
            let summary=try await FrameProcessor.inspect(video)
            check(summary.width==180 && summary.height==320 && summary.frame != nil,"Portrait video presentation transform")
            check(abs((summary.fps ?? 0)-30)<0.2 && abs((summary.seconds ?? 0)-0.6)<0.06,"Native fps and duration")
            let frame=try await FrameProcessor.videoFrame(FrameProcessor.asset(video),at:0.31,rate:30)
            check(abs(frame.1-0.31)<0.05 && frame.0.width==180,"Extract a selected video frame")
            let convert=LocalExport()
            let originalData=try Data(contentsOf:video)
            let outDir=LocalAccess(root,kind:.folder)!
            convert.begin(video,info:summary,folder:outDir,format:.mp4)
            for _ in 0..<900 where convert.active {try await Task.sleep(for:.milliseconds(20));convert.sample()}
            check(convert.state == .done && convert.result?.pathExtension=="mp4" && outDir.closed,"Native MOV to MP4 and release of folder access")
            if let output=convert.result {
                let converted=try await FrameProcessor.inspect(output)
                check(converted.height>converted.width && abs((converted.seconds ?? 0)-0.6)<0.08 && converted.frame != nil,"Reopen converted portrait footage")
            }
            check((try? Data(contentsOf:video))==originalData,"Export does not modify the source")
            let wrong=LocalAccess(root,kind:.folder)!
            convert.begin(video,info:summary,folder:wrong,format:.m4a)
            check(convert.state == .failed && wrong.closed,"Refuse audio extraction from silent video")
            let paste=NSPasteboard.withUniqueName()
            defer {paste.releaseGlobally()}
            paste.clearContents()
            paste.setString("Demo 2026",forType:.string)
            let provider=SelectionService()
            check(provider.responds(to:NSSelectorFromString("transformSelection:userData:error:")),"Native AppKit text service selector")
            for name in [NSPasteboard.Name.general,.find,.font,.ruler,.drag] {
                check(!SelectionService.permitted(name),"Service rejects standard shared pasteboard")
            }
            var issue:NSString?
            check(provider.responds(to:NSSelectorFromString("reviewSelection:userData:error:")),"Native Finder Service selector")
            let demo="file:///Users/\(NSUserName())/Desktop/Export"
            let path=demo+"/Scene%201.mp4"
            let doc=demo+"/Notes.md"
            let list=FinderRequest.parse([path,doc],mode:.rename)
            check(list?.names==["Scene 1.mp4","Notes.md"] && list?.mode == .rename && list?.valid()==true,"Decode local review names")
            check(list?.valid(at:.now.advanced(by:.seconds(121)))==false,"Finder request timeout")
            check(FinderRequest.parse([demo+"/"],mode:.newFile)?.names.isEmpty==true,"Single folder intent")
            check(FinderRequest.parse([demo,demo],mode:.newFile)==nil,"No multi-folder creation")
            check(FinderRequest.parse([path,path],mode:.move)==nil,"No duplicate Finder paths")
            check(FinderRequest.parse([path,demo+"/Other/Scene.mp4"],mode:.rename)==nil,"No mixed folders")
            check(FinderRequest.parse((1...65).map{demo+"/\($0).md"},mode:.rename)==nil,"Reject >64 paths")
            for bad in ["https://example.net/data.txt","file://host/Users/x/notes.md","file:///Users/someone-else/Documents/a.txt",
                        "file:///Users/\(NSUserName())/Library/a.txt",demo+"/.private.txt",demo+"/%2e%2e/a.txt",demo+"/App.app/a.txt",
                        demo+"/unsafe%2Fname.txt",demo+"/a%00.txt",demo+"/a%0A.txt",demo+"/a.txt#other",demo+"/a.txt?x=3",
                        demo+"/a.txt/",demo+"/open.command",demo+"/a.txt%5Cb.txt",demo+"/a%E2%80%AE.txt",demo+"/bad%.txt",
                        demo+"/a%FF.txt",demo+"/evil%E2%80%A8x.txt",demo+"/%00.txt",demo+"/%2Ffolder/a.txt"] {
                check(FinderRequest.parse([bad],mode:.move)==nil,"Unsafe Finder path rejected")
            }
            var proposal:FinderRequest?
            provider.reviewFinder={proposal=$0;return true}
            paste.clearContents()
            paste.setString(path,forType:.fileURL)
            let fileChange=paste.changeCount
            provider.reviewSelection(paste,userData:"move",error:&issue)
            check(proposal?.names==["Scene 1.mp4"] && issue==nil && paste.changeCount==fileChange,"No service response or file I/O for a valid path")
            paste.setString("sensitive",forType:.init("org.nspasteboard.ConcealedType"))
            check(SelectionService.finder(paste,tag:"move")==nil,"Reject marked file selections")
            check(SelectionService.finder(paste,tag:"quit")==nil,"No arbitrary Finder action")
            let casesForServices:[(String,String,String)]=[
                ("plain","Текст + RTF","Текст + RTF"),
                ("tracking","https://example.net/post?utm_source=x&value=2#p","https://example.net/post?value=2#p"),
                ("list","a\nb","- [ ] a\n- [ ] b"),
                ("unique","line\nline\nnext","line\nnext")]
            for (key,value,expected) in casesForServices {
                paste.clearContents()
                paste.setString(value,forType:.string)
                paste.setData(Data("{\\rtf1 Demo}".utf8),forType:.rtf)
                issue=nil
                provider.transformSelection(paste,userData:key,error:&issue)
                check(issue==nil && paste.string(forType:.string)==expected && !(paste.types ?? []).contains(.rtf),
                      "Transform an isolated selection without retaining rich data · \(key)")
            }
            for bad in ["shell","project","file","paste",""] {
                let stamp=paste.changeCount
                provider.transformSelection(paste,userData:bad,error:&issue)
                check(issue != nil && stamp==paste.changeCount,"Unknown service action cannot change selection")
            }
            paste.setString("sensitive",forType:NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            let protectedPaste=paste.changeCount
            check(!SelectionService.apply(paste,tag:"plain") && paste.changeCount==protectedPaste,"Text service ignores concealed selections")
            check(SelectionService.transformed(String(repeating:"0",count:65537),.plain)==nil,"Selection input limit")
            check(SelectionService.transformed("file:///tmp/file.txt?utm_fail=1",.tracking)==nil,"No file URL processing in service")
            paste.clearContents()
            paste.setString("Demo 2026",forType:.string)
            let clip=ClipDesk()
            check(clip.getPlainText(from:paste) && clip.draft=="Demo 2026","Read only the dedicated test pasteboard on request")
            paste.setString("1",forType:NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            check(!clip.getPlainText(from:paste),"Ignore concealed data")
            clip.remember=true
            let concealed=paste.changeCount
            check(!clip.strip(paste) && !clip.collect(paste) && paste.changeCount==concealed && clip.history.isEmpty,"Concealed text cannot be collected or stripped")
            paste.clearContents()
            paste.setString("Demo 2026",forType:.string)
            paste.setData(Data("{\\rtf1 Demo 2026}".utf8),forType:.rtf)
            check(clip.collect(paste) && clip.history.first?.content=="Demo 2026","Manual capture of a single plain text representation")
            check(clip.strip(paste) && paste.string(forType:.string)=="Demo 2026" && !((paste.types ?? []).contains(.rtf)),"Remove RTF only on explicit action")
            clip.remember=false
            check(!clip.collect(paste),"Manual capture requires history")
            let u="https://example.org/a?x=A%20B&uTm_id=9&v=%26a%3D0&fbclid=z#part"
            check(DraftAction.tracking.apply(u)=="https://example.org/a?x=A%20B&v=%26a%3D0#part","Keep encoded data and fragment when stripping link tracking")
            check(DraftAction.tracking.apply("file:///tmp/x?utm_z=x")==nil && DraftAction.tracking.apply("https://a:b@example.org?utm_id=x")==nil,"Reject non-web URLs and credentials")
            check(DraftAction.tracking.apply("https://example.org/?%75tm_x=9")=="https://example.org/","Remove the last encoded tracking key")
            let cases:[(DraftAction,String,String)]=[
                (.straighten,"  A  B  ","A B"),(.compact,"  A\nB  ","A B"),(.lines,"a\r\n \r\nb","a\nb"),
                (.unique,"б\nб\nа","б\nа"),(.alphabet,"9\n2","2\n9"),(.list,"a\n- [x] b","- [ ] a\n- [x] b"),
                (.uppercase,"тест","ТЕСТ"),(.lowercase,"Mac","mac")]
            for (action,source,result) in cases {check(action.apply(source)==result,"Transform \(action.rawValue)")}
            check(DraftAction.list.apply(String(repeating:"a\n",count:10000))==nil,"Limit expanded text")
            for template in TextStarter.allCases {
                check(!template.draft("P",ru:true).isEmpty && !template.draft("P",ru:false).isEmpty,"Starter \(template.rawValue)")
            }
            clip.replace("B")
            clip.undoDraft()
            check(clip.draft=="Demo 2026","Undo the last programmatic text change")
            clip.noteCopy("OFF")
            check(clip.history.isEmpty,"No history by default")
            clip.remember=true
            let now=Date()
            for n in 0..<42 {clip.noteCopy("Copy \(n)",now:now)}
            clip.noteCopy("Copy 41",now:now)
            check(clip.history.count==20,"History is capped and deduplicated")
            clip.expire(now.addingTimeInterval(601))
            check(clip.history.isEmpty,"Session history expires")
            let srt=Cue.parse("1\n00:00:01,000 --> 00:00:04,000\nFrame 1\n\n2\n00:00:05,000 --> 00:00:06,000\nFrame 2")
            check(Cue.line(srt,2)=="Frame 1" && Cue.line(srt,4)==nil && Cue.line(srt,5)=="Frame 2","Subtitle timing and gap")
            let lrc=Cue.parse("[00:05.00]Five\n[00:02.30]Two\n[invalid]Ignored")
            check(Cue.line(lrc,2.4)=="Two" && Cue.line(lrc,5.01)=="Five","User-supplied timed text sorted locally")
            let wave=root.appendingPathComponent("silence.wav")
            let format=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
            do {
                let audio=try AVAudioFile(forWriting:wave,settings:format.settings)
                let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:4410)!
                buffer.frameLength=4410
                memset(buffer.floatChannelData![0],0,4410*MemoryLayout<Float>.size)
                try audio.write(from:buffer)
            }
            let audio=try await FrameProcessor.inspect(wave)
            check(audio.kind == .audio && audio.audioTracks==1 && abs((audio.seconds ?? 0)-0.1)<0.005,"Local silent WAV metadata")
            let audioOut=LocalAccess(root,kind:.folder)!
            convert.begin(wave,info:audio,folder:audioOut,format:.m4a)
            for _ in 0..<900 where convert.active {try await Task.sleep(for:.milliseconds(20));convert.sample()}
            check(convert.state == .done && convert.result?.pathExtension=="m4a" && audioOut.closed,"Native WAV to M4A in a selected folder")
            if let output=convert.result {
                let converted=try await FrameProcessor.inspect(output)
                check(converted.kind == .audio && converted.audioTracks==1 && converted.bytes>0,"Reopen exported audio")
            }
            let queue=ListeningDesk()
            let grant=LocalAccess(wave,kind:.file)!
            check(queue.add(grant) && !queue.playing && queue.current?.name=="silence.wav","Queue never starts after import")
            check(!queue.add(LocalAccess(wave,kind:.file)!) && !grant.closed,"Queue deduplication")
            let multiple=Cue.parse("[00:00.01][00:00.05]Mark\n[00:00.09]End")
            check(multiple.count==3 && Cue.line(multiple,0.06)=="Mark","Multiple local LRC markers")
            let vtt=Cue.parse("WEBVTT\n\n00:01.00 --> 00:04.25 align:start\nLocal text")
            check(vtt.count==1 && Cue.line(vtt,3.8)=="Local text","WebVTT cue positions")
            let zero=AudioBands.analyze([Float](repeating:0,count:2048),rate:44100)
            check(zero.count==14 && zero.allSatisfy{$0==0},"Silent frequency bands")
            let testTone=(0..<2048).map{Float(sin(Double($0)*2*Double.pi*1000/44100))}
            let spectrum=AudioBands.analyze(testTone,rate:44100)
            check(spectrum[6]>0.96 && spectrum[6]==spectrum.max() && spectrum[12]<0.1,"Known 1 kHz numerical measurement")
            check(AudioBands.analyze(testTone,rate:.nan).isEmpty && AudioBands.analyze([],rate:44100).isEmpty,
                  "Reject invalid spectrum format")
            checkStereo(testTone,spectrum,check)
            let measured=await TrackMeter(wave,stamp:FileStamp.read(wave)!).levels(0.03)
            check(measured==zero,"Silent file analysis without playback")
            var loop=ListeningLoop()
            loop.mark(0.8,duration:10);loop.mark(2.2,duration:10)
            check(loop.active && loop.wrapped(3)==0.8 && loop.wrapped(1)==nil,"Loop bounds")
            loop.mark(3,duration:10)
            check(!loop.active && loop.start==nil,"Clear loop")
            check(PlaybackRepeat.none.following(1,count:2)==nil && PlaybackRepeat.track.following(1,count:2)==1 &&
                  PlaybackRepeat.queue.following(1,count:2)==0,"Repeat modes")
            let one=queue.selected!
            for suffix in ["2","3"] {
                let clone=root.appendingPathComponent("Silent-"+suffix+".wav")
                try files.copyItem(at:wave,to:clone)
                check(queue.add(LocalAccess(clone,kind:.file)!),"Add synthetic queue entry")
            }
            let two=queue.queue[1].id,three=queue.queue[2].id
            queue.playNext(three)
            check(queue.queue.map(\.id)==[one,three,two] && queue.selected==one,"Play next retains active item")
            check(queue.move(two,before:one) && queue.queue.first?.id==two && !queue.move(UUID(),before:two),
                  "Queue only accepts its own drag IDs")
            queue.shuffle()
            check(queue.queue.first?.id==one && !queue.playing && Set(queue.queue.map(\.id)).count==3,"Shuffle leaves current track in place")
            queue.speed(1.5);queue.speed(.infinity);queue.volume(2);queue.shift(-20)
            check(queue.rate==1.5 && queue.level==1 && queue.offset == -10,"Validate speed, gain and cue shift")
            let clock=Date()
            queue.timeLimit(10,now:clock)
            queue.checkTimer(now:clock.addingTimeInterval(60))
            check(queue.remaining==540 && !queue.playing,"Player sleep timer does not initiate playback")
            queue.checkTimer(now:clock.addingTimeInterval(601))
            check(queue.restMinutes==0 && queue.remaining==0,"Auto-stop deadline")
            queue.clear()
            check(grant.closed && queue.queue.isEmpty,"Queue releases scoped access")
        } catch {
            print("  Fixture error: \((error as NSError).domain), \((error as NSError).code)")
            check(false,"Complete isolated media fixtures")
        }
    }
}
