import SwiftUI

struct WorkIsland:View {
    let model:EdgeModel
    let preview:Bool
    var kit:Workbench {model.work}
    private var headline:(String,String,String,WorkTool) {
        if let event=kit.devices.event {
            let item=event.item
            let detail=switch event {
            case .joined: model.l("Подключено","Connected")
            case .left: model.l("Отключено","Disconnected")
            case .low: model.l("Низкий заряд","Low battery")
            }
            return (item.icon,item.name,detail+(item.percent.map{" · \($0)%"} ?? ""),.devices)
        }
        if kit.conversion.active {
            return ("film",model.l("Экспорт копии","Exporting a copy"),
                    kit.conversion.format.rawValue.uppercased()+" · \(Int(kit.conversion.progress*100))%",.media)
        }
        if let w=kit.exports.featured {
            let status=w.temporary != nil ? model.l("Временный файл","Temporary file"):w.signal.phase.label(model.ru)
            let detail=w.signal.stamp == nil ? status:status+" · "+StudioFile.byteString(w.signal.size)
            return ("arrow.down.circle",w.title,detail,.watch)
        }
        if let audio=kit.music.current {
            return ("headphones",kit.music.cue ?? audio.name,
                    StudioFile.timeString(kit.music.position)+"  /  "+StudioFile.timeString(kit.music.duration),.player)
        }
        if let item=kit.devices.list.first(where:{$0.percent != nil}),let n=item.percent {
            return (item.icon,item.name,model.l("Заряд","Charge")+" · \(n)%",.devices)
        }
        let sound=kit.audio.routes.playing
        return (sound?.symbol ?? "switch.2",sound?.name ?? model.title(.workbench),
                model.l("Вывод звука","Audio output"),.audio)
    }
    var body:some View {
        Group {
            if model.prefs.hideIslandContent {
                Button {model.openTool(.windows)} label: {
                    Label(model.l("Открыть инструменты","Open tools"),systemImage:"eye.slash")
                }.buttonStyle(EdgeButton(large:true))
            } else if kit.live.busy {
                WindowIsland(model:model)
            } else {
                VStack(spacing:5) {
                    info
                    Color.line.frame(height:1)
                    actions
                }.padding(.horizontal,11)
            }
        }.frame(maxWidth:.infinity).frame(height:104)
        .background(Color.tile,in:RoundedRectangle(cornerRadius:13))
        .onAppear {if !preview {kit.tick(model,force:true)}}
        .allowsHitTesting(!preview)
    }
    private var info:some View {
        let lead=headline
        return HStack(spacing:7) {
            Button {model.openTool(lead.3)} label:{
                HStack(spacing:10){
                    if lead.3 == .player && kit.music.playing && kit.music.showLevels && model.animating {
                        PlaybackMeter(deck:kit.music,tint:model.tone,compact:true).frame(width:32,height:24)
                    } else {Image(systemName:lead.0).font(.system(size:19)).foregroundStyle(Color.solar).frame(width:24)}
                    VStack(alignment:.leading,spacing:4){
                        Text(lead.1).font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                        Text(lead.2).font(.system(size:11)).lineLimit(1).foregroundStyle(Color.muted).minimumScaleFactor(0.82)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if lead.3 == .media {
                ProgressView(value:kit.conversion.progress).frame(width:64).tint(.solar)
            } else if lead.3 == .watch,let watch=kit.exports.featured,let part=watch.signal.share {
                Text("\(Int(part*100))%").font(.callout.monospacedDigit()).foregroundStyle(Color.ice)
                    .help(model.l("Доля заданного размера","Share of target size"))
            } else if kit.music.current != nil {
                FlatIcon(symbol:kit.music.playing ? "pause.fill":"play.fill",label:model.l("Пуск и пауза","Play or pause"),color:.solar){kit.music.toggle()}
                FlatIcon(symbol:"forward.end.fill",label:model.l("Далее","Next")) {kit.music.step(1)}
            } else {
                FlatIcon(symbol:"arrow.up.right",label:model.title(.workbench)) {model.openTool(lead.3)}
            }
        }.frame(height:47)
    }
    private var actions:some View {
        HStack(spacing:4){
            Menu {
                Button(model.l("Окна и раскладка","Windows and layout")){model.openTool(.windows)}
                if !kit.apps.choices.isEmpty {Divider()}
                ForEach(kit.apps.filtered(search:"",project:model.project,onlyProject:false)) { choice in
                    Button(choice.name) {
                        if !choice.activate() {model.openTool(.windows)}
                        else if !model.pinned {model.setExpanded(false)}
                    }
                }
            } label:{Image(systemName:"macwindow.on.rectangle").frame(width:29)}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(model.l("Сменить программу","Switch app"))
            Spacer(minLength:0)
            Menu {
                Text(model.l("Выход звука для всего Mac","Output for the entire Mac"))
                ForEach(kit.audio.routes.outputs){ item in
                    Button((item.id==kit.audio.routes.output ? "✓  ":"")+item.name){kit.audio.apply(.select,to:item)}
                }
                Divider()
                Button(model.l("Настроить звук","Audio controls")){model.openTool(.audio)}
            } label:{Image(systemName:"speaker.wave.2").frame(width:29)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(kit.audio.pending)
                .accessibilityLabel(model.l("Сменить выход звука","Change audio output"))
            Spacer(minLength:0)
            Menu {
                Button(model.l("Все события","All activity")){model.openMac(.feed)}
                if !model.mac.feed.rows.isEmpty {
                    Divider()
                    Text(model.l("Скопировать событие","Copy event"))
                    ForEach(Array(model.mac.feed.ordered.prefix(6))) {entry in
                        let time=entry.date.formatted(date:.omitted,time:.standard)
                        Button(time+" · "+String(entry.compact(model.ru).prefix(56))) {
                            model.copyPulses([entry],includeTime:entry.source != .notice)
                        }
                    }
                }
            } label:{Image(systemName:model.mac.feed.rows.isEmpty ? "bell":"bell.badge").frame(width:22)}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(model.l("События YSKlanet","YSKlanet activity"))
            ForEach([WorkTool.media,.watch,.player,.devices,.files]) { tool in
                Spacer(minLength:0)
                if tool == .player,!kit.music.queue.isEmpty {
                    Menu {
                        Button(tool.name(model.ru)){model.openTool(tool)}
                        Divider()
                        ForEach(kit.music.queue) {track in
                            Button((track.id==kit.music.selected ? "✓  ":"")+track.name) {
                                let wasPlaying=kit.music.playing
                                kit.music.select(track.id)
                                if wasPlaying {kit.music.toggle()}
                            }
                        }
                    } label:{Image(systemName:tool.symbol).frame(width:27)}
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel(model.l("Очередь","Queue"))
                } else {
                    FlatIcon(symbol:tool.symbol,label:tool.name(model.ru),color:tool==kit.tab ? .solar:.muted) {model.openTool(tool)}
                }
            }
        }.frame(height:30)
    }
}
