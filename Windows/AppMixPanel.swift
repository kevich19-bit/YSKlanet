import SwiftUI
import AppKit

struct AppMixPanel:View {
    let desk:ConsoleModel
    private var mixer:Mixer {desk.mixer}
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        @Bindable var mixer=mixer
        if #available(macOS 14.2,*) {
            DeskSection(title:l("Громкость программ","Volume by app")) {
                HStack(spacing:12) {
                    Picker(l("Программа","Application"),selection:$mixer.chosen) {
                        Text(l("Выберите программу со звуком","Choose an app playing audio")).tag(nil as LocalApplication?)
                        if let selected=mixer.chosen,!desk.apps.contains(selected) {
                            Text(selected.label+l(" · закрыто"," · closed")).tag(Optional(selected))
                        }
                        ForEach(desk.apps) {app in
                            Text(app.label+"  ·  \(app.id)").tag(Optional(app))
                        }
                    }.labelsHidden().frame(maxWidth:270)
                    Spacer(minLength:0)
                    Picker(l("Длительность","Duration"),selection:$mixer.minutes) {
                        ForEach([5,10,30],id:\.self){m in Text("\(m)"+l(" мин"," min")).tag(m)}
                    }.labelsHidden().frame(width:82)
                    Button(l("Добавить…","Add…")) {mixer.pending=mixer.chosen}
                        .buttonStyle(DeskAction(main:true)).disabled(mixer.chosen.map{!mixer.canAdd($0)} ?? true)
                }.padding(.vertical,13)
                DeskDivider()
                DeskRow(title:l("До трёх программ","Up to three apps"),
                        subtitle:l("Начальная громкость 60%. Системный уровень останется прежним.",
                                   "Starts at 60%. Your Mac’s volume stays the same.")) {
                    Text("\(mixer.strips.count) / \(Mixer.capacity)").foregroundStyle(Color.steel).font(.figures(13,600))
                }
            }.alert(l("Управлять звуком этой программы?","Control this app’s audio?"),
                    isPresented:Binding(get:{mixer.pending != nil},set:{if !$0 {mixer.pending=nil}}),
                    presenting:mixer.pending) {app in
                Button(l("Отмена","Cancel"),role:.cancel){}
                Button(l("Подключить","Connect")) {mixer.connectFader(app)}
            } message: {app in
                let heading=app.label+" · PID \(app.id) · \(mixer.minutes) "+l("мин","min")
                Text(heading + "\n\n" +
                     l("macOS может запросить запись системного аудио. Микшер подключит только этот процесс и направит его звук на текущий выход. Возможна задержка. При отключении вернётся исходная громкость.",
                       "macOS may request system audio recording access. Only this process is routed to the current output. You may hear a delay. Disconnecting restores the original volume."))
            }
            if let issue=mixer.issue {
                DeskFootnote(value:explain(issue),warn:true)
            }
            if mixer.active {
                DeskSection(title:l("Сейчас в микшере","Active channels")) {
                    ForEach(mixer.strips) {item in
                        AppMixStrip(desk:desk,item:item)
                        if item.id != mixer.strips.last?.id {DeskDivider()}
                    }
                }
                HStack {
                    Spacer()
                    Button(l("Вернуть весь звук","Restore all audio")){mixer.stop()}.buttonStyle(DeskAction())
                }
            }
            DeskFootnote(value:l("Включите воспроизведение в программе, затем выберите её здесь. Подходит для одного стереовыхода по умолчанию. Браузеры с отдельным аудиопроцессом и защищённые материалы могут не поддерживаться.",
                               "Start playback in an app before selecting it. Requires one default stereo output. Protected content and browsers with a separate audio process may not work."))
            DeskSection(title:l("Как работает сеанс","During a session")) {
                tip("ear",l("Громкость меняется в памяти без записи файлов и доступа к микрофону.",
                             "Audio is adjusted in memory. No files are recorded and the microphone is not used."))
                DeskDivider()
                tip("arrow.uturn.backward",l("При смене выхода, сне, блокировке, закрытии панели или по таймеру звук возвращается к исходной громкости.",
                                             "Switching output, sleep, lock, closing this panel or expiry restores the original volume."))
            }
        } else { DeskFootnote(value:explain(.unsupported)) }
    }
    private func tip(_ symbol:String,_ title:String)->some View {
        HStack(spacing:14) {
            Image(systemName:symbol).foregroundStyle(Color.ember).frame(width:20)
            DeskFootnote(value:title)
        }.padding(.vertical,13)
    }
    private func explain(_ issue:MixIssue)->String {
        switch issue {
        case .noOutput:l("Запустите звук на основном выходе Mac и повторите. У дочернего процесса может быть свой аудиовыход.",
                         "Play audio on your Mac’s default output and retry. A child process may own the audio.")
        case .gone:l("Программа закрыта или недоступна. Обновите список.","App no longer available. Refresh the list.")
        case .format:l("Этот формат не поддерживается. Требуется стерео 44,1–96 кГц.","Unsupported format. Stereo at 44.1–96 kHz required.")
        case .unavailable,.interrupted:l("Звук не подключён. Проверьте разрешение на запись системного аудио и выбранный выход.",
                                        "No connection. Check system audio recording permission and output.")
        case .unsupported:l("Для управления звуком отдельных программ нужна macOS 14.2 или новее.","The mixer needs macOS 14.2 or later.")
        case .timeout:l("Сеанс завершён. Громкость восстановлена.","Session ended. Original volume restored.")
        case .route:l("Выход изменился. Возобновите воспроизведение и добавьте программу заново.",
                      "Output changed. Resume playback and add the app again.")
        }
    }
}

private struct AppMixStrip:View {
    let desk:ConsoleModel
    @Bindable var item:AppFader
    var body:some View {
        VStack(spacing:10) {
            HStack {
                if let icon=item.app.owner.icon {Image(nsImage:icon).resizable().frame(width:21,height:21)}
                Text(item.app.label).font(.planet(14,700)).lineLimit(1)
                Spacer()
                Text(desk.remaining(item.until)).font(.figures(12,575)).foregroundStyle(Color.steel)
                Button(desk.l("Вернуть","Restore")){desk.mixer.dismiss(item)}.buttonStyle(DeskAction())
            }
            HStack(spacing:14) {
                Button {item.muted.toggle()} label:{
                    Image(systemName:item.muted || item.value==0 ? "speaker.slash.fill":"speaker.wave.2.fill")
                        .foregroundStyle(item.muted ? Color.ember:Color.steel).frame(width:25,height:25)
                }.buttonStyle(.plain)
                    .accessibilityLabel(item.muted ? desk.l("Включить звук","Unmute"):desk.l("Без звука","Mute"))
                Slider(value:Binding(get:{Double(item.value)},set:{item.value=Int($0.rounded())}),in:0...100,step:1)
                    .disabled(item.muted).accessibilityLabel(item.app.label)
                Text("\(item.muted ? 0:item.value)%").font(.figures(13,650)).frame(width:48,alignment:.trailing)
                ProgressView(value:Double(item.meter),total:100).frame(width:70)
                    .accessibilityLabel(desk.l("Уровень","Peak level"))
            }
        }.padding(.vertical,13)
    }
}
