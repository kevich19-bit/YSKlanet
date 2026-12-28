import SwiftUI
import AppKit

struct RunningPicker:View {
    let desk:ConsoleModel
    let placeholder:String
    @Binding var selected:NSRunningApplication?
    var filter:(LocalApplication)->Bool={_ in true}
    var body:some View {
        let options=desk.apps.filter(filter)
        Picker(placeholder,selection:$selected) {
            Text(placeholder).tag(nil as NSRunningApplication?)
            if let selected,!options.contains(where:{$0.owner==selected}) {
                Text(desk.l("Уже закрыто","No longer open")).tag(Optional(selected))
            }
            ForEach(options) {app in
                Text(app.label+"  ·  \(app.id)").tag(Optional(app.owner))
            }
        }.labelsHidden().accessibilityLabel(placeholder)
    }
}

struct FrameTarget:View {
    @Bindable var desk:ConsoleModel
    var adding=false
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        DeskSection(title:l("Окно","Window")) {
            HStack(spacing:11) {
                if let icon=desk.chosen?.owner.icon {Image(nsImage:icon).resizable().frame(width:26,height:26)}
                Picker(l("Программа","App"),selection:$desk.chosen) {
                    Text(l("Выбрать приложение","Choose app")).tag(nil as LocalApplication?)
                    ForEach(desk.apps.filter{!$0.owner.isHidden}) {app in
                        Text(app.label+"  ·  \(app.id)").tag(Optional(app))
                    }
                }.labelsHidden().frame(maxWidth:.infinity,alignment:.leading).onChange(of:desk.chosen) {_,_ in desk.updateEntries()}
                Picker(l("Окно","Window"),selection:$desk.index) {
                    if desk.entries.isEmpty {Text(l("Нет окна","No window")).tag(0)}
                    ForEach(desk.entries) {item in
                        Text("\(item.id+1)   ·   \(Int(item.frame.width)) × \(Int(item.frame.height))").tag(item.id)
                    }
                }.labelsHidden().disabled(desk.entries.isEmpty).frame(maxWidth:178)
                if adding {
                    Button(l("Добавить","Add")) {
                        if let entry=desk.entry {desk.sets.add(entry)}
                    }.buttonStyle(DeskAction(main:true)).disabled(desk.sets.members.count>=6 || desk.entry==nil)
                } else {
                    Button {if let app=desk.chosen {desk.hover.overview(app.owner)}} label:{
                        Image(systemName:"square.grid.2x2")
                    }.buttonStyle(DeskAction()).disabled(desk.entry==nil).help(l("Обзор окон","Window overview"))
                }
            }.frame(maxWidth:.infinity).padding(.vertical,10)
            DeskDivider()
            HStack(spacing:12) {
                Picker(l("Экран","Display"),selection:$desk.displayID) {
                    if desk.screens.isEmpty {Text("—").tag(UInt32(0))}
                    ForEach(desk.screens,id:\.self) {s in Text(s.localizedName).tag(DisplayMap.id(s))}
                }
                Spacer()
                Picker(l("Отступ","Gap"),selection:$desk.gap) {
                    ForEach([0,8,16,24],id:\.self) {n in Text("\(n) pt").tag(n)}
                }.frame(maxWidth:146)
            }.padding(.vertical,14)
        }
    }
}

struct LayoutPanel:View {
    @Bindable var desk:ConsoleModel
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        FrameTarget(desk:desk)
        HStack {
            Picker(l("Варианты","Layouts"),selection:$desk.extended) {
                Text(l("Основные","Basic")).tag(false)
                Text(l("Сетки","Extra")).tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:244)
            Spacer()
            Button {desk.undo()} label:{Label(l("Отменить","Undo"),systemImage:"arrow.uturn.backward")}
                .buttonStyle(DeskAction()).disabled(!desk.canUndo).keyboardShortcut("z")
        }
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:5),spacing:8) {
            ForEach(Array(WindowLayout.allCases.dropFirst(desk.extended ? 15:0).prefix(15))) {mode in
                LayoutTile(layout:mode,ru:desk.ru,available:desk.trusted && desk.entry != nil && desk.screen != nil) {
                    desk.place(mode)
                }
            }
        }
        DeskFootnote(value:desk.message.isEmpty ?
            l("Выберите окно по номеру и размеру. Для синхронного размещения нескольких окон откройте «Наборы окон».",
              "Choose a window by number and size. Use Window sets to place multiple windows together.") : desk.message)
    }
}

private struct LayoutTile:View {
    let layout:WindowLayout
    let ru:Bool
    let available:Bool
    let action:()->Void
    @State private var hovering=false
    var body:some View {
        Button(action:action) {
            VStack(spacing:7) {
                GeometryReader { geo in
                    let f=layout.fraction
                    let w=geo.size.width, h=geo.size.height
                    RoundedRectangle(cornerRadius:4).stroke(.white.opacity(0.35),lineWidth:1)
                    RoundedRectangle(cornerRadius:2).fill(available ? Color.ember:Color.steel.opacity(0.56))
                        .frame(width:max(1,w*f.width-4),height:max(1,h*f.height-4))
                        .offset(x:w*f.minX+2,y:h*(1-f.maxY)+2)
                }.frame(width:55,height:31)
                Text(layout.name(ru)).lineLimit(1).minimumScaleFactor(0.8).font(.planet(12,575)).foregroundStyle(available ? Color.white:Color.steel)
            }.frame(maxWidth:.infinity).frame(height:79)
            .background(hovering && available ? Color.ember.opacity(0.17):Color.controlRow,
                        in:RoundedRectangle(cornerRadius:10))
            .contentShape(Rectangle())
        }.buttonStyle(LayoutButton()).disabled(!available)
            .onHover{hovering=$0}
            .accessibilityLabel(layout.name(ru))
    }
}

