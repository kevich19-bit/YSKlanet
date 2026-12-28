import SwiftUI
import AppKit

struct ListeningTool:View {
    let model:EdgeModel
    var deck:ListeningDesk {model.work.music}
    @State private var dropping:UUID?
    @State private var showCues=false
    var body:some View {
        @Bindable var deck=deck
        HStack {
            ToolHeading(name:model.l("Очередь","Queue"))
            Text("\(deck.queue.count) / 32").foregroundStyle(model.skin.muted).monospacedDigit()
            Spacer()
            if !deck.queue.isEmpty {Button(model.l("Очистить","Clear")){deck.clear()}.buttonStyle(EdgeButton())}
            Button{model.importTracks()} label:{
                Label(model.l("Добавить аудио…","Add audio…"),systemImage:"plus")
            }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(deck.queue.count>=32)
        }
        if deck.failed {
            ToolHint(value:model.l("Проверьте формат, размер, доступ или дубли. Для подписей нужен текст UTF-8 в SRT, VTT или LRC.",
                                   "Check format, size, access and duplicates. Use UTF-8 SRT, VTT or LRC for captions."),warning:true)
        }
        VStack(spacing:16) {
            HStack(spacing:14) {
                Image(systemName:deck.playing ? "waveform":"headphones").font(.system(size:20)).foregroundStyle(model.skin.accent)
                Text(deck.current?.name ?? model.l("Выберите дорожку","Choose a track")).lineLimit(1).truncationMode(.middle).font(.planet(17,675))
                Spacer()
                PlaybackMeter(deck:deck,tint:model.skin.accent).frame(width:118,height:33)
            }
            if deck.cueCount>0 {
                Text(deck.cue ?? "…").font(.planet(16,600)).foregroundStyle(Color.ice)
                    .frame(maxWidth:.infinity,minHeight:38).lineLimit(3).multilineTextAlignment(.center)
            }
            HStack(spacing:10) {
                Text(StudioFile.timeString(deck.position))
                Slider(value:Binding(get:{min(max(0,deck.position),max(0.01,deck.duration))},set:{deck.seek($0)}),
                       in:0...max(0.01,deck.duration)).disabled(deck.duration<=0)
                    .accessibilityLabel(model.l("Позиция","Position"))
                Text(StudioFile.timeString(deck.duration))
            }.font(.figures(12,500)).monospacedDigit().foregroundStyle(model.skin.muted)
            HStack(spacing:14){
                IconControl(symbol:deck.repeatMode.icon,label:deck.repeatMode.name(model.ru),tint:deck.repeatMode == .none ? nil:model.skin.accent,size:32){deck.nextRepeat()}
                IconControl(symbol:"gobackward.10",label:model.l("Назад на 10 секунд","Back 10 seconds"),size:32){deck.seek(deck.position-10)}
                    .disabled(deck.duration==0)
                IconControl(symbol:"backward.end.fill",label:model.l("Назад","Back"),size:37){deck.step(-1)}
                    .disabled(deck.queue.count<2)
                Button{deck.toggle()} label:{
                    Image(systemName:deck.playing ? "pause.fill":"play.fill").font(.system(size:17,weight:.semibold))
                        .frame(width:46,height:46).foregroundStyle(model.skin.ink).background(model.skin.accent,in:Circle())
                }.buttonStyle(.plain).accessibilityLabel(deck.playing ? model.l("Пауза","Pause"):model.l("Пуск","Play"))
                IconControl(symbol:"forward.end.fill",label:model.l("Вперёд","Next"),size:37){deck.step(1)}
                    .disabled(deck.queue.count<2)
                IconControl(symbol:"goforward.10",label:model.l("Вперёд на 10 секунд","Forward 10 seconds"),size:32){deck.seek(deck.position+10)}
                    .disabled(deck.duration==0)
                IconControl(symbol:"shuffle",label:model.l("Перемешать остальные","Shuffle remaining"),size:32){deck.shuffle()}
                    .disabled(deck.queue.count<2)
            }.disabled(deck.current==nil)
            PlayerAdjustments(model:model,deck:deck)
        }.padding(20).background(LinearGradient(colors:[model.skin.highlight,model.skin.surface],startPoint:.topLeading,endPoint:.bottomTrailing),
                               in:RoundedRectangle(cornerRadius:13))
        HStack(spacing:12){
            Button{model.selectLocal {deck.attach($0)}} label:{
                Label(model.l("Добавить подписи…","Add captions…"),systemImage:"captions.bubble")
            }.buttonStyle(EdgeButton()).disabled(deck.current==nil)
            if deck.cueCount>0 {
                Button("\(deck.cueCount)  "+model.l("строк","cues")){showCues.toggle()}.buttonStyle(EdgeButton())
                    .popover(isPresented:$showCues){CueList(model:model,deck:deck)}
            }
            Spacer()
            Menu {
                Toggle(model.l("Индикатор","Level meter"),isOn:$deck.showLevels)
                Toggle(model.l("Частотные полосы","Frequency bands"),isOn:$deck.analyze).disabled(!deck.showLevels)
                if deck.cueCount>0 {
                    Divider()
                    Button(model.l("Снять подписи","Remove captions")){deck.removeCues()}
                }
            } label:{Label(model.l("Вид","Display"),systemImage:"waveform")}.fixedSize()
        }
        if !deck.queue.isEmpty {
            ForEach(deck.queue){track in
                HStack(spacing:14){
                    Button {deck.select(track.id)} label:{
                        HStack(spacing:12){
                            Image(systemName:track.id==deck.selected ? "headphones":"music.note").frame(width:22)
                                .foregroundStyle(track.id==deck.selected ? model.skin.accent:model.skin.muted)
                            Text(track.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    FlatIcon(symbol:"text.insert",label:model.l("Следующей","Play next")){deck.playNext(track.id)}
                        .disabled(track.id==deck.selected)
                    FlatIcon(symbol:"arrow.up",label:model.l("Выше в очереди","Move up")) {deck.moveEarlier(track.id)}.disabled(track.id==deck.queue.first?.id)
                    FlatIcon(symbol:"arrow.down",label:model.l("Ниже в очереди","Move down")) {deck.moveLater(track.id)}.disabled(track.id==deck.queue.last?.id)
                    FlatIcon(symbol:"xmark",label:model.l("Из очереди","Remove")){deck.remove(track.id)}
                }.draggable(track.id.uuidString)
                    .dropDestination(for:String.self) {values,_ in
                        guard values.count==1,let value=values.first,value.utf8.count==36,let id=UUID(uuidString:value) else {return false}
                        return deck.move(id,before:track.id)
                    } isTargeted:{over in
                        if over {dropping=track.id} else if dropping==track.id {dropping=nil}
                    }
                    .overlay(alignment:.top){if dropping==track.id {model.skin.accent.frame(height:2)}}
                Color.line.frame(height:1)
            }
        }
        ToolHint(value:model.l("Локальные WAV, AIFF, M4A и MP3 до 512 МиБ. Можно прикрепить свои подписи SRT, VTT или LRC к каждой дорожке. Уровень измеряется только у этого плеера. При смене сеанса воспроизведение остановится.",
            "Local WAV, AIFF, M4A and MP3 up to 512 MiB. Attach your own SRT, VTT or LRC to each track. Only this player is metered. Switching sessions pauses playback."))
    }
}
struct PlaybackMeter:View {
    @Environment(\.studioSkin) private var interfaceSkin
    let deck:ListeningDesk
    let tint:Color
    var compact=false
    var body:some View {
        let frequencies=deck.analyze && !deck.bands.isEmpty
        let values=frequencies ? deck.bands:deck.peaks
        let slots=compact ? 8:(frequencies ? AudioBands.centers.count:28)
        Canvas {g,size in
            let cell=size.width/CGFloat(slots)
            for i in 0..<slots {
                let idx=compact && frequencies ? i*values.count/slots:values.count+i-slots
                let h=values.indices.contains(idx) ? max(2,values[idx]*size.height):2
                let rect=CGRect(x:CGFloat(i)*cell+cell*0.15,y:(size.height-h)/2,width:cell*0.7,height:h)
                g.fill(Path(roundedRect:rect,cornerRadius:min(1.7,cell*0.32)),with:.color(values.indices.contains(idx) ? tint:interfaceSkin.muted.opacity(0.45)))
            }
        }.accessibilityHidden(true)
    }
}

private struct PlayerAdjustments:View {
    let model:EdgeModel
    let deck:ListeningDesk
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var loopTitle:String {
        if deck.segment.active {return "A — B"}
        if deck.segment.start != nil {return l("Точка B","Set B")}
        return l("Точка A","Set A")
    }
    var body:some View {
        VStack(spacing:11) {
            Divider()
            HStack(spacing:12) {
                Image(systemName:deck.level==0 ? "speaker.slash":"speaker.wave.2")
                    .foregroundStyle(model.skin.muted)
                Slider(value:Binding(get:{deck.level},set:{deck.volume($0)}),in:0...1)
                    .frame(minWidth:62,maxWidth:165).accessibilityLabel(l("Громкость плеера","Player volume"))
                Text("\(Int((deck.level*100).rounded()))%").font(.figures(12)).frame(width:39)
                Spacer(minLength:0)
                Menu(String(format:"%.3g×",deck.rate)) {
                    ForEach([Float(0.5),0.75,1,1.25,1.5,1.75,2],id:\.self){rate in
                        Button(String(format:"%.3g×",rate)){deck.speed(rate)}
                    }
                }.accessibilityLabel(l("Скорость","Speed")).fixedSize()
                Button(loopTitle){deck.mark()}.buttonStyle(EdgeButton(tint:deck.segment.start != nil ? model.skin.accent:nil))
                    .disabled(deck.duration<=0)
                Menu {
                    Button(l("Без таймера","No timer")){deck.timeLimit(0)}
                    Divider()
                    ForEach([5,10,15,30,45,60],id:\.self){m in
                        Button("\(m) "+l("мин","min")){deck.timeLimit(m)}
                    }
                } label:{
                    HStack {Image(systemName:"moon.zzz");if deck.remaining>0 {Text(SessionTimer.format(deck.remaining))}}
                }.fixedSize().accessibilityLabel(l("Таймер остановки","Sleep timer"))
                    .disabled(deck.current==nil)
            }.font(.planet(12.5))
            if let a=deck.segment.start {
                HStack {
                    Text("A  "+StudioFile.timeString(a)+"   B  "+(deck.segment.stop.map(StudioFile.timeString) ?? "—"))
                        .font(.figures(12))
                    Spacer()
                    Button(l("Снять петлю","Clear loop")){deck.stopLoop()}.buttonStyle(EdgeButton())
                }
            }
        }.tint(model.skin.accent)
    }
}

private struct CueList:View {
    let model:EdgeModel
    let deck:ListeningDesk
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(model.l("Сдвиг подписей","Caption delay")).font(.planet(13,680))
                Spacer()
                Button("−"){deck.shift(deck.offset-0.1)}.accessibilityLabel(model.l("Раньше","Earlier"))
                Text(String(format:"%+.1f",deck.offset)+" s").font(.figures(13,600)).frame(width:70)
                Button("+"){deck.shift(deck.offset+0.1)}.accessibilityLabel(model.l("Позже","Later"))
                Button(model.l("Сброс","Reset")){deck.shift(0)}
            }
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:4) {
                    let cues=deck.current?.cues ?? []
                    ForEach(cues.indices,id:\.self){i in
                        let cue=cues[i]
                        Button {deck.stopLoop();deck.seek(max(0,cue.at+deck.offset))} label:{
                            HStack(alignment:.top,spacing:14) {
                                Text(StudioFile.timeString(max(0,cue.at+deck.offset))).font(.figures(11.5))
                                    .foregroundStyle(model.skin.muted)
                                Text(cue.text).font(.planet(13)).multilineTextAlignment(.leading)
                                Spacer()
                            }.padding(7).background(cue.text==deck.cue ? model.skin.highlight:.clear,in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain).disabled(deck.duration==0)
                    }
                }
            }
        }.padding(15).frame(width:418,height:349).background(model.skin.background).preferredColorScheme(.dark)
    }
}
