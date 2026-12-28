import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ImageIO

/// No screen reader and no Notification Center database. Decode only a
/// user-selected crop from a bounded local buffer, never a remote URL.
enum NoticeClip {
    static let maxBytes=4*1024*1024
    static func dimensions(_ width:Int,_ height:Int)->Bool {
        (110...3200).contains(width) && (32...1400).contains(height)
            && width>=height && width*height<=3_500_000
    }
    struct Reading:Sendable {
        let text:String
        let shortened:Bool
    }
    static func recognize(_ url:URL,ru:Bool)->Reading? {
        guard url.isFileURL,StudioFile.component(url.lastPathComponent,allowed:["png","jpg","jpeg","heic"]),
              let node=LocalNode.at(url),node.safeDocument,
              let data=BoundedRead.bytes(url,limit:maxBytes),LocalNode.at(url)==node,!Task.isCancelled,
              let image=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let type=CGImageSourceGetType(image) as String?,
              [UTType.png.identifier,UTType.jpeg.identifier,UTType.heic.identifier].contains(type),
              CGImageSourceGetCount(image)==1,
              let info=CGImageSourceCopyPropertiesAtIndex(image,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,let h=info[kCGImagePropertyPixelHeight] as? Int,
              dimensions(w,h),!Task.isCancelled else {return nil}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:2200]
        guard let source=CGImageSourceCreateThumbnailAtIndex(image,0,options as CFDictionary),
              dimensions(source.width,source.height),!Task.isCancelled,
              let value=try? FrameProcessor.recognize(source,russianFirst:ru),!Task.isCancelled else {return nil}
        let cleaned=Pulse.sanitize(value)
        return cleaned.isEmpty ? nil:Reading(text:cleaned,shortened:value.unicodeScalars.count>320)
    }
}

@Observable @MainActor
final class NoticeDraft {
    private(set) var text=""
    private(set) var shortened=false
    private(set) var busy=false
    private(set) var failed=false
    private(set) var editing=false
    @ObservationIgnored private var current:Task<Void,Never>?
    @ObservationIgnored private var timeout:Task<Void,Never>?
    @ObservationIgnored private var epoch=UUID()
    func load(_ grant:LocalAccess,ru:Bool) {
        guard !busy,!grant.closed,grant.kind == .file else {grant.close();return}
        clear();busy=true
        let key=epoch,url=grant.url
        current=Task { [weak self] in
            defer {grant.close()}
            let job=Task.detached(priority:.userInitiated){NoticeClip.recognize(url,ru:ru)}
            let result=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
            guard let self,!Task.isCancelled,self.epoch==key else {return}
            busy=false;current=nil
            guard let result else {failed=true;return}
            edit(result.text)
            shortened=result.shortened
        }
    }
    func update(_ value:String) {
        guard editing else {return}
        let input=value.unicodeScalars.prefix(321)
        if input.count>320 {shortened=true}
        text=String(input.prefix(320))
    }
    func hideDigits() {
        guard editing else {return}
        text=Pulse.redactDigits(text)
    }
    func edit(_ draft:String) {
        clear()
        editing=true
        shortened=draft.unicodeScalars.count>320
        text=Pulse.sanitize(draft)
        let key=epoch
        timeout=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(120))} catch {return}
            if self?.epoch==key {self?.clear()}
        }
    }
    func clear() {
        epoch=UUID();current?.cancel();timeout?.cancel()
        current=nil;timeout=nil;editing=false;text="";busy=false;failed=false;shortened=false
    }
    isolated deinit {clear()}
}

struct NoticeImport:View {
    let model:EdgeModel
    private var draft:NoticeDraft {model.mac.feed.draft}
    private var allowed:Bool {model.running && !model.prefs.hideIslandContent && model.mac.choices.personalFeed}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        Block {
            SettingRow(icon:"text.viewfinder",title:l("Текст уведомления","Notification text"),
                       detail:l("Выберите фрагмент, снятый ⇧⌘4. Распознавание на Mac, до 4 МиБ. Проверьте текст перед копированием.",
                                "Select a crop made with ⇧⌘4. Recognition stays on Mac, up to 4 MiB. Check the text before copying.")) {
                if draft.busy {
                    ProgressView().controlSize(.small)
                    Button(l("Стоп","Stop")){draft.clear()}.buttonStyle(EdgeButton())
                } else {
                    Button(l("Снимок…","Choose crop…")) {
                        model.selectLocal(types:[.png,.jpeg,.heic]) {grant in
                            guard allowed,model.page == .mac,model.mac.page == .feed else {grant.close();return}
                            draft.load(grant,ru:model.ru)
                        }
                    }.buttonStyle(EdgeButton()).disabled(!allowed)
                    Button(l("Ввести","Type")){draft.edit("")}.buttonStyle(EdgeButton()).disabled(!allowed)
                }
            }
            if draft.editing {
                let plain=Pulse.sanitize(draft.text)
                VStack(alignment:.leading,spacing:9) {
                    TextField(l("Проверьте текст","Review text"),text:Binding(get:{draft.text},set:{draft.update($0)}),axis:.vertical)
                        .lineLimit(2...5).textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled().privacySensitive()
                    if draft.shortened {
                        ToolHint(value:l("Длинный фрагмент обрезан до 320 знаков. Проверьте окончание.",
                                         "Clipped to 320 characters. Check the ending."),warning:true)
                    }
                    Text(l("Черновик исчезнет через 2 минуты или при смене приложения. «Копировать» пропускает историю YSKlanet.",
                           "Draft expires in 2 minutes or when switching apps. Copy skips YSKlanet history.")).font(.planet(12)).foregroundStyle(model.skin.muted)
                    HStack {
                        Button(l("Отмена","Cancel")){draft.clear()}.buttonStyle(EdgeButton())
                        if plain.rangeOfCharacter(from:.decimalDigits) != nil {
                            Button(l("Скрыть цифры","Hide digits")) {draft.hideDigits()}.buttonStyle(EdgeButton())
                        }
                        Spacer()
                        Button(l("В ленту","Add to feed")) {
                            guard allowed else {draft.clear();return}
                            model.post(.notice,plain);draft.clear()
                        }.buttonStyle(EdgeButton()).disabled(plain.isEmpty || !allowed)
                        Button(l("Копировать","Copy")) {
                            guard allowed else {draft.clear();return}
                            model.copyText(plain,localOnly:true);draft.clear()
                        }.buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(plain.isEmpty || !allowed)
                    }
                }.padding(.horizontal,16).padding(.bottom,14)
            } else if draft.failed {
                ToolHint(value:l("Не удалось распознать текст. Выберите горизонтальную вырезку до 3200 × 1400 или введите текст.",
                                 "No text recognized. Choose a landscape crop up to 3200 × 1400 or enter text.")).padding(12)
            }
        }.onDisappear {draft.clear()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) {_ in draft.clear()}
    }
}
