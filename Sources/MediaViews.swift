import SwiftUI
import AppKit

struct FrameTool:View {
    let model:EdgeModel
    var lab:MediaDesk {model.work.media}
    @State private var hovered=false
    @State private var editing=false
    var body:some View {
        HStack(spacing:10){
            ToolHeading(name:model.l("Кадр и текст","Frame and text"))
            Spacer()
            Button {lab.capture(ru:model.ru)} label:{
                Label(model.l("Снимок окна…","Capture window…"),systemImage:"viewfinder")
            }.buttonStyle(EdgeButton()).disabled(lab.busy || model.work.live.busy)
            Button {model.chooseMedia()} label:{
                Label(model.l("Открыть файл…","Open file…"),systemImage:"folder")
            }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(lab.busy)
        }
        if model.work.live.busy {WindowControls(model:model)}
        Group {
            if let clip=lab.summary {summary(clip)}
            else {
                VStack(spacing:15){
                    Image(systemName:"rectangle.dashed.badge.record").font(.system(size:36,weight:.light)).foregroundStyle(model.skin.accent)
                    Text(model.l("Перетащите фото, ролик или звук","Drop an image, movie or audio file")).font(.planet(18,600))
                    Text(model.l("Кадры до 4096 пикселей по длинной стороне","Preview frames up to 4096 pixels on the long side"))
                        .font(.planet(13,500)).foregroundStyle(model.skin.muted)
                }.frame(maxWidth:.infinity).frame(height:210)
                    .background(model.skin.surface.opacity(0.5),in:RoundedRectangle(cornerRadius:13))
                    .overlay{RoundedRectangle(cornerRadius:13).strokeBorder(model.skin.muted.opacity(0.38),style:StrokeStyle(lineWidth:1,dash:[5,5]))}
            }
        }
        .overlay{if hovered {RoundedRectangle(cornerRadius:12).strokeBorder(model.skin.accent,lineWidth:2)}}
        .dropDestination(for:URL.self){urls,_ in
            guard !lab.busy,urls.count==1,let url=urls.first,let grant=LocalAccess(url,kind:.file) else {return false}
            lab.load(grant);return true
        } isTargeted:{hovered=$0}
        if lab.busy {
            HStack(spacing:10) {
                ProgressView().controlSize(.small)
                Text(stateName).font(.planet(13,500)).foregroundStyle(model.skin.muted)
                Spacer()
                if lab.state == .capture {Button(model.l("Отмена","Cancel")){lab.cancelCapture()}.buttonStyle(EdgeButton())}
            }
        }
        if let message=lab.warning { ToolHint(value:warning(message),warning:true) }
        if let clip=lab.summary,clip.kind == .movie,let length=clip.seconds,length>0 {
            TimelineStrip(model:model,lab:lab,length:length)
        }
        if let frame=lab.summary?.frame {
            HStack(spacing:8) {
                Button {editing=true} label:{
                    Label(model.l("Правка","Edit"),systemImage:"crop")
                }.buttonStyle(EdgeButton(tint:model.skin.accent))
                Menu {
                    Button(model.l("Повернуть вправо","Rotate clockwise")){lab.rotate()}
                    Button(model.l("Отразить по горизонтали","Mirror horizontally")){lab.rotate(mirror:true)}
                    Button(model.l("Вернуть оригинал","Restore original")){lab.restoreFrame()}.disabled(!lab.adjusted)
                } label:{Image(systemName:"rotate.right")}.fixedSize()
                    .accessibilityLabel(model.l("Ориентация и сброс","Orientation and reset"))
                Spacer(minLength:4)
                Button {lab.ocr(ru:model.ru)} label:{
                    Label(model.l("Текст","Text"),systemImage:"text.viewfinder")
                }.buttonStyle(EdgeButton())
                    .help(model.l("Распознать текст на текущем кадре","Recognize text in this frame"))
                Button {lab.ocr(ru:model.ru,barcodes:true)} label:{Label("QR",systemImage:"barcode.viewfinder")}
                    .buttonStyle(EdgeButton()).help(model.l("Показать содержимое кодов","Read code payloads"))
                FlatIcon(symbol:"doc.on.doc",label:model.l("Копировать изображение","Copy image")){lab.copyImage(using:model)}
                Menu(model.l("Сохранить…","Save as…")) {
                    ForEach(["png","jpg","heic","tiff"],id:\.self) {format in
                        Button(format=="jpg" ? "JPEG":format.uppercased()){lab.export(format,using:model)}
                    }
                }.fixedSize()
            }.disabled(lab.busy)
                .sheet(isPresented:$editing){FrameEditor(model:model,frame:frame)}
            if lab.adjusted {
                ToolHint(value:model.l("Правки применены к кадру. Оригинал можно вернуть через меню поворота. Видео не изменится.",
                                       "Edits apply to this frame. Restore the original in the rotation menu. The video stays unchanged."))
            }
        }
        if lab.summary?.kind == .movie || lab.summary?.kind == .audio || model.work.conversion.state != .idle {
            ConversionRow(model:model,clip:lab.summary)
        }
        if !lab.text.isEmpty {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Text(lab.codeResult ? model.l("Содержимое кодов","Code contents"):model.l("Текст с кадра","Frame text")).font(.headline)
                    Spacer()
                    Button(model.l("В заметку","To note")) {model.addToMemo(lab.text)}.buttonStyle(EdgeButton())
                    Button(model.l("Копировать","Copy")){model.copyText(lab.text)}.buttonStyle(EdgeButton())
                    Button("TXT"){ model.saveAs(Data(lab.text.utf8),name:"Text",ext:"txt") }.buttonStyle(EdgeButton())
                }
                Text(lab.text).textSelection(.enabled).font(.planet(14,500)).lineSpacing(4)
                    .padding(16).frame(maxWidth:.infinity,alignment:.leading)
                    .background(model.skin.rail.opacity(0.64),in:RoundedRectangle(cornerRadius:10))
            }
        }
        SessionShortcut(model:model,key:model.work.frameKey)
        if !model.work.live.busy {WindowControls(model:model)}
        ToolHint(value:model.l("Vision обрабатывает изображение на Mac. «Снимок окна» открывает системный выбор. Снимок хранится в памяти до очистки или закрытия приложения.",
                               "Vision processes images on your Mac. Capture uses the system window picker. A capture stays in memory until cleared or you quit."))
        let matches=model.project.shelf.filter{$0.kind == .file && StudioFile.readable.contains(($0.title as NSString).pathExtension.lowercased())}
        if !matches.isEmpty {
            ToolHeading(name:model.l("Из проекта","From project")+" · "+model.project.title)
            Block {
                ForEach(matches) { file in
                    ToolEntry(symbol:"doc",title:file.title){
                        Button(model.l("Открыть","Open")) {model.useOnWorkbench(file,tool:.media)}.buttonStyle(EdgeButton())
                    }
                }
            }.disabled(lab.busy)
        }
    }
    private func summary(_ item:ClipSummary)->some View {
        VStack(spacing:0){
            HStack(spacing:8) {
                Text(item.name).lineLimit(1).truncationMode(.middle).font(.planet(14,675))
                Spacer()
                FlatIcon(symbol:"doc.on.doc",label:model.l("Копировать свойства","Copy info")){model.copyText(item.report)}
                FlatIcon(symbol:"xmark",label:model.l("Очистить","Clear")){lab.clear()}
            }.padding(.horizontal,15).frame(height:43)
            HStack(spacing:18) {
                ZStack{
                    Color.black.opacity(0.6)
                    if let image=item.frame {Image(decorative:image,scale:1).resizable().scaledToFit()}
                    else {Image(systemName:item.kind == .audio ? "waveform":"film").font(.system(size:48,weight:.thin)).foregroundStyle(model.skin.accent)}
                }.frame(maxWidth:.infinity).frame(height:220).clipShape(RoundedRectangle(cornerRadius:6))
                VStack(spacing:13) {
                    fact(model.l("Формат","Format"),item.format+(item.codec.isEmpty ? "":"  ·  "+item.codec))
                    if item.width>0 {fact(model.l("Размер","Size"),item.sizeText)}
                    if item.fps != nil {fact(model.l("Частота","Frame rate"),item.rateText)}
                    if item.seconds != nil {fact(model.l("Время","Duration"),item.durationText)}
                    if item.kind == .movie {fact(model.l("Аудиодорожки","Audio tracks"),"\(item.audioTracks)")}
                    if item.bytes>0 {fact(model.l("Файл","File"),StudioFile.byteString(item.bytes))}
                    if let cg=item.frame, (cg.width != item.width || cg.height != item.height) {
                        fact(model.l("Кадр","Frame"),"\(cg.width) × \(cg.height)")
                    }
                }.frame(width:226)
            }.padding([.horizontal,.bottom],15)
        }.background(model.skin.surface.opacity(0.88),in:RoundedRectangle(cornerRadius:12))
    }
    private func fact(_ title:String,_ detail:String)->some View {
        HStack(spacing:4){
            Text(title).foregroundStyle(model.skin.muted)
            Spacer(minLength:5)
            Text(detail).fontWeight(.medium).monospacedDigit().textSelection(.enabled)
        }.font(.planet(13,500)).lineLimit(1).minimumScaleFactor(0.87)
    }
    private var stateName:String {
        switch lab.state {
        case .idle:""
        case .reading:model.l("Читаю свойства…","Reading properties…")
        case .capture:model.l("Выберите окно в системной панели","Choose a window in the system panel")
        case .frame:model.l("Извлекаю кадр…","Extracting frame…")
        case .text:model.l("Распознаю текст на Mac…","Recognizing on Mac…")
        case .exporting:model.l("Подготовка изображения…","Preparing image…")
        }
    }
    private func warning(_ value:MediaDesk.Warning)->String {
        switch value {
        case .changed:model.l("Файл меняется. Дождитесь окончания записи.","File is changing. Wait until writing finishes.")
        case .empty:lab.codeResult ? model.l("На кадре нет поддерживаемых кодов.","No supported codes found."):model.l("Текст не найден. Попробуйте более крупный кадр.","No text found. Try a larger frame.")
        case .size:model.l("Слишком большой кадр. Предел 84 Мп и 80 МиБ на изображение.","Frame too large. Limits are 84 MP and 80 MiB per image.")
        case .read:model.l("Не удалось открыть. Попробуйте локальный PNG, JPEG, MOV, MP4, WAV или M4A.","Cannot read. Try a local PNG, JPEG, MOV, MP4, WAV or M4A.")
        case .text:model.l("Не удалось распознать текст.","Text recognition failed.")
        case .save:model.l("Не удалось подготовить изображение.","Could not prepare image.")
        case .shot:model.l("macOS не вернула изображение этого окна. Выберите другое окно или файл.","macOS did not return this window’s image. Choose a different window or a file.")
        }
    }
}

