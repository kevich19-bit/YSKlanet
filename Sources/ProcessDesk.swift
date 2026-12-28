import SwiftUI

struct ProcessDesk:View {
    let model:EdgeModel
    let detail:(AIJob)->Void
    @State private var setup=false
    private var tone:StudioSkin {model.skin}
    private var hub:AIHub {model.ai}
    private var linked:Bool {hub.folder != nil && !hub.unavailable}
    private var language:Language {model.prefs.language}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:16) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(l("Экспорт и загрузки","Exports and downloads")).font(.planet(16,675))
                        Text(l("Следите за размером файла без дополнительных настроек.",
                               "Follow file size without setting up a feed.")).foregroundStyle(tone.muted)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer(minLength:0)
                    Button(l("Выбрать файл…","Choose file…")) {
                        model.mac.choices.setActivity(.exports,show:true)
                        model.selectExport()
                    }.buttonStyle(EdgeButton())
                    Button(l("Загрузки","Downloads")) {
                        model.mac.choices.setActivity(.exports,show:true)
                        model.openTool(.watch)
                    }.buttonStyle(EdgeButton())
                }.padding(.bottom,19)
                Color.line.frame(height:1)
                HStack(spacing:12) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(l("Локальные источники","Local sources")).font(.planet(16,675))
                        Text(linked ? (hub.folder?.lastPathComponent ?? "") :
                             l("По желанию. Понадобится скрипт из исходников.","Optional. Requires the script from the source archive."))
                            .foregroundStyle(tone.muted).lineLimit(2).truncationMode(.middle)
                    }
                    Spacer(minLength:0)
                    if linked {
                        Button {hub.reload(initial:true)} label:{Image(systemName:"arrow.clockwise")}
                            .buttonStyle(EdgeButton()).help(l("Перечитать","Refresh"))
                            .accessibilityLabel(l("Перечитать","Refresh"))
                        Button(l("Отключить папку","Unlink folder")) {hub.stop(forget:true);model.background.order=nil}
                            .buttonStyle(EdgeButton())
                    } else {
                        Button(l("Выбрать папку…","Choose folder…")) {model.pickStatuses()}.buttonStyle(EdgeButton(tint:tone.accent))
                    }
                }.padding(.vertical,15)
                DisclosureGroup(isExpanded:$setup) {
                    VStack(alignment:.leading,spacing:7) {
                        Text(l("1. В каталоге исходников выполните в Терминале","1. In Terminal, from the source directory run"))
                        Text(verbatim:"python3 -I -B Tools/activity.py init").font(.figures(12,575)).textSelection(.enabled)
                        Text(l("2. Подключите папку YSK Activity в домашнем каталоге и включите источник ниже.",
                               "2. Link YSK Activity in your home folder and enable a source below."))
                        Text(l("3. Для пробы включите «Рендер» и отправьте 12 из 80 кадров.","3. To try it, enable Rendering and report 12 of 80 frames."))
                        Text(verbatim:"python3 -I -B Tools/activity.py emit render demo running --units 12 80")
                            .font(.figures(11.5,575)).textSelection(.enabled)
                        Text(l("Примеры и удаление теста — в Docs/Processes.ru.md. Скрипт запускает источник. YSKlanet читает только локальные статусы.",
                               "See Docs/Processes.md for examples and cleanup. The source runs the script. YSKlanet only reads local status files."))
                        Text(l("Отключение чтения оставляет файлы и скрипт у вас. Уберите подключение также в программе-источнике.",
                               "Unlinking leaves files and the script in place. Disable the hook in its original app too."))
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,10)
                        .fixedSize(horizontal:false,vertical:true).foregroundStyle(tone.muted)
                } label:{Text(l("Как передать первый статус","How to send a first update")).foregroundStyle(tone.accent)}
                    .padding(.bottom,12)
                if hub.unavailable || hub.signalMissing {
                    Text(hub.unavailable ? l("Нет доступа к status.json. Выберите папку повторно.","Can't read status.json. Relink the folder.") :
                        l("Не удаётся прочесть activity.json. Проверьте настройку скрипта. Остальные статусы доступны.",
                          "Can't read activity.json. Check the adapter setup. Other status feeds are available."))
                        .foregroundStyle(tone.accent).fixedSize(horizontal:false,vertical:true).padding(.bottom,10)
                }
                ForEach(SignalKind.allCases) {kind in
                    Color.line.frame(height:1)
                    source(kind)
                }
                Color.line.frame(height:1)
                Text(l("Появятся события за последние сутки. После часа без обновлений активная задача помечается как устаревшая. Ответ ИИ и конец потока кадров требуют проверки.",
                       "Shows events from the past day. Running tasks go stale after an hour. Check AI replies and end-of-stream events yourself."))
                    .foregroundStyle(tone.muted).font(.planet(12)).fixedSize(horizontal:false,vertical:true).padding(.top,13)
            }.font(.planet(13,520)).padding(.horizontal,26).padding(.vertical,22)
        }
    }

    private func source(_ kind:SignalKind)->some View {
        let enabled=hub.signalKinds.contains(kind)
        let events=hub.signals.filter{$0.source==kind}
        let ids=Set(events.map(\.id))
        let rows=hub.jobs.filter{ids.contains($0.id)}
        let status = !enabled ? l("Выкл.","Off") : events.isEmpty ? l("Пока нет событий","No events yet") :
            rows.isEmpty ? l("Уже в сводке","Already in overview") : l("За сутки","Last 24h")+" · "+String(rows.count)
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                Image(systemName:kind.symbol).foregroundStyle(enabled ? tone.accent:tone.muted)
                    .frame(width:22).accessibilityHidden(true)
                Text(kind.name(language)).font(.planet(13.5,625)).lineLimit(1)
                Spacer(minLength:4)
                Text(status).foregroundStyle(tone.muted).lineLimit(1)
                Toggle(kind.name(language),isOn:Binding(
                    get:{hub.signalKinds.contains(kind)},set:{hub.setSignal(kind,enabled:$0)}))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(!linked)
            }.frame(minHeight:43)
            ForEach(rows){job in
                Button {detail(job)} label:{
                    HStack(spacing:10) {
                        let stale=job.inactive(model.date)
                        Text(job.title).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength:4)
                        if let p=job.progress,!stale {Text("\(p)%").font(.figures(12,600))}
                        Text(stale ? l("Нет обновлений","No updates"):job.state.label(language))
                            .foregroundStyle(stale ? tone.muted:job.state.color)
                        Text(job.date,format:.dateTime.hour().minute()).foregroundStyle(tone.muted)
                        Image(systemName:"chevron.right").foregroundStyle(tone.muted)
                    }.lineLimit(1).padding(.leading,34).padding(.bottom,11).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
