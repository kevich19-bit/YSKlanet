import SwiftUI

extension Compact {
    @ViewBuilder var health:some View {
        let d=model.work.devices
        heading(tab.name(model.ru))
        if model.prefs.metrics {
            group {
                metric("CPU",value:model.meter.cpu,history:model.history.compactMap(\.cpu),tint:skin.accent)
                separator()
                metric("GPU",value:d.gpu,history:d.trajectory,tint:Color(hex:0x74D9F0))
                separator()
                metric(l("Память","Memory"),value:model.meter.memory,history:model.history.compactMap(\.memory),tint:Color(hex:0x9FE6B5))
            }
            group {
                measure("thermometer.medium",l("Нагрев","Thermal"),model.heatLabel)
                separator(42)
                measure("battery.75percent",model.powerDescription,model.meter.batteryText)
                separator(42)
                measure("internaldrive",l("Свободно","Free storage"),model.meter.freeGB.map{String(format:"%.1f",$0)+" GB"} ?? "—")
                separator(42)
                measure("network",l("Сеть","Network"),d.traffic.count==2 ? "↓ "+speed(d.traffic[0])+"   ↑ "+speed(d.traffic[1]):"—")
            }
        } else {
            hint(l("Измерения отключены. Нагрузка и скорость сети появятся после второго замера.",
                   "Monitoring is off. Load and network rates appear after the second sample."))
            Button(l("Включить мониторинг","Enable monitoring")){model.prefs.metrics=true}.buttonStyle(EdgeButton())
        }
        links([.monitor,.devices])
    }
    private func speed(_ value:Double)->String {
        guard value.isFinite,value>=0 else {return "—"}
        return StudioFile.byteString(Int64(min(value,1e16)))+l("/с","/s")
    }
    private func measure(_ icon:String,_ title:String,_ value:String)->some View {
        HStack(spacing:9) {
            Image(systemName:icon).font(.system(size:14)).frame(width:20).foregroundStyle(skin.muted)
            Text(title).font(.planet(12.5,550)).lineLimit(2)
            Spacer(minLength:2)
            Text(value).font(.figures(12,575)).lineLimit(1).minimumScaleFactor(0.82)
        }.padding(.horizontal,12).frame(minHeight:37)
    }
    private func metric(_ title:String,value:Double?,history:[Double],tint:Color)->some View {
        HStack(spacing:10) {
            Text(title).font(.planet(13,650)).frame(width:60,alignment:.leading)
            Canvas {context,size in
                for level in [0.0,0.5,1.0] {
                    let y=2+level*(size.height-4)
                    var line=Path()
                    line.move(to:CGPoint(x:0,y:y));line.addLine(to:CGPoint(x:size.width,y:y))
                    context.stroke(line,with:.color(.white.opacity(0.13)),style:StrokeStyle(lineWidth:0.6,dash:[3,3]))
                }
                let data=Array(history.filter{$0.isFinite}.suffix(45))
                guard !data.isEmpty,value != nil else {return}
                var path=Path()
                let step=size.width/44.0
                let base=45-data.count
                var last=CGPoint.zero
                for (i,n) in data.enumerated() {
                    let point=CGPoint(x:Double(i+base)*step,y:2+(1-min(100,max(0,n))/100)*(size.height-4))
                    if i==0 {path.move(to:point)} else {path.addLine(to:point)}
                    last=point
                }
                context.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:1.55,lineJoin:.round))
                context.fill(Path(ellipseIn:CGRect(x:last.x-2.5,y:last.y-2.5,width:5,height:5)),with:.color(tint))
                path.addLine(to:CGPoint(x:last.x,y:size.height))
                path.addLine(to:CGPoint(x:Double(base)*step,y:size.height))
                path.closeSubpath()
                context.fill(path,with:.linearGradient(Gradient(colors:[tint.opacity(0.35),.clear]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
            }.frame(height:36).accessibilityHidden(true)
            Text(MeterReading.percent(value)).font(.figures(13,625)).foregroundStyle(tint).frame(width:48,alignment:.trailing)
        }.frame(height:55).padding(.horizontal,13).accessibilityElement(children:.combine)
    }
    @ViewBuilder var sound:some View {
        let music=model.work.music
        let device=model.work.audio
        heading(l("Плеер","Player"),detail:concealed ? nil:String(music.queue.count))
        if !concealed,let track=music.current {
            group {
                VStack(spacing:10) {
                    Text(track.name).font(.planet(14,650)).lineLimit(1).truncationMode(.middle)
                    if let line=music.cue {Text(line).font(.planet(12.5)).foregroundStyle(skin.muted).lineLimit(2)}
                    if music.duration>0 {
                        ProgressView(value:min(1,max(0,music.position/music.duration))).tint(skin.accent)
                            .accessibilityLabel(l("Позиция","Playback"))
                    }
                    HStack(spacing:14) {
                        icon("backward.fill",l("Предыдущий","Previous")){music.step(-1)}.disabled(music.queue.count<2)
                        icon(music.playing ? "pause.fill":"play.fill",music.playing ? l("Пауза","Pause"):l("Слушать","Play"),active:true){music.toggle()}
                        icon("forward.fill",l("Следующий","Next")){music.step(1)}.disabled(music.queue.count<2)
                    }
                    HStack(spacing:8) {
                        Image(systemName:"speaker.wave.1").foregroundStyle(skin.muted)
                        Slider(value:Binding(get:{Double(music.level)},set:{music.volume(Float($0))}),in:0...1)
                            .controlSize(.small).accessibilityLabel(l("Громкость плеера","Player volume"))
                        Text("\(Int((music.level*100).rounded()))%").font(.figures(12)).frame(width:46,alignment:.trailing)
                    }
                    if music.failed {hint(l("Не удалось воспроизвести файл.","This file could not be played."))}
                }.padding(12)
            }
        } else {
            hint(concealed ? l("Имена файлов и устройств скрыты.","File and device names are hidden."):
                 l("Добавьте аудиофайл в плеер YSKlanet.","Add an audio file to the YSKlanet player."))
        }
        if !concealed,let mic=device.routes.mic {
            heading(l("Микрофон Mac","Default input"))
            group {
                HStack(spacing:9) {
                    Image(systemName:mic.inputMuted==true ? "mic.slash":"mic").frame(width:20).foregroundStyle(skin.muted)
                    Text(mic.name).font(.planet(13,600)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:4)
                    if device.pending {ProgressView().controlSize(.small)}
                    else if mic.inputMuted==false {
                        Button(l("Отключить","Mute")){device.quietInput(expected:mic)}.buttonStyle(EdgeButton())
                    } else {
                        Text(mic.inputMuted==true ? l("Выключен","Muted"):l("Недоступно","Unavailable")).font(.planet(12.5)).foregroundStyle(skin.muted)
                    }
                }.padding(.horizontal,13).frame(height:43)
            }
        }
        if !concealed && !device.routes.outputs.isEmpty {
            heading(l("Выход звука на Mac","Mac sound output"))
            group {
                ForEach(device.routes.outputs) {route in
                    if route.id != device.routes.outputs.first?.id {separator(43)}
                    Button {device.apply(.select,to:route)} label:{
                        HStack(spacing:9) {
                            Image(systemName:route.symbol).foregroundStyle(skin.muted).frame(width:20)
                            Text(route.name).font(.planet(13,600)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if route.id==device.routes.output {Image(systemName:"checkmark").foregroundStyle(skin.accent)}
                        }.padding(.horizontal,13).frame(height:36).contentShape(Rectangle())
                    }.buttonStyle(QuickPress()).disabled(device.pending || route.id==device.routes.output)
                        .accessibilityAddTraits(route.id==device.routes.output ? .isSelected:[])
                }
            }
        }
        if device.failed && !concealed {hint(l("Изменение не подтверждено. Проверьте раздел «Звук».","Change not confirmed. Check Sound."))}
        links([.audio,.player,.arrange])
    }

    var visuals:some View {
        @Bindable var model=model
        return VStack(alignment:.leading,spacing:11) {
            heading(l("Интерфейс","Interface"))
            SkinSelector(model:model,small:true)
            heading(l("Рабочий стол","Desktop"))
            group {
                HStack(spacing:9) {
                    Image(systemName:"leaf").frame(width:20).foregroundStyle(skin.accent)
                    Text(l("Тихий режим","Quiet mode")).font(.planet(13,610))
                    Spacer(minLength:4)
                    QuietMenu(model:model)
                }.padding(.horizontal,13).frame(height:40)
            }
            if model.paused || !model.motion {
                hint(model.paused ? l("Эффекты на паузе.","Effects are paused."):l("Движение ограничено.","Motion is limited."))
            }
            group {
                quickSwitch("capsule","Dynamic Island",$model.prefs.island)
                separator(43)
                quickSwitch("photo",l("Фон YSKlanet","YSKlanet wallpaper"),$model.prefs.desktop)
                separator(43)
                quickSwitch("snowflake",l("Снег снизу вверх","Rising snow"),Binding(
                    get:{model.prefs.weather && model.prefs.design.particle == .snow && model.prefs.design.wind == .up},
                    set:{requested in if requested {model.risingSnow()} else {model.prefs.weather=false}}))
                separator(43)
                quickSwitch("scope",l("Подсветка курсора","Pointer spotlight"),$model.prefs.design.spotlight)
                separator(43)
                HStack(spacing:9) {
                    Image(systemName:"cursorarrow.rays").foregroundStyle(skin.accent).frame(width:20)
                    Text(l("След курсора","Pointer trail"))
                    Spacer()
                    Picker(l("След","Trail"),selection:$model.prefs.pointer) {
                        ForEach(Pointer.allCases,id:\.self){pointer in Text(model.pointerTitle(pointer)).tag(pointer)}
                    }.labelsHidden().frame(width:121)
                }.padding(.horizontal,12).frame(height:42)
            }
            if model.work.shade.end != nil {
                Button(l("Убрать затемнение","Clear dimmer")){model.work.shade.clear()}.buttonStyle(EdgeButton())
            }
            links([.style,.gestures,.display])
        }
    }
    private func quickSwitch(_ image:String,_ text:String,_ binding:Binding<Bool>)->some View {
        HStack(spacing:9) {
            Image(systemName:image).foregroundStyle(skin.accent).frame(width:20)
            Text(text)
            Spacer()
            Toggle("",isOn:binding).labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityLabel(text)
        }.padding(.horizontal,12).frame(height:41)
    }
}
