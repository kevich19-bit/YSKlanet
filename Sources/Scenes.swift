import SwiftUI

extension Starter {
    var sample: Preferences {
        var p = Preferences()
        apply(to:&p)
        return p
    }
    var icon: String {
        switch self {
        case .office: "briefcase.fill"
        case .rise: "snowflake"
        case .keynote: "scope"
        case .neon: "waveform"
        case .quiet: "water.waves"
        case .bloom: "camera.macro"
        }
    }
}

struct ScenesPage: View {
    @Bindable var model: EdgeModel
    @State private var replacing: Int?
    @State private var removing: Int?
    @State private var renaming: Int?
    @State private var name = ""

    private func detail(_ s: Starter) -> String {
        switch s {
        case .office: model.l("Титан и графит · без частиц","Titanium and graphite · no particles")
        case .rise: model.l("Снежинки вверх · иней","Rising flakes · frost")
        case .keynote: model.l("Лазер · кольцо и клики","Laser · ring and click pulses")
        case .neon: model.l("Живой свет · призма","Living light · prism")
        case .quiet: model.l("Волны · пузыри за окнами","Waves · bubbles behind windows")
        case .bloom: model.l("Шёлк и ветер с лепестками","Silk and windblown petals")
        }
    }

    var body: some View {
        HStack {
            SectionLabel(text:model.l("Готовые сочетания","Ready-made looks"))
            Spacer()
            Button {model.showProfiles()} label:{
                Label(model.l("Автопрофили","App profiles"),systemImage:"app.badge")
            }.buttonStyle(EdgeButton())
            if model.undoScene != nil {
                Button { model.undoLook() } label: {
                    Label(model.l("Вернуть прежний вид","Undo last look"),systemImage:"arrow.uturn.backward")
                }.buttonStyle(EdgeButton())
            }
        }
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:3),spacing:12) {
            ForEach(Starter.allCases,id:\.self) { starter in
                let p = starter.sample
                Button { model.applyStarter(starter) } label: {
                    VStack(alignment:.leading,spacing:4) {
                        HStack {
                            Image(systemName:starter.icon).font(.system(size:16,weight:.semibold))
                                .foregroundStyle(p.tint(p.selected))
                                .frame(width:31,height:31).background(.black.opacity(0.7),in:Circle())
                            Spacer()
                            Image(systemName:"arrow.up.right").font(.system(size:12,weight:.semibold))
                                .frame(width:25,height:25).background(.black.opacity(0.5),in:Circle())
                        }
                        Spacer()
                        Text(model.label(starter)).font(.planet(17,675))
                        Text(detail(starter)).font(.planet(12,600))
                            .foregroundStyle(.white.opacity(0.87)).lineLimit(1).minimumScaleFactor(0.76)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading).padding(14).frame(height:139)
                    .background {
                        SceneArt(theme:p.selected,design:p.design)
                        LinearGradient(colors:[.clear,.black.opacity(0.87)], startPoint:.top, endPoint:.bottom)
                    }
                    .clipShape(RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Color.line))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        Hint(text:model.l("Сцена сразу включает фон и островок. «Презентация» подсвечивает клики и встряхивание мыши. Выбор можно отменить.",
                          "Presets enable the background and island. Presentation highlights clicks and pointer shakes. You can undo the selection."))
        SectionLabel(text:model.l("Мои сцены","My scenes"))
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10) {
            ForEach(0..<SavedLook.count,id:\.self) { slot in
                slotView(slot)
            }
        }
        .alert(model.l("Заменить сохранённую сцену?","Replace this saved scene?"),isPresented:Binding(
            get:{ replacing != nil },set:{ if !$0 { replacing = nil } }),presenting:replacing) { slot in
                Button(model.l("Отмена","Cancel"),role:.cancel){}
                Button(model.l("Заменить","Replace"),role:.destructive) { model.saveLook(slot) }
            }
        .alert(model.l("Название сцены","Scene name"),isPresented:Binding(
            get:{ renaming != nil },set:{ if !$0 { renaming = nil } }),presenting:renaming) { slot in
                TextField(model.l("До 24 символов","Up to 24 characters"),text:$name)
                Button(model.l("Отмена","Cancel"),role:.cancel){}
                Button(model.l("Сохранить","Save")) { model.rename(slot,as:name) }
            } message: { _ in Text(model.l("Буквы и цифры. Пустое поле вернёт название темы.",
                                     "Use letters and digits. Clear the field to use the theme name.")) }
        .alert(model.l("Удалить сохранённую сцену?","Delete this saved scene?"),isPresented:Binding(
            get:{ removing != nil },set:{ if !$0 { removing = nil } }),presenting:removing) { slot in
                Button(model.l("Отмена","Cancel"),role:.cancel){}
                Button(model.l("Удалить","Delete"),role:.destructive) { model.saveLook(slot,remove:true) }
            }
        Hint(icon:"internaldrive",text:model.l("Сохраните текущие цвета, фон, частицы, курсор и стиль островка в одну из шести ячеек. При загрузке сцены тема закрепляется. Таймер, экран и жесты сохраняют свои настройки.",
                                                "Store your colors, wallpaper, particles, pointer and island style in six slots. Recalling a scene locks the theme. Timer, display and gesture settings stay as they are."))
    }

    @ViewBuilder private func slotView(_ slot:Int) -> some View {
        let number = String(format:"%02d",slot+1)
        if let item = model.looks[slot] {
            HStack(spacing:5) {
                Button { model.recall(slot) } label: {
                    HStack(spacing:10) {
                        SceneArt(theme:item.theme,design:item.design)
                            .frame(width:40,height:43).clipShape(RoundedRectangle(cornerRadius:9))
                        VStack(alignment:.leading,spacing:3) {
                            Text(number).font(.caption.monospacedDigit()).foregroundStyle(model.skin.muted)
                            Text(item.title ?? model.name(item.theme)).font(.planet(13,675))
                                .lineLimit(1).minimumScaleFactor(0.68)
                        }
                        Spacer(minLength:0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(model.l("Применить","Apply"))
                Menu {
                    Button(model.l("Переименовать…","Rename…")) {
                        name = item.title ?? ""
                        renaming = slot
                    }
                    Button(model.l("Заменить текущей","Replace with current")) { replacing = slot }
                    Button(model.l("Удалить","Delete"),role:.destructive) { removing = slot }
                } label: { Image(systemName:"ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:28)
                    .accessibilityLabel(model.l("Управление сценой ","Manage scene ") + number)
            }.padding(.horizontal,12).frame(height:69)
                .background(model.skin.surface,in:RoundedRectangle(cornerRadius:13))
        } else {
            Button { model.saveLook(slot) } label: {
                HStack(spacing:8) {
                    Image(systemName:"plus.circle").foregroundStyle(model.tone)
                    Text(model.l("Сохранить","Save look") + "  " + number).font(.planet(13,600))
                }.frame(maxWidth:.infinity).frame(height:69)
                    .background(model.skin.surface,in:RoundedRectangle(cornerRadius:13))
                    .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(model.skin.muted.opacity(0.3),
                              style:StrokeStyle(lineWidth:1,dash:[4,4])))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

extension Wind {
    var icon: String {
        switch self {
        case .down: "arrow.down"
        case .up: "arrow.up"
        case .left: "arrow.left"
        case .right: "arrow.right"
        case .out: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left"
        case .cursor: "cursorarrow.rays"
        }
    }
}

struct ParticlesPage: View {
    @Bindable var model: EdgeModel
    var body: some View {
        let d = model.prefs.design
        ZStack(alignment:.bottomLeading) {
            LiveBackdrop(model:model,preview:true)
            LinearGradient(colors:[.black.opacity(0.8),.clear],startPoint:.bottom,endPoint:.center)
            WeatherStage(model:model)
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:4) {
                    Label(model.label(d.wind),systemImage:d.wind.icon)
                        .font(.planet(12,675)).foregroundStyle(model.tone)
                    Text(model.label(d.particle.actual(model.theme))).font(.planet(28,725))
                }.shadow(radius:6)
                Spacer()
                Button { model.risingSnow() } label: {
                    Label(model.l("Снег вверх","Rising snow"),systemImage:"snowflake")
                }.buttonStyle(EdgeButton(tint:model.tone,large:true))
            }.padding(21)
        }.frame(height:191).clipShape(RoundedRectangle(cornerRadius:18))
            .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(Color.line))
        if !model.motion { MotionNote(model:model) }
        Block {
            CheckRow(icon:"sparkles",title:model.l("Показывать частицы","Show particles"),
                     detail:model.l("Можно включать отдельно от фона.","Works independently of the background."),
                     value:$model.prefs.weather)
            Rule()
            ChoiceRow(model:model,icon:"snowflake",title:model.l("Вид частиц","Particle style"),
                      value:$model.prefs.design.particle)
            Rule()
            SettingRow(icon:"wind",title:model.l("Направление","Direction"),detail:model.label(d.wind)) {
                HStack(spacing:9) {
                    ForEach(Wind.allCases,id:\.self) { wind in
                        IconControl(symbol:wind.icon,label:model.label(wind),tint:d.wind == wind ? model.tone : nil,size:32) {
                            model.prefs.design.wind = wind
                        }
                    }
                }
            }
            Rule()
            ChoiceRow(model:model,icon:"square.3.layers.3d",title:model.l("Расположение","Layer"),
                      value:$model.prefs.design.plane)
        }
        Block {
            ValueRow(icon:"square.grid.3x3",title:model.l("Плотность","Density"),value:$model.prefs.density)
            Rule()
            ValueRow(icon:"arrow.up.left.and.arrow.down.right",title:model.l("Размер","Size"),
                     value:$model.prefs.design.size)
            Rule()
            ValueRow(icon:"speedometer",title:model.l("Скорость","Speed"),value:$model.prefs.design.speed)
            Rule()
            ValueRow(icon:"circle.lefthalf.filled",title:model.l("Непрозрачность","Opacity"),
                     value:$model.prefs.design.opacity)
            if d.wind != .out && d.wind != .cursor {
                Rule()
                ValueRow(icon:"wind",title:model.l("Боковой ветер","Crosswind"),value:$model.prefs.design.drift,range:-1...1)
            }
            Rule()
            CheckRow(icon:"paintbrush",title:model.l("Окрашивать в цвет акцента","Use accent color"),
                     value:$model.prefs.design.colorParticles)
            if d.colorParticles {
                Rule()
                AccentRow(model:model)
            }
        }
        Hint(icon:"cursorarrow",text:model.l("Частицы пропускают клики. Чтобы оставить только анимацию за окнами, выберите «На рабочем столе».",
                                            "Particles let clicks through. Choose Behind windows to keep motion on the desktop only."))
    }
}
