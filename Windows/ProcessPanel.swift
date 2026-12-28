import SwiftUI
import AppKit

struct InspectionPanel:View {
    let desk:ConsoleModel
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    @State private var intent:LocalApplication?
    @State private var force=false
    @State private var asking=false
    var body:some View {
        @Bindable var inspector=desk.inspector
        TrafficPanel(desk:desk)
        DeskSection(title:l("Одно приложение","One application")) {
            HStack(spacing:12) {
                if let icon=inspector.selection?.owner.icon {Image(nsImage:icon).resizable().frame(width:28,height:28)}
                Picker(l("Программа","App"),selection:Binding(get:{inspector.selection},set:{inspector.select($0)})) {
                    Text(l("Выберите приложение","Choose app")).tag(nil as LocalApplication?)
                    if let chosen=inspector.selection,!desk.apps.contains(chosen) {
                        Text(chosen.label+l(" · закрыто"," · closed")).tag(Optional(chosen))
                    }
                    ForEach(desk.apps) {app in
                        Text(app.label+"  ·  \(app.id)").tag(Optional(app))
                    }
                }.labelsHidden()
                Spacer()
                Button(l("Проверить","Inspect")) {inspector.refresh()}
                    .buttonStyle(DeskAction(main:true)).disabled(inspector.selection==nil)
            }.padding(.vertical,13)
            DeskDivider()
            HStack(spacing:18) {
                metric("PID",inspector.selection.map{String($0.id)} ?? "—")
                metric(l("В памяти","Resident"),inspector.usage?.memory.map{ByteCountFormatter.string(fromByteCount:Int64(clamping:$0),
                                                                                        countStyle:.memory)} ?? "—")
                metric(l("Потоки","Threads"),inspector.usage?.threads.map{String($0)} ?? "—")
            }.padding(.vertical,17)
        }
        PortReview(desk:desk)
        DeskFootnote(value:l("Данные на момент проверки. Система может скрывать часть сведений. Дочерние процессы не учитываются. Сетевые подключения не создаются.",
                             "Point-in-time data. macOS can restrict visibility. Excludes child processes and makes no network connections."))
        DeskSection(title:l("Завершение","Quit")) {
            DeskRow(title:l("Попросить программу выйти","Ask app to quit"),
                    subtitle:l("Только сторонние приложения текущего пользователя","Third-party apps owned by this user")) {
                Button(l("Выйти…","Quit…")) {ask(false)}
                    .buttonStyle(DeskAction()).disabled(inspector.selection?.canQuit != true)
            }
            if let time=inspector.exitRequest {
                DeskDivider()
                if inspector.canForce {
                    DeskRow(title:l("Программа не отвечает?","App not responding?"),
                        subtitle:l("Укажите PID из строки выше. Несохранённые данные будут потеряны.",
                                   "Type the PID shown above. Unsaved data will be lost.")) {
                        HStack(spacing:8) {
                            TextField("PID",text:$inspector.confirmPID).textFieldStyle(.roundedBorder)
                                .frame(width:83).onChange(of:inspector.confirmPID){_,v in
                                    inspector.confirmPID=String(v.prefix(9).filter(\.isNumber))
                                }
                            Button(l("Завершить…","Force…")){ask(true)}.buttonStyle(DeskAction())
                                .disabled(inspector.confirmPID != inspector.selection.map{String($0.id)})
                        }
                    }
                } else {
                    DeskFootnote(value:l("Ожидаем обычного выхода","Waiting for a normal quit")+"  ·  "+desk.remaining(time+8))
                        .padding(.vertical,14)
                }
            }
        }
        if inspector.result != .none {
            DeskFootnote(value:resultText,warn:inspector.result == .denied)
        }
        QuitGroup(desk:desk)
        Spacer(minLength:0)
            .alert(force ? l("Завершить принудительно?","Force quit?"):l("Попросить выйти?","Request normal quit?"),
                   isPresented:$asking,presenting:intent) {app in
                Button(l("Отмена","Cancel"),role:.cancel){desk.inspector.confirmPID=""}
                Button(force ? l("Завершить принудительно","Force quit"):l("Закрыть программу","Quit app"),
                       role:.destructive) {desk.inspector.quit(app,force:force)}
            } message: {app in
                Text(app.label+" · PID \(app.id)\n"+(force ?
                    l("Изменения могут быть потеряны без предупреждения.","Unsaved changes may be lost without warning."):
                    l("Программа может запросить сохранение или отказаться.","The app can request a save or decline.")))
            }
    }
    private func metric(_ key:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(key).font(.planet(12)).foregroundStyle(Color.steel)
            Text(value).font(.figures(19,600)).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func ask(_ hard:Bool) {
        guard let selected=desk.inspector.selection,selected.canQuit else {return}
        intent=selected;force=hard;asking=true
    }
    private var resultText:String {
        switch desk.inspector.result {
        case .none:""
        case .gone:l("Процесс изменился или завершён.","Process changed or exited.")
        case .denied:l("Операция недоступна для этого процесса.","Operation unavailable for this process.")
        case .sent:l("Запрос передан. Ожидаем выхода.","Request sent. Waiting for the app to quit.")
        case .closed:l("Программа завершила работу.","The app exited.")
        }
    }
}

struct QuitPanel:View {
    let desk:ConsoleModel
    @State private var selected:NSRunningApplication?
    @State private var minutes=30
    @State private var confirmation=false
    @State private var music=false
    @State private var mode=MusicPolicy.play
    private func detail(_ policy:MusicPolicy)->String {
        switch policy {
        case .play:l("Фоновый запуск в течение 2 с после ▶︎. Это совпадение по времени. macOS может не передать сигнал. Текст клавиш не читается.",
                     "Background launch within 2 s of ▶︎. This is a timing estimate. macOS may not deliver it. No typed text is read.")
        case .background:l("Если открыть окно «Музыки» до конца отсчёта, программа останется открытой.",
                           "Bring Music to the front before the countdown ends to keep it open.")
        case .anyLaunch:l("Включая ручной запуск. Сохраните изменения перед включением.",
                          "Includes manual launches. Save changes before enabling.")
        }
    }
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        let rules=desk.rules
        HStack {
            Text(l("Новый сеанс","New session")).font(.planet(14,650))
            Spacer()
            Picker(l("Длительность","Duration"),selection:$minutes) {
                ForEach([10,30,60],id:\.self) {n in Text("\(n) "+l("мин","min")).tag(n)}
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:225)
        }
        DeskSection(title:"Apple Music") {
            if rules.musicDeadline==0 {
                Picker(l("Сценарий","Mode"),selection:$mode) {
                    ForEach(MusicPolicy.allCases) {p in Text(p.title(desk.ru)).tag(p)}
                }.labelsHidden().pickerStyle(.segmented).padding(.top,10)
            }
            let selectedMode=rules.musicDeadline>0 ? rules.policy:mode
            DeskRow(title:selectedMode.title(desk.ru),subtitle:detail(selectedMode)) {
                if rules.musicDeadline>0 {
                    Text(desk.remaining(rules.musicDeadline)).font(.figures(12)).foregroundStyle(Color.ember)
                    Button(l("Стоп","Stop")){rules.stopMusic()}.buttonStyle(DeskAction())
                } else {
                    Button(l("Включить…","Start…")){music=true;confirmation=true}.buttonStyle(DeskAction())
                }
            }
            if rules.musicDeadline>0 && (rules.sawPlay || rules.musicSkipped) {
                DeskFootnote(value:rules.sawPlay ? l("Получен сигнал воспроизведения.","Play signal received."):
                                 l("Последний запуск оставлен открытым.","Last launch was kept open.")).padding(.bottom,9)
            }
        }
        DeskSection(title:l("После последнего окна","After the last window")) {
            DeskRow(title:l("Выбранная программа","Selected app"),
                    subtitle:l("Когда окон не осталось и вы перешли в другое приложение.",
                               "Once all windows are closed and you’ve switched to another app.")) {
                if let target=rules.idle {
                    Text(target.label).lineLimit(1)
                    Text(desk.remaining(rules.idleDeadline)).font(.figures(12)).foregroundStyle(Color.ember)
                    Button(l("Стоп","Stop")) {rules.stopIdle()}.buttonStyle(DeskAction())
                } else if !desk.trusted {
                    Button(l("Доступ…","Allow…")) {desk.requestAX()}.buttonStyle(DeskAction())
                }
            }
            if rules.idle==nil && desk.trusted {
                DeskDivider()
                HStack(spacing:12) {
                    RunningPicker(desk:desk,placeholder:l("Открытая программа","Open app"),selected:$selected,
                                  filter:{$0.canQuit && !$0.owner.isHidden})
                    Button(l("Включить…","Start…")) {music=false;confirmation=true}
                        .buttonStyle(DeskAction()).disabled(selected==nil || selected?.isTerminated==true)
                }.padding(.vertical,13)
            }
        }
        DeskFootnote(value:l("Перед обычным выходом вы увидите окно с обратным отсчётом. Нажмите «Оставить открытым» в течение 10 секунд, чтобы снять правило. При сне и закрытии YSKlanet Windows оба правила сбрасываются.",
            "A countdown appears before a normal quit request. Choose Keep open within 10 seconds to cancel the rule. Sleep or closing YSKlanet Windows clears both rules."))
        if rules.refused || rules.sent {
            DeskFootnote(value:rules.refused ? l("Правило не удалось применить. Проверьте приложение, окна и доступ.",
                                                  "Could not apply. Check app, windows and access."):
                l("Запрос на выход отправлен. Программа может отказаться.","Quit request sent. The app can decline."),warn:rules.refused)
        }
        Spacer(minLength:0).alert(l("Включить временное правило?","Start this temporary rule?"),
                                 isPresented:$confirmation) {
            Button(l("Отмена","Cancel"),role:.cancel){}
            Button(l("Включить","Start")) {
                desk.now=ProcessInfo.processInfo.systemUptime
                desk.rules.ru=desk.ru
                if music {rules.armMusic(seconds:minutes*60,policy:mode)}
                else if let selected,let app=LocalApplication(selected) {rules.armIdle(app,seconds:minutes*60)}
            }
        } message:{
            let name=music ? "Apple Music":(selected?.localizedName ?? "App")
            let duration="\(minutes) " + l("мин","min")
            let note=l("После отсчёта будет отправлен запрос на обычный выход. Сохраните работу.",
                       "A normal quit request follows the countdown. Save your work.")
            let lines=[name+" · "+duration,music ? detail(mode):nil,note].compactMap{$0}
            Text(lines.joined(separator:"\n"))
        }
    }
}
