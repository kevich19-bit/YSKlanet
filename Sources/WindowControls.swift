import SwiftUI
import AppKit

struct WindowControls:View {
    let model:EdgeModel
    var live:WindowSession {model.work.live}
    @State private var confirmMovie=false
    @State private var showSetup=false
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:10){
                if live.busy {
                    Image(systemName:live.purpose == .movie ? "record.circle":"eye").foregroundStyle(model.skin.accent)
                    Text(status).font(.headline)
                    Spacer()
                    if live.running {
                        Text(StudioFile.timeString(Double(live.seconds))).font(.body.monospacedDigit())
                    }
                    Button(model.l("Стоп","Stop")){live.stop()}.buttonStyle(EdgeButton(tint:model.skin.accent))
                        .disabled(live.phase == .finishing)
                } else {
                    Text(model.l("Одно окно","One window")).font(.headline)
                    Spacer()
                    Button(model.l("На островок…","Preview on island…")){live.choose(.preview,owner:model)}
                        .buttonStyle(EdgeButton()).disabled(!model.prefs.island || model.prefs.hideIslandContent)
                    if #available(macOS 15.0,*) {
                        FlatIcon(symbol:"slider.horizontal.3",label:model.l("Параметры записи","Recording settings")){
                            showSetup.toggle()
                        }
                        Button {confirmMovie=true} label:{
                            Label(model.l("Записать…","Record…"),systemImage:"record.circle")
                        }.buttonStyle(EdgeButton())
                    }
                }
            }.disabled(!live.busy && (model.work.media.busy || !model.running))
            if #available(macOS 15.0,*),!live.busy,showSetup {MovieControls(model:model,live:live)}
            if live.phase == .active,live.purpose == .preview {
                HStack(spacing:10) {
                    if live.region == .whole {
                        Button(model.l("Выбрать область…","Select area…")){live.selectRegion()}
                            .buttonStyle(EdgeButton()).disabled(live.preview==nil)
                    } else {
                        Button(model.l("Вернуть всё окно","Show entire window")){live.wholeWindow()}.buttonStyle(EdgeButton())
                    }
                    if let frame=live.preview {
                        Text("\(frame.width) × \(frame.height) px").font(.figures(12)).foregroundStyle(model.skin.muted)
                    }
                }
            }
            if !live.busy,let file=live.saved {
                HStack {
                    Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(model.l("Показать","Reveal")){NSWorkspace.shared.activateFileViewerSelecting([file])}.buttonStyle(EdgeButton())
                    FlatIcon(symbol:"xmark",label:model.l("Скрыть","Dismiss")){live.clear()}
                }.font(.callout)
            } else if live.phase == .failure {
                ToolHint(value:model.l("Сеанс прерван. Проверьте доступность окна, папку и свободное место.",
                                       "Session interrupted. Check the window, folder and free space."),warning:true)
            }
            ToolHint(value:hint)
        }.padding(15).background(model.skin.surface,in:RoundedRectangle(cornerRadius:12))
        .sheet(isPresented:Binding(get:{live.selectionFrame != nil},set:{if !$0 {live.finishRegion(nil)}})) {
            if let frame=live.selectionFrame {RegionControls(model:model,frame:frame)}
        }
        .alert(model.l("Записать выбранное окно без звука?","Record a single window without audio?"),isPresented:$confirmMovie){
            Button(model.l("Отмена","Cancel"),role:.cancel){}
            Button(model.l("Выбрать папку…","Choose folder…")){
                model.selectLocal(folder:true) { folder in live.choose(.movie,owner:model,directory:folder) }
            }
        } message:{
            let text=model.l("Выберите окно в системной панели. Запись всего окна начнётся сразу. Файл MOV сохраняется в выбранной папке. Остановка здесь или в меню YSKlanet.",
                             "Select a window in the system picker. Recording its entire content starts immediately. The MOV goes to your chosen folder. Stop here or in the YSKlanet menu.")
            Text(recordingInfo+"\n\n"+text)
        }
    }
    private var recordingInfo:String {
        let options=live.busy ? live.current:live.setup
        let cursor = !options.pointer ? model.l("без курсора","cursor off") :
            (options.clicks ? model.l("курсор и клики","cursor and clicks"):model.l("с курсором","cursor on"))
        return options.preset.label+" · "+String(options.limit)+model.l(" с"," s")+" · "+cursor
    }
    private var status:String {
        switch live.phase {
        case .choosing:return model.l("Выберите окно","Choose a window")
        case .starting:return model.l("Подключение…","Starting…")
        case .finishing:return model.l("Завершение…","Finishing…")
        default:return live.purpose == .movie ? model.l("Идёт запись","Recording"):model.l("Окно на островке","Window on island")
        }
    }
    private var hint:String {
        if live.busy {
            if live.purpose == .movie {
                return recordingInfo+"\n"+model.l("MOV без звука. Закрытие или сворачивание YSKlanet остановит запись.",
                               "Silent MOV. Closing or minimizing YSKlanet stops recording.")
            }
            return model.l("До 5 минут без сохранения. Если закрыть островок или сменить страницу, просмотр остановится.",
                           "Up to 5 minutes without saving. Closing the island or changing its page stops the preview.")
        }
        if !model.running {return model.l("Снимите паузу в меню YSKlanet.","Resume overlays in the YSKlanet menu.")}
        if model.prefs.hideIslandContent || !model.prefs.island {
            return model.l("Для просмотра включите островок и разрешите показ его содержимого.","Preview needs an enabled island with visible content.")
        }
        return model.l("Выбор через macOS. До 5 минут без звука. Запись MOV доступна с macOS 15.",
                       "Uses the macOS picker. Up to 5 minutes, no audio. MOV recording requires macOS 15.")
    }
}

