import AppKit
@preconcurrency import AVFoundation
import Observation

@MainActor @Observable
final class LocalExport {
    enum Format:String,CaseIterable {
        case mp4,m4a
        var type:AVFileType { self == .mp4 ? .mp4:.m4a }
        var preset:String { self == .mp4 ? AVAssetExportPreset1920x1080:AVAssetExportPresetAppleM4A }
        func available(_ media:ClipSummary)->Bool {
            switch self {
            case .mp4: return media.kind == .movie
            case .m4a: return media.audioTracks>0 && (media.kind == .movie || media.kind == .audio)
            }
        }
    }
    enum State:Equatable {case idle,running,stopping,done,failed,cancelled}
    private(set) var state:State = .idle
    private(set) var format:Format = .mp4
    private(set) var progress=0.0
    private(set) var result:URL?
    var active:Bool {state == .running || state == .stopping}
    @ObservationIgnored private var exporter:AVAssetExportSession?
    @ObservationIgnored private var input:LocalAccess?
    @ObservationIgnored private var destination:LocalAccess?
    @ObservationIgnored private var original:FileStamp?
    @ObservationIgnored private var output:MovieDestination?
    @ObservationIgnored private var job=UUID()

    func choose(_ format:Format,with model:EdgeModel) {
        let media=model.work.media
        guard !active,!media.busy,let file=media.access,!file.closed,let info=media.summary,
              format.available(info),let stamp=FileStamp.read(file.url) else {return}
        model.selectLocal(folder:true) { [weak self,weak media] folder in
            guard let self,let media,media.access === file,!file.closed,
                  !self.active,FileStamp.read(file.url)==stamp else {folder.close();return}
            self.begin(file.url,info:info,folder:folder,format:format)
        }
    }
    func begin(_ source:URL,info:ClipSummary,folder:LocalAccess,format:Format) {
        guard !active else {folder.close();return}
        reset()
        self.format=format
        guard folder.kind == .folder,!folder.closed,ShelfAccess.classify(folder.url) == .folder,
              format.available(info),source.isFileURL,
              let stamp=FileStamp.read(source),stamp.size==info.bytes,stamp.size>0,
              StudioFile.movies.union(StudioFile.sound).contains(source.pathExtension.lowercased()),
              let grant=LocalAccess(source,kind:.file)
        else {folder.close();state = .failed;return}
        let asset=FrameProcessor.asset(source)
        guard let session=AVAssetExportSession(asset:asset,presetName:format.preset),
              session.supportedFileTypes.contains(format.type)
        else {folder.close();grant.close();state = .failed;return}
        guard let slot=MovieDestination(folder.url,suffix:format.rawValue) else {
            folder.close();grant.close();state = .failed;return
        }
        guard slot.ready else {slot.release();folder.close();grant.close();state = .failed;return}
        session.outputURL=slot.partial
        session.outputFileType=format.type
        session.metadata=[]
        session.metadataItemFilter=AVMetadataItemFilter.forSharing()
        session.shouldOptimizeForNetworkUse=false
        let id=UUID()
        job=id
        output=slot
        original=stamp
        exporter=session
        input=grant
        destination=folder
        state = .running
        session.exportAsynchronously { [weak self] in
            Task { @MainActor in self?.finish(id) }
        }
    }
    func sample() {
        guard active,let exporter else {return}
        let fraction=Double(exporter.progress)
        if fraction.isFinite {progress=max(0,min(fraction,0.999))}
    }
    private func finish(_ id:UUID) {
        guard id==job,let session=exporter else {return}
        defer {
            output?.release();exporter=nil;output=nil;original=nil
            input?.close();input=nil
            destination?.close();destination=nil
        }
        if session.status == .completed,let source=input?.url,FileStamp.read(source)==original,let url=output?.seal() {
            progress=1;state = .done;result=url
        } else if session.status == .cancelled {state = .cancelled}
        else {state = .failed}
    }
    func cancel() {
        guard state == .running else {return}
        state = .stopping
        exporter?.cancelExport()
    }
    func reset() {
        guard !active else {return}
        progress=0;result=nil;state = .idle
    }
    func reveal() {
        guard let result else {return}
        NSWorkspace.shared.activateFileViewerSelecting([result])
    }
}

import SwiftUI

struct ConversionRow:View {
    let model:EdgeModel
    let clip:ClipSummary?
    var job:LocalExport {model.work.conversion}
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:10){
                Text(model.l("Экспорт копии","Export a copy")).font(.headline)
                Spacer()
                if job.active {
                    Text("\(job.format.rawValue.uppercased())  ·  \(Int(job.progress*100))%").monospacedDigit()
                    Button(model.l("Остановить","Cancel")){job.cancel()}.buttonStyle(EdgeButton()).disabled(job.state == .stopping)
                } else if let clip {
                    ForEach(LocalExport.Format.allCases.filter{$0.available(clip)},id:\.self){target in
                        Button(target == .mp4 ? "MP4 · HD…":model.l("Аудио · M4A…","Audio · M4A…")){
                            job.choose(target,with:model)
                        }.buttonStyle(EdgeButton()).disabled(model.work.media.busy)
                    }
                }
            }
            if job.active {
                ProgressView(value:job.progress).progressViewStyle(.linear).tint(model.skin.accent)
            } else if job.state != .idle {
                HStack(spacing:8) {
                    if let file=job.result {
                        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(model.l("Показать","Reveal")){job.reveal()}.buttonStyle(EdgeButton(tint:model.skin.accent))
                    } else {
                        Text(job.state == .cancelled ? model.l("Экспорт отменён","Export cancelled"):
                            model.l("Ошибка экспорта. Проверьте формат и свободное место.","Export failed. Check file support and storage."))
                        Spacer()
                    }
                    FlatIcon(symbol:"xmark",label:model.l("Скрыть","Dismiss")){job.reset()}
                }.font(.callout)
            } else {
                ToolHint(value:model.l("Выберите папку. Для копии Mac создаст уникальное имя. Видео до 1080p.",
                                       "Choose a folder for a uniquely named copy. Video up to 1080p."))
            }
        }.padding(15).background(model.skin.surface,in:RoundedRectangle(cornerRadius:12))
    }
}
