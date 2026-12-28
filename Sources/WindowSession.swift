import AppKit
import Observation
@preconcurrency import ScreenCaptureKit
import VideoToolbox
import AVFoundation

// The user chooses one window in Apple's picker each time. The app never asks for
// a screen list. The island preview and the recording sink are mutually exclusive.
struct RecordingSetup:Equatable,Sendable {
    enum Preset:String,CaseIterable,Identifiable,Sendable {
        case compact,standard,smooth,detail
        var id:String {rawValue}
        var edge:Int {
            switch self {case .compact:1280;case .standard,.smooth:1920;case .detail:3840}
        }
        var fps:Int32 {
            switch self {case .compact:24;case .standard,.detail:30;case .smooth:60}
        }
        var codec:AVVideoCodecType {self == .detail ? .hevc:.h264}
        var label:String {"\(edge) px · \(fps) fps"+(self == .detail ? " · HEVC":"")}
    }
    var preset=Preset.standard
    var pointer=true
    var clicks=false
    var duration=300
    var limit:Int {[30,60,180,300].contains(duration) ? duration:300}
}

enum WindowUse:Sendable {
    case preview, movie
    static let maxSeconds=300
    func dimensions(width:Double,height:Double,setup:RecordingSetup=RecordingSetup())->(Int,Int)? {
        guard width.isFinite,height.isFinite,(2...65_536).contains(width),(2...65_536).contains(height) else {return nil}
        let scale=min(1,(self == .preview ? 640.0:Double(setup.preset.edge))/max(width,height))
        func even(_ value:Double)->Int { max(2,Int(value*scale)/2*2) }
        return (even(width),even(height))
    }
    func configure(width:Double,height:Double,setup:RecordingSetup=RecordingSetup())->SCStreamConfiguration? {
        guard let (w,h)=dimensions(width:width,height:height,setup:setup) else {return nil}
        let c=SCStreamConfiguration()
        c.width=w;c.height=h
        c.showsCursor=self == .movie && setup.pointer
        c.capturesAudio=false
        if #available(macOS 15.0,*) {
            c.captureMicrophone=false
            if self == .movie && setup.pointer && setup.clicks {
                c.pixelFormat=kCVPixelFormatType_32BGRA
                c.showMouseClicks=true
            }
        }
        c.minimumFrameInterval=CMTime(value:1,timescale:self == .preview ? 2:setup.preset.fps)
        c.queueDepth=3
        return c
    }
    static func pickerPolicy()->SCContentSharingPickerConfiguration {
        var policy=SCContentSharingPickerConfiguration()
        policy.allowedPickerModes=[.singleWindow]
        policy.allowsChangingSelectedContent=false
        if let identifier=Bundle.main.bundleIdentifier {policy.excludedBundleIDs=[identifier]}
        return policy
    }
}

