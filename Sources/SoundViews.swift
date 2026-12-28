import SwiftUI

struct AudioTool:View {
    let model:EdgeModel
    var audio:SoundDesk {model.work.audio}
    @State private var changing:AudioRoute?
    var body:some View {
        @Bindable var audio=audio
        HStack(spacing:12) {
            ToolHeading(name:model.l("Выход звука","Sound output"),hint:model.l("Изменения действуют на весь Mac.","Changes affect this Mac’s default output."))
            Spacer()
            if let t=audio.previous,audio.routes.outputs.contains(where:{$0.token==t && $0.id != audio.routes.output}) {
                Button {audio.undo()} label:{Label(model.l("Вернуть","Restore"),systemImage:"arrow.uturn.backward")}.buttonStyle(EdgeButton())
            }
            if audio.pending {ProgressView().controlSize(.small)}
            else {FlatIcon(symbol:"arrow.clockwise",label:model.l("Обновить","Refresh")){audio.refresh()}}
        }
        if audio.failed {ToolHint(value:model.l("Устройство не подтвердило изменение. Проверьте подключение и настройки macOS.","No confirmation from the device. Check the connection and macOS settings."),warning:true)}
        if audio.routes.outputs.isEmpty {
            ToolHint(value:model.l("Нет доступных выходов. Подключите устройство и нажмите обновление.","No available outputs. Connect a device and refresh."))
        } else {
            VStack(spacing:0) {
                ForEach(audio.routes.outputs) {device in
                    route(device)
                    if device.id != audio.routes.outputs.last?.id {Rule()}
                }
                if let current=audio.routes.playing,current.gain != nil || current.outputMuted != nil {
                    Rule()
                    SystemGain(model:model,item:current,audio:audio).id(current.id)
                }
            }.background(model.skin.surface,in:RoundedRectangle(cornerRadius:11)).disabled(audio.pending)
        }
        if !audio.routes.inputs.isEmpty {InputSelector(model:model)}
        if let mic=audio.routes.mic {
            ToolEntry(symbol:mic.inputMuted == true ? "mic.slash":"mic",title:mic.name,
                      subtitle:mic.inputMuted == nil ? model.l("Отключение недоступно для этого входа","Mute is unavailable for this input"):
                            model.l("Системный микрофон. Запись звука не ведётся.","Default microphone. No recording.")) {
                if let muted=mic.inputMuted {
                    Button(muted ? model.l("Включить…","Unmute…"):model.l("Отключить","Mute")){
                        if muted {changing=mic} else {audio.quietInput(expected:mic)}
                    }.buttonStyle(EdgeButton()).disabled(audio.pending)
                }
            }.background(model.skin.surface.opacity(0.7),in:RoundedRectangle(cornerRadius:10))
                .alert(model.l("Включить системный микрофон?","Unmute system microphone?"),
                       isPresented:Binding(get:{changing != nil},set:{if !$0 {changing=nil}}),presenting:changing) { route in
                    Button(model.l("Отмена","Cancel"),role:.cancel){}
                    Button(model.l("Включить","Unmute")) {audio.apply(.inputMute(false),to:route)}
                } message: {route in Text(route.name+" · "+model.l("В других приложениях снова может быть слышен звук.","Audio may be heard in other apps.")) }
        }
        SessionShortcut(model:model,key:model.work.inputKey,unsupported:audio.routes.mic?.inputMuted==nil)
        ToolEntry(symbol:"slider.vertical.3",title:model.l("Микшер приложений","App mixer"),
                  subtitle:model.l("YSKlanet Windows → Микшер. До трёх программ, macOS 14.2 и новее.","YSKlanet Windows → App mixer. Up to three apps on macOS 14.2 or newer.")) {
            Button(model.l("Открыть Windows","Open Windows")){model.openArrangement()}.buttonStyle(EdgeButton())
        }.background(model.skin.surface,in:RoundedRectangle(cornerRadius:11))
        if model.work.launchError {ToolHint(value:model.l("Не удалось подтвердить подпись YSKlanet Windows. Проверьте комплект установки.","Couldn’t open the verified YSKlanet Windows companion. Check the installed pair."),warning:true)}
        ToolHeading(name:model.l("Порядок подключения","Output priority"),
                    hint:model.l("Отметьте звёздочкой до восьми выходов. Список действует до выхода из YSKlanet.",
                                 "Star up to eight outputs. This order lasts until YSKlanet quits."))
        if !audio.priorities.isEmpty {
            Block {
                ForEach(Array(audio.priorities.enumerated()),id:\.element){ i,token in
                    let found=audio.routes.outputs.contains(where:{$0.token==token})
                    ToolEntry(symbol:"\(i+1).circle",title:audio.priorityNames[token] ?? "—",
                              subtitle:found ? nil:model.l("Отключено","Disconnected"),tint:model.skin.accent){
                        FlatIcon(symbol:"arrow.up",label:model.l("Выше","Move up")){audio.promote(token)}.disabled(i==0)
                        FlatIcon(symbol:"xmark",label:model.l("Убрать","Remove")){audio.remove(key:token)}
                    }
                    Rule()
                }
                SettingRow(icon:"headphones",title:model.l("Переключать при подключении","Switch on connect"),
                    detail:model.l("Сработает, только если подключился первый доступный выход из списка.","Triggers when the newly connected device has the highest available priority.")) {
                    Toggle("",isOn:$audio.onConnect).labelsHidden().toggleStyle(.switch).accessibilityLabel(model.l("Автовыбор","Auto switch"))
                }
                Rule()
                SettingRow(icon:"speaker.wave.2",title:model.l("При отключении","On disconnect"),
                           detail:model.l("Если пропал избранный выход, выбрать следующий доступный. Звук может перейти на динамики.",
                                          "If the active favorite goes away, use the next available one. Audio may switch to speakers.")) {
                    Toggle("",isOn:$audio.onLoss).labelsHidden().toggleStyle(.switch).accessibilityLabel(model.l("Запасной выход","Fallback output"))
                }
            }
            HStack {
                Button(model.l("Выбрать первый доступный","Use first available")){audio.preferred()}
                    .buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(audio.routes.firstChoice(audio.priorities)==nil || audio.pending)
                Button(model.l("Сбросить список","Clear list")){audio.clearPreferences()}.buttonStyle(EdgeButton())
            }
        }
        ToolHint(value:model.l("В плеерах с собственным выбором устройства звук может остаться на прежнем выходе. Кнопка микрофона не меняет разрешения приложений.",
                               "Players with their own routing may use a different output. Muting does not change microphone permissions."))
    }
    private func route(_ d:AudioRoute)->some View {
        let active=audio.routes.output==d.id
        let fav=audio.priorities.contains(d.token)
        return HStack(spacing:15){
            Button{audio.apply(.select,to:d)} label:{
                HStack(spacing:13) {
                    Image(systemName:d.symbol).font(.system(size:18)).frame(width:25).foregroundStyle(active ? model.skin.accent:model.skin.muted)
                    Text(d.name).font(.planet(14,600)).lineLimit(1)
                    Spacer()
                    if active {Text(model.l("Используется","In use")).foregroundStyle(model.skin.muted).font(.callout)}
                    Image(systemName:active ? "checkmark.circle.fill":"circle").font(.system(size:18))
                        .foregroundStyle(active ? model.skin.accent:model.skin.muted)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
            FlatIcon(symbol:fav ? "star.fill":"star",label:fav ? model.l("Убрать из приоритета","Remove priority"):model.l("Добавить в приоритет","Add priority"),
                     color:fav ? model.skin.accent:model.skin.muted){audio.prefer(d)}.disabled(!fav && audio.priorities.count>=8)
        }.padding(.horizontal,15).frame(height:57)
    }
}

private struct SystemGain:View {
    let model:EdgeModel
    let item:AudioRoute
    let audio:SoundDesk
    @State private var interim:Float?
    var body:some View {
        HStack(spacing:14) {
            if let muted=item.outputMuted {
                FlatIcon(symbol:muted ? "speaker.slash.fill":"speaker.wave.2.fill",
                         label:muted ? model.l("Включить звук","Unmute"):model.l("Выключить звук","Mute")){
                    audio.apply(.outputMute(!muted),to:item)
                }
            }
            if let value=item.gain {
                Slider(value:Binding(get:{interim ?? value},set:{interim=$0}),in:0...1,onEditingChanged:{editing in
                    if !editing,let pending=interim {audio.apply(.gain(pending),to:item);interim=nil}
                }).accessibilityLabel(model.l("Громкость Mac","Mac volume"))
                Text("\(Int(((interim ?? value)*100).rounded()))%").monospacedDigit().frame(width:46)
            } else {
                Text(model.l("Громкость регулируется на самом устройстве","Use the device volume controls")).foregroundStyle(model.skin.muted)
                Spacer()
            }
        }.padding(.horizontal,15).frame(height:48)
    }
}

struct AccessoryTool:View {
    let model:EdgeModel
    var devices:PeripheralDesk {model.work.devices}
    var body:some View {
        @Bindable var devices=devices
        HStack {
            ToolHeading(name:model.l("Подключено к Mac","Connected to Mac"))
            Spacer()
            FlatIcon(symbol:"arrow.clockwise",label:model.l("Обновить","Refresh")){model.work.tick(model,force:true)}
        }
        Block {
            if devices.list.isEmpty {
                ToolEntry(symbol:"cable.connector",title:model.l("Нет доступных аксессуаров","No reported accessories"),
                          subtitle:model.l("Подключите монитор, USB или наушники.","Connect a monitor, USB device or headset.")) {EmptyView()}
            }
            ForEach(devices.list) { d in
                ToolEntry(symbol:d.icon,title:d.name,subtitle:label(d),tint:d.low ? model.skin.accent:.ice){
                    if let p=d.percent {
                        HStack(spacing:12){
                            ProgressView(value:Double(p),total:100).progressViewStyle(.linear)
                                .tint(d.low ? model.skin.accent:.ice).frame(width:90)
                            Text("\(p)%").monospacedDigit().frame(width:44,alignment:.trailing)
                        }
                    } else {Text("—").foregroundStyle(model.skin.muted)}
                }
                Rule()
            }
            SettingRow(icon:"bell",title:model.l("Показывать на островке","Show on island"),
                  detail:model.l("Подключение, отключение и падение заряда до 15%. До выхода.","Connection, disconnection and crossing 15% battery. This session.")) {
                Toggle("",isOn:$devices.alerts).labelsHidden().toggleStyle(.switch)
                    .accessibilityLabel(model.l("Уведомления об устройствах","Device alerts"))
            }
        }
        ToolHint(value:model.l("Прочерк означает, что macOS не сообщила заряд. Доступность зависит от модели и способа подключения.",
                               "A dash means no reported charge. Availability varies by device and connection."))
        ShadeRow(model:model)
        ToolHeading(name:model.l("Нагрузка","Activity"))
        if model.prefs.metrics {AdditionalMeters(model:model)}
        else {
            Button(model.l("Включить показатели Mac","Enable Mac stats")){model.prefs.metrics=true;model.work.tick(model,force:true)}.buttonStyle(EdgeButton())
        }
        ToolHint(value:model.l("Сеть учитывает изменение счётчиков активных интерфейсов en. Содержимое и адреса пакетов не читаются. Загрузка GPU доступна не на всех Mac.",
                               "Network uses deltas from active en interfaces. Packet contents and addresses are not read. GPU load is available on some Macs."))
    }
    private func label(_ d:Accessory)->String {
        switch d.kind {
        case .audio:model.l("Аудиовыход","Audio output")
        case .display:d.detail
        case .powered:model.l("Питание аксессуара","Accessory power")
        case .usb:"USB"
        }
    }
}

struct AdditionalMeters:View {
    let model:EdgeModel
    var dev:PeripheralDesk {model.work.devices}
    func rate(_ i:Int)->String {
        guard dev.traffic.indices.contains(i) else {return "—"}
        return StudioFile.byteString(Int64(min(1e15,dev.traffic[i])))+model.l("/с","/s")
    }
    var body:some View {
        HStack(spacing:14) {
            chart(name:dev.gpuName.isEmpty ? "GPU":dev.gpuName, value:MeterReading.percent(dev.gpu),
                  series:dev.trajectory,ceiling:100,tint:model.skin.accent)
            chart(name:model.l("Сеть","Network"),value:"↓ "+rate(0)+"    ↑ "+rate(1),
                  series:dev.peaks,ceiling:max(1,dev.peaks.max() ?? 1),tint:.ice)
        }
    }
    private func chart(name:String,value:String,series:[Double],ceiling:Double,tint:Color)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text(name).font(.planet(13,500)).foregroundStyle(model.skin.muted).lineLimit(1)
            Text(value).font(.figures(18,600)).monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
            Canvas {context,size in
                var path=Path()
                for (i,p) in series.enumerated() {
                    let x=CGFloat(45-series.count+i)/44*size.width,y=size.height*(1-min(1,max(0,p/ceiling)))
                    if i==0 {path.move(to:CGPoint(x:x,y:y))}
                    else {path.addLine(to:CGPoint(x:x,y:y))}
                }
                context.stroke(path,with:.color(tint),lineWidth:1.75)
            }.frame(height:56).background(alignment:.bottom){Color.line.frame(height:1)}
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(model.skin.surface,in:RoundedRectangle(cornerRadius:11))
    }
}

private struct InputSelector:View {
    struct Choice:Identifiable {
        let id=UUID()
        let current:UInt32
        let target:AudioRoute
    }
    let model:EdgeModel
    private var audio:SoundDesk {model.work.audio}
    @State private var choice:Choice?
    private func ask(_ input:AudioRoute) {choice=Choice(current:audio.routes.input,target:input)}
    var body:some View {
        HStack(spacing:12) {
            ToolHeading(name:model.l("Вход звука","Sound input"),
                        hint:model.l("Системный микрофон для программ, использующих вход по умолчанию.",
                                     "System microphone for apps following your default input."))
            Spacer()
            if let key=audio.previousInput,
               let previous=audio.routes.inputs.first(where:{$0.token==key && $0.id != audio.routes.input}) {
                Button(model.l("Вернуть…","Restore…")){ask(previous)}.buttonStyle(EdgeButton())
            }
            if audio.routes.inputs.count>1 {
                Menu(model.l("Сменить…","Change…")) {
                    ForEach(audio.routes.inputs) {item in
                        Button(item.name){ask(item)}.disabled(item.id==audio.routes.input)
                    }
                }.fixedSize()
            }
        }.disabled(audio.pending)
            .alert(model.l("Сменить системный микрофон?","Change the default microphone?"),
                   isPresented:Binding(get:{choice != nil},set:{if !$0 {choice=nil}}),presenting:choice) {item in
                Button(model.l("Отмена","Cancel"),role:.cancel){}
                Button(model.l("Сменить","Change")){audio.apply(.selectInput(previousID:item.current),to:item.target)}
            } message: {item in
                Text(item.target.name+"\n\n"+model.l("К этому входу могут сразу подключиться открытые программы. Новый микрофон может передавать звук, даже если предыдущий был выключен.",
                                                    "Running apps may start using this input immediately. The new microphone may be live even if the previous one was muted."))
            }
    }
}