struct WindowIsland:View {
    let model:EdgeModel
    var live:WindowSession {model.work.live}
    var body:some View {
        HStack(spacing:9) {
            ZStack {
                if let picture=live.preview {
                    Image(decorative:picture,scale:1).resizable().scaledToFit()
                } else {
                    Image(systemName:live.purpose == .movie ? "record.circle.fill":"macwindow")
                        .font(.system(size:26)).foregroundStyle(Color.solar)
                }
            }.frame(maxWidth:.infinity).frame(height:91).background(Color.black,in:RoundedRectangle(cornerRadius:8))
            VStack(spacing:8) {
                Text(live.phase == .choosing ? model.l("Выбор","Picker"):(live.purpose == .movie ? model.l("Запись","Recording"):model.l("Просмотр","Preview"))).font(.headline)
                Text(StudioFile.timeString(Double(live.seconds))).font(.callout.monospacedDigit()).foregroundStyle(Color.muted)
                Button(model.l("Стоп","Stop")){live.stop()}.buttonStyle(EdgeButton(tint:.solar)).disabled(live.phase == .finishing)
            }.frame(width:105)
        }.padding(.horizontal,9)
    }
}

private struct MovieControls:View {
    let model:EdgeModel
    @Bindable var live:WindowSession
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Divider()
            HStack {
                Text(l("Размер и частота","Size and frame rate")).font(.planet(12.5,625))
                Spacer()
                Picker(l("Профиль","Profile"),selection:$live.setup.preset) {
                    ForEach(RecordingSetup.Preset.allCases){preset in Text(preset.label).tag(preset)}
                }.labelsHidden().frame(width:204)
                Picker(l("Лимит","Limit"),selection:$live.setup.duration) {
                    ForEach([30,60,180,300],id:\.self){value in Text(String(value)+l(" с"," s")).tag(value)}
                }.labelsHidden().frame(width:90)
            }
            HStack(spacing:20) {
                Toggle(l("Показывать курсор","Show cursor"),isOn:$live.setup.pointer)
                Toggle(l("Подсвечивать нажатия","Highlight clicks"),isOn:$live.setup.clicks).disabled(!live.setup.pointer)
            }.toggleStyle(.switch).controlSize(.small)
            ToolHint(value:l("Указан предел по длинной стороне. Частота зависит от окна и нагрузки. Настройки действуют до выхода.",
                             "Long-side limit. Frame rate depends on window activity and load. Choices last until quit."))
        }.font(.planet(12.5)).tint(model.skin.accent)
    }
}

struct RegionControls:View {
    let model:EdgeModel
    let frame:CGImage
    @State var selected=ImageZone.whole
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Text(l("Область на островке","Area on the island")).font(.planet(20,725))
            Text(l("Выделите прямоугольник на стоп-кадре. Островок покажет только эту часть. В память для обрезки поступают кадры всего выбранного окна.",
                   "Drag across this still. Only the selected area appears on the island. Full frames of the chosen window are cropped in memory."))
                .font(.planet(13)).foregroundStyle(model.skin.muted).fixedSize(horizontal:false,vertical:true)
            FrameBoard(source:frame,marks:[FrameMark(kind:.crop,zone:selected)],accent:model.skin.accent){selected=$0.zone}
            HStack {
                if let zone=selected.pixels(frame) {
                    Text("\(Int(zone.width)) × \(Int(zone.height))").font(.figures(13))
                }
                Spacer()
                Button(l("Отмена","Cancel")){model.work.live.finishRegion(nil)}
                    .buttonStyle(EdgeButton()).keyboardShortcut(.cancelAction)
                Button(l("Выбрать","Select")){model.work.live.finishRegion(selected)}
                    .buttonStyle(EdgeButton(tint:model.skin.accent)).keyboardShortcut(.defaultAction)
                    .disabled(selected == .whole || (selected.pixels(frame)?.width ?? 0)<8 || (selected.pixels(frame)?.height ?? 0)<8)
            }
        }.padding(22).frame(width:670,height:502).background(model.skin.background).preferredColorScheme(.dark)
    }
}