private struct TimelineStrip:View {
    let model:EdgeModel
    @Bindable var lab:MediaDesk
    let length:Double
    var body:some View {
        HStack(spacing:12){
            Text(String(format:"%.2f",lab.position)+model.l(" с"," s")).monospacedDigit().frame(minWidth:62)
            FlatIcon(symbol:"backward.frame.fill",label:model.l("Предыдущий кадр","Previous frame")){lab.step(-1)}
            Slider(value:$lab.position,in:0...length).accessibilityLabel(model.l("Время кадра","Frame timestamp"))
            FlatIcon(symbol:"forward.frame.fill",label:model.l("Следующий кадр","Next frame")){lab.step(1)}
            Button(model.l("Взять кадр","Get frame")){lab.getFrame()}.buttonStyle(EdgeButton())
        }.disabled(lab.busy)
        if let actual=lab.summary?.frameTime {
            ToolHint(value:model.l("На экране кадр с отметки ","Showing frame at ")+String(format:"%.3f",actual)+model.l(" с"," s"))
        }
    }
}

extension EdgeModel {
    func addToMemo(_ text:String) {
        let next=project.memo+(project.memo.isEmpty ? "":"\n")+text
        guard next.utf8.count<=32768,projects.edit(nil,{ $0.memo=next }) else {
            flash(l("Недостаточно места в заметке","Not enough room in the note"));return
        }
        flash(l("Добавлено в заметку","Appended to note")+" · "+project.title)
    }
}