@MainActor @Observable
final class WindowSession {
    enum Phase {case idle, choosing, starting, active, finishing, saved, failure}
    private(set) var phase:Phase = .idle
    private(set) var purpose:WindowUse = .preview
    private(set) var preview:CGImage?
    private(set) var region=ImageZone.whole
    private(set) var selectionFrame:CGImage?
    var setup=RecordingSetup()
    private(set) var current=RecordingSetup()
    var limit:Int {purpose == .movie ? current.limit:WindowUse.maxSeconds}
    private(set) var seconds=0
    private(set) var saved:URL?
    var busy:Bool { [.choosing,.starting,.active,.finishing].contains(phase) }
    var running:Bool {phase == .active || phase == .starting}
    var isRecording:Bool {busy && phase != .choosing && purpose == .movie}
    @ObservationIgnored private var folder:LocalAccess?
    @ObservationIgnored private var session:PickedWindow?
    @ObservationIgnored private var target:MovieDestination?
    @ObservationIgnored private var start=0.0
    @ObservationIgnored private var wasPinned=false
    @ObservationIgnored private weak var app:EdgeModel?
    @ObservationIgnored var statusChanged:(()->Void)?
    var previewPermitted:Bool {
        guard let app else {return false}
        return app.running && app.prefs.island && !app.prefs.hideIslandContent && app.islandPage==7 && app.expanded && app.pinned
    }
    func choose(_ mode:WindowUse,owner:EdgeModel,directory:LocalAccess?=nil) {
        guard !busy,owner.running,owner.work.media.state != .capture,owner.settingsVisible else {directory?.close();return}
        clear()
        purpose=mode
        if mode == .movie {
            guard #available(macOS 15.0,*),let directory,directory.kind == .folder,!directory.closed,
                  ShelfAccess.classify(directory.url) == .folder else {directory?.close();phase = .failure;return}
            folder=directory
            current=setup
        } else {
            guard owner.prefs.island,!owner.prefs.hideIslandContent else {return}
            wasPinned=owner.pinned
            owner.workIsland()
            owner.pinned=true
        }
        app=owner
        let life=PickedWindow(owner:self)
        session=life
        phase = .choosing
        life.begin()
    }
    func tick(now:Double=ProcessInfo.processInfo.systemUptime) {
        guard busy,phase != .finishing else {return}
        guard app?.running==true,app?.settingsVisible==true,purpose == .movie || previewPermitted else {stop();return}
        if phase == .active {
            seconds=Int(max(0,min(3600,now-start)))
            if seconds>=limit {stop()}
        }
    }
    fileprivate func startStream(_ sender:PickedWindow,filter:SCContentFilter) {
        guard session === sender,phase == .choosing else {return}
        tick()
        guard session === sender,phase == .choosing else {return}
        phase = .starting
        statusChanged?()
        if purpose == .movie {
            guard let folder,!folder.closed else {finish(sender,as:.failure);return}
            target=MovieDestination(folder.url,suffix:"mov")
            guard target?.ready==true else {finish(sender,as:.failure);return}
        }
        sender.start(filter:filter,mode:purpose,url:target?.partial)
    }
    fileprivate func began(_ sender:PickedWindow) {
        guard session === sender,phase == .starting else {return}
        phase = .active;start=ProcessInfo.processInfo.systemUptime
        sender.schedule(timeout:limit,action:.stop)
        statusChanged?()
    }
    fileprivate func receive(_ sender:PickedWindow,image:CGImage) {
        guard session === sender,running,purpose == .preview,previewPermitted else {return}
        if selectionFrame != nil {return}
        preview=region.crop(image)
    }
    func selectRegion() {
        guard purpose == .preview,previewPermitted,phase == .active,region == .whole,
              let preview else {return}
        selectionFrame=preview
        self.preview=nil
    }
    func finishRegion(_ zone:ImageZone?) {
        guard let source=selectionFrame else {return}
        selectionFrame=nil
        guard purpose == .preview,phase == .active,previewPermitted else {return}
        if let zone,let box=zone.pixels(source),box.width>=8,box.height>=8 {region=zone}
        preview=region.crop(source)
    }
    func wholeWindow() {
        guard purpose == .preview,phase == .active,previewPermitted else {return}
        region = .whole
        preview=nil
    }
    func stop() {
        guard busy,phase != .finishing,let session else {return}
        preview=nil;selectionFrame=nil;region = .whole
        let before=phase
        phase = .finishing
        statusChanged?()
        if before == .choosing {finish(session,as:.idle);return}
        session.end()
    }
    fileprivate func finish(_ sender:PickedWindow,as result:Phase) {
        guard session === sender else {return}
        preview=nil;selectionFrame=nil;region = .whole
        session=nil
        sender.detach()
        if result == .saved,let file=target?.seal() {
            saved=file;phase = .saved
            if let app {app.post(.movie,app.l("Запись окна сохранена","Window recording saved"))}
        } else {phase = result == .saved ? .failure:result}
        target?.release()
        if purpose == .preview,!wasPinned,let app,app.islandPage==7 {app.pinned=false}
        app=nil;wasPinned=false
        folder?.close();folder=nil;target=nil
        statusChanged?()
    }
    func clear() {
        guard !busy else {return}
        saved=nil;preview=nil;selectionFrame=nil;region = .whole;seconds=0;phase = .idle
    }
}