struct GroupPanel:View {
    let desk:ConsoleModel
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    var body:some View {
        @Bindable var group=desk.sets
        FrameTarget(desk:desk,adding:true)
        if !group.sets.isEmpty {
            HStack {
                Menu(l("Открыть набор","Load set")) {
                    ForEach(group.sets) {set in Button(set.name+"  ·  \(set.members.count)") {group.load(set)} }
                }.frame(maxWidth:186)
                Menu(l("Забыть набор","Forget set")) {
                    ForEach(group.sets) {set in
                        Button(set.name,role:.destructive) {group.sets.removeAll{$0.id==set.id}}
                    }
                }.frame(maxWidth:171)
                Spacer()
                Text("\(group.sets.count) / 8").font(.figures(12)).foregroundStyle(Color.steel)
            }
        }
        DeskSection(title:l("Набор","Set")+"   \(group.members.count) / 6") {
            if group.members.isEmpty {
                DeskFootnote(value:l("Добавьте от одного до шести окон. Их порядок задаёт позиции в сетке.",
                                     "Add up to six windows. Their order defines the grid positions.")).padding(.vertical,16)
            } else {
                ForEach(Array(group.members.enumerated()),id:\.element.id) {i,member in
                    if i>0 {DeskDivider()}
                    HStack(spacing:10) {
                        Text("\(i+1)").font(.figures(13,600)).foregroundStyle(Color.ember)
                        if let icon=member.item.app.icon {Image(nsImage:icon).resizable().frame(width:21,height:21)}
                        Text(member.label+"  ·  \(member.item.id+1)").font(.planet(13,600)).lineLimit(1)
                            .foregroundStyle(member.valid ? Color.white:Color.ember)
                        Spacer()
                        Button {group.move(i,i-1)} label:{Image(systemName:"arrow.up")}
                            .disabled(i==0).help(l("Выше","Move up"))
                        Button {group.move(i,i+1)} label:{Image(systemName:"arrow.down")}
                            .disabled(i+1==group.members.count).help(l("Ниже","Move down"))
                        Button {group.members.removeAll{$0.id==member.id}} label:{Image(systemName:"xmark")}
                            .help(l("Убрать из набора","Remove from set"))
                    }.padding(.vertical,9)
                }
                DeskDivider()
                HStack {
                    TextField(l("Название текущей раскладки","Current layout name"),text:$group.title)
                        .textFieldStyle(.roundedBorder)
                    Button(l("Запомнить позиции","Save positions")) {group.save()}
                        .disabled(group.members.isEmpty || group.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
                                  group.sets.count>=8 || !desk.trusted)
                        .buttonStyle(DeskAction())
                }.padding(.vertical,10)
            }
        }
        HStack(spacing:10) {
            Picker(l("Сетка","Grid"),selection:$group.grid) {
                ForEach(WindowGrid.allCases) {option in Text(option.name(desk.ru)).tag(option)}
            }.labelsHidden().frame(maxWidth:180)
            Button(l("В сетку","Tile")) {group.apply(gridOn:desk.screen,gap:CGFloat(desk.gap))}
                .buttonStyle(DeskAction(main:true))
                .disabled(!desk.trusted || desk.screen==nil || group.members.isEmpty || group.members.count>group.grid.slots.count)
            Button(l("Вернуть позиции","Restore set")) {group.apply(gridOn:nil,gap:0)}
                .buttonStyle(DeskAction()).disabled(group.members.isEmpty || !desk.trusted)
            Spacer(minLength:0)
            Button {group.apply(gridOn:nil,gap:0,isUndo:true)} label:{Image(systemName:"arrow.uturn.backward")}
                .buttonStyle(DeskAction()).disabled(group.undo.isEmpty || !desk.trusted)
                .help(l("Отменить последнюю группу","Undo group change"))
        }
        DeskFootnote(value:status,warn:group.status == .partial || group.status == .missing)
        DeskFootnote(value:l("До восьми наборов в памяти до сна или закрытия. Окно после перезапуска программы нужно добавить заново.",
            "Up to eight in-memory sets until sleep or close. Add relaunched windows again."))
    }
    private var status:String {
        switch desk.sets.status {
        case .fresh: l("«В сетку» меняет позиции на выбранном экране. Возврат использует исходные дисплеи.",
                      "Tile uses the chosen screen. Restore uses the saved displays.")
        case .duplicate: l("Это окно уже добавлено.","This window is already in the set.")
        case .missing: l("Окно или дисплей недоступны. Обновите набор.","Missing window or display. Refresh the set.")
        case .adjusted: l("Приложение скорректировало размеры.","An app adjusted its frame.")
        case .changed: l("Окна размещены.","Layout applied.")
        case .reverted: l("Изменения отменены.","Layout undone.")
        case .failed: l("Операция прервана, позиции восстановлены.","Operation interrupted. Positions restored.")
        case .partial: l("Часть позиций не вернулась. Проверьте экраны и нажмите отмену.","Some positions could not be restored. Check displays and retry undo.")
        }
    }
}