struct ExportTool:View {
    let model:EdgeModel
    @State private var armRequested=false
    var desk:ExportDesk {model.work.exports}
    var body:some View {
        @Bindable var desk=desk
        ToolHeading(name:model.l("Следить за записью","Watch a file"),
            hint:model.l("Укажите файл или папку и точное имя будущего результата. Через 15 секунд без изменений вы увидите сигнал на островке.",
                         "Choose an existing file or the folder and exact name of a future export. The island reports 15 seconds of inactivity."))
        HStack(spacing:12) {
            Button { model.selectExport() } label:{Label(model.l("Выбрать файл…","Choose file…"),systemImage:"doc.badge.plus")}
                .buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
            Button {model.selectLocal(folder:true){desk.setFolder($0)}} label:{
                Label(model.l("Будущий файл…","Future file…"),systemImage:"folder")
            }.buttonStyle(EdgeButton(large:true))
            Spacer()
            Text("\(desk.items.count) / \(ExportDesk.maximum)").foregroundStyle(model.skin.muted).monospacedDigit()
        }.disabled(desk.items.count>=ExportDesk.maximum)
        Block {
            ToolEntry(symbol:"arrow.down.doc",title:model.l("Следующая загрузка","Next download"),subtitle:watchStatus) {
                if desk.observer.active {
                    Button(model.l("Отменить","Cancel")){desk.observer.end()}.buttonStyle(EdgeButton())
                } else {
                    Button(model.l("На 15 минут…","For 15 min…")){armRequested=true}.buttonStyle(EdgeButton())
                        .disabled(desk.items.count>=ExportDesk.maximum)
                }
            }
        }
        .alert(model.l("Дождаться новой загрузки?","Watch for one new transfer?"),isPresented:$armRequested) {
            Button(model.l("Отмена","Cancel"),role:.cancel){}
            Button(model.l("Выбрать папку…","Choose folder…")){
                let project=model.project.id
                model.selectLocal(folder:true){desk.arm($0,owner:project)}
            }
        } message:{
            Text(model.l("В течение 15 минут YSKlanet будет проверять имена обычных файлов в одной локальной папке до 1500 элементов. Запустите загрузку после сигнала о готовности. Временный файл должен оканчиваться на .crdownload, .part или .download, а итоговый появиться через переименование.",
                         "YSKlanet checks file names in one local folder of up to 1,500 items for 15 minutes. Start after the ready message. The temporary file must end in .crdownload, .part or .download and be renamed in place."))
        }
        if let folder=desk.folder {
            VStack(alignment:.leading,spacing:10) {
                Text(folder.url.lastPathComponent).lineLimit(1).font(.headline)
                HStack(spacing:9) {
                    TextField(model.l("Имя файла, например Монтаж.mov","File name, e.g. Final.mov"),text:$desk.filename)
                    Button(model.l("Начать","Begin")){desk.confirmFolder(owner:model.project.id)}
                        .buttonStyle(EdgeButton(tint:model.skin.accent))
                        .disabled(!StudioFile.component(desk.filename,allowed:StudioFile.watchable))
                    FlatIcon(symbol:"xmark",label:model.l("Отмена","Cancel")){desk.setFolder(nil)}
                }
                ToolHint(value:model.l("Проверяется только названный файл. Содержимое папки не индексируется.","Only the named file is checked. No directory indexing."))
            }.padding(16).background(model.skin.surface,in:RoundedRectangle(cornerRadius:10))
        }
        if desk.error {ToolHint(value:model.l("Проверьте расширение, повторное добавление и лимит в восемь файлов.","Check file type, duplicates and the eight-file limit."),warning:true)}
        if desk.items.isEmpty {
            VStack(alignment:.leading,spacing:16) {
                Image(systemName:"arrow.down.circle.dotted").font(.system(size:27)).foregroundStyle(model.skin.accent)
                Text(model.l("Перед экспортом из монтажной программы","Before exporting from the editor")).font(.headline)
                Text(model.l("Выберите «Будущий файл» и задайте то же имя, что в редакторе. Сверните YSKlanet. После сигнала проверьте готовность в редакторе.",
                             "Choose Future file and use the exact name from your editor. Minimize YSKlanet. After the signal, check completion in the editor."))
                    .foregroundStyle(model.skin.muted).lineSpacing(3)
            }.padding(22).frame(maxWidth:.infinity,alignment:.leading).background(model.skin.surface.opacity(0.7),in:RoundedRectangle(cornerRadius:12))
        } else {
            ForEach(desk.items) {item in ExportRow(model:model,item:item)}
        }
        ToolHint(value:model.l("Пауза в записи не гарантирует завершение экспорта. Если запись возобновится, статус обновится. Наблюдение работает до шести часов в этом сеансе.",
                               "Inactivity does not prove a successful export. New writes resume tracking. Each watch runs for up to six hours in this session."))
    }
    private var watchStatus:String {
        let o=desk.observer
        switch o.phase {
        case .idle:return model.l("Один новый .crdownload, .part или .download в выбранной папке","One new .crdownload, .part or .download in a folder")
        case .preparing:return model.l("Проверяю папку…","Checking folder…")
        case .armed:return model.l("Готово. Начните загрузку в ","Ready. Start a download in ")+o.folder+" · "+SessionTimer.format(o.remaining)
        case .ambiguous:return model.l("Несколько загрузок. Выберите один файл вручную.","Multiple downloads. Select one file manually.")
        case .unavailable:return model.l("Нет доступа к папке или в ней более 1500 объектов.","Folder unavailable or over 1,500 items.")
        case .expired:return model.l("За 15 минут новой загрузки не было.","No new transfer in 15 minutes.")
        }
    }
}
private struct ExportRow:View {
    let model:EdgeModel
    let item:ExportTask
    @State private var amount=""
    var body:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Image(systemName:"doc").foregroundStyle(model.skin.accent)
                Text(item.title).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if item.signal.stamp != nil && item.signal.phase != .expired {
                    FlatIcon(symbol:"folder",label:model.l("Показать в Finder","Reveal in Finder")){item.reveal()}
                }
                FlatIcon(symbol:"xmark",label:model.l("Остановить наблюдение","Stop watching")){model.work.exports.remove(item.id)}
            }
            HStack {
                Text(item.temporary != nil ? model.l("Временный файл","Temporary file"):item.signal.phase.label(model.ru)).foregroundStyle(Color.ice)
                if let p=model.projects.book.list.first(where:{$0.id==item.owner}) {
                    Text("·  "+p.title).foregroundStyle(model.skin.muted).lineLimit(1)
                }
                Spacer()
                if let seconds=item.signal.eta {
                    Text("≈ "+SessionTimer.format(seconds)).monospacedDigit()
                }
                if let bytes=item.signal.rate { Text(StudioFile.byteString(Int64(min(bytes,1e15)))+model.l("/с","/s")) }
                Text(StudioFile.byteString(item.signal.size)).monospacedDigit()
            }.font(.planet(13,600))
            if let share=item.signal.share {
                ProgressView(value:share).progressViewStyle(.linear)
            }
            if item.signal.phase != .expired {
                HStack {
                    Text(model.l("Ожидаемый размер, МБ","Target size, MB"))
                    TextField("—",text:$amount).frame(width:81)
                        .onChange(of:amount){ _,new in
                            let clean=String(new.filter{$0.isASCII && $0.isNumber}.prefix(7))
                            if amount != clean {amount=clean}
                            item.signal.expected=Int64(clean).flatMap{$0>0 ? $0*1_000_000:nil}
                        }
                    Spacer()
                    if let share=item.signal.share { Text("\(Int(share*100))% "+model.l("от размера","of target size")) }
                }.font(.planet(12,500)).foregroundStyle(model.skin.muted)
                    .onAppear{if let n=item.signal.expected {amount=String(n/1_000_000)}}
            }
        }.padding(16).background(model.skin.surface,in:RoundedRectangle(cornerRadius:10))
    }
}