@MainActor
private final class PickedWindow:NSObject, SCContentSharingPickerObserver,SCStreamOutput,SCStreamDelegate {
    enum Timeout {case cancel,fail,stop}
    private weak var owner:WindowSession?
    private var stream:SCStream?
    private var recorder:AnyObject?
    private var timeout:Task<Void,Never>?
    private var stopping=false
    private var started=false
    private var attached=false
    private let queue=DispatchQueue(label:"studio.ysk.preview",qos:.utility)
    init(owner:WindowSession) {self.owner=owner}
    func schedule(timeout seconds:Int,action:Timeout) {
        timeout?.cancel()
        timeout=Task { [weak self] in
            try? await Task.sleep(for:.seconds(seconds))
            guard !Task.isCancelled,let self else {return}
            switch action {
            case .cancel:self.owner?.finish(self,as:.idle)
            case .fail:self.owner?.finish(self,as:.failure)
            case .stop:self.owner?.stop()
            }
        }
    }
    func begin() {
        let picker=SCContentSharingPicker.shared
        picker.defaultConfiguration=WindowUse.pickerPolicy()
        picker.add(self)
        attached=true
        picker.isActive=true
        picker.present()
        schedule(timeout:90,action:.cancel)
    }
    func detach() {
        timeout?.cancel();timeout=nil
        if attached {
            let picker=SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive=false
            attached=false
        }
        if !stopping,let stream {stream.stopCapture(completionHandler:{_ in})}
        stopping=true
        stream=nil;recorder=nil;owner=nil
    }
    func start(filter:SCContentFilter,mode:WindowUse,url:URL?) {
        guard let owner,!stopping,stream==nil else {return}
        let rect=filter.contentRect
        let scale=Double(filter.pointPixelScale)
        guard let config=mode.configure(width:rect.width*scale,height:rect.height*scale,setup:owner.current) else {owner.finish(self,as:.failure);return}
        let stream=SCStream(filter:filter,configuration:config,delegate:self)
        self.stream=stream
        do {
            switch mode {
            case .preview:
                try stream.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
            case .movie:
                guard #available(macOS 15.0,*),let url,url.isFileURL,url.pathExtension=="mov",
                      !FileManager.default.fileExists(atPath:url.path) else {owner.finish(self,as:.failure);return}
                let options=SCRecordingOutputConfiguration()
                options.outputURL=url
                options.outputFileType = .mov
                options.videoCodecType=owner.current.preset.codec
                guard options.availableVideoCodecTypes.contains(owner.current.preset.codec),options.availableOutputFileTypes.contains(.mov)
                    else {owner.finish(self,as:.failure);return}
                let sink=SCRecordingOutput(configuration:options,delegate:self)
                try stream.addRecordingOutput(sink)
                recorder=sink
            }
        } catch {owner.finish(self,as:.failure);return}
        schedule(timeout:15,action:.fail)
        Task { [weak self] in
            do {
                try await stream.startCapture()
                guard let self,let current=self.owner,!self.stopping else {try? await stream.stopCapture();return}
                self.started=true
                current.began(self)
            } catch {
                guard let self else {return}
                self.owner?.finish(self,as:self.stopping ? .idle:.failure)
            }
        }
    }
    func end() {
        guard !stopping,let stream else {owner?.finish(self,as:.idle);return}
        stopping=true
        schedule(timeout:12,action:.fail)
        Task { [weak self] in
            do {
                try await stream.stopCapture()
                guard let self else {return}
                if self.recorder==nil {self.owner?.finish(self,as:.idle)}
                // For a movie the file is usable only after the recording delegate finishes.
            } catch {
                guard let self else {return}
                self.owner?.finish(self,as:self.started ? .failure:.idle)
            }
        }
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        Task { @MainActor [weak self] in
            guard let self else {return}
            if self.stream == nil {self.owner?.finish(self,as:.idle)}
            else {self.owner?.stop()}
        }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error:any Error) {
        Task { @MainActor [weak self] in
            guard let self else {return}
            self.owner?.finish(self,as:.failure)
        }
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?) {
        guard stream == nil else {return}
        Task { @MainActor [weak self] in
            guard let self else {return}
            self.owner?.startStream(self,filter:filter)
        }
    }
    nonisolated func stream(_ stream:SCStream,didStopWithError error:any Error) {
        Task { @MainActor [weak self] in
            guard let self else {return}
            if self.recorder != nil, self.started {
                self.stopping=true
                self.schedule(timeout:10,action:.fail)
            } else {self.owner?.finish(self,as:self.stopping ? .idle:.failure)}
        }
    }
    nonisolated func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .screen,sample.isValid,let buffer=sample.imageBuffer,
              CVPixelBufferGetWidth(buffer)<=640,CVPixelBufferGetHeight(buffer)<=640 else {return}
        var picture:CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(buffer,options:nil,imageOut:&picture)==noErr,let picture else {return}
        Task { @MainActor [weak self] in
            guard let self else {return}
            self.owner?.receive(self,image:picture)
        }
    }
}
@available(macOS 15.0,*)
extension PickedWindow:SCRecordingOutputDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput:SCRecordingOutput) {}
    nonisolated func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:any Error) {
        Task { @MainActor [weak self] in
            guard let self else {return}
            self.owner?.finish(self,as:.failure)
        }
    }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput) {
        Task { @MainActor [weak self] in
            guard let self else {return}
            self.owner?.finish(self,as:.saved)
        }
    }
}
