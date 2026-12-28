import SwiftUI
import AppKit

struct WorkbenchView:View {
    let model:EdgeModel
    var kit:Workbench {model.work}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:14) {
                Text(model.title(.workbench)).font(.planet(26,725)).tracking(-0.4)
                Spacer(minLength:10)
                if kit.exports.live && kit.tab != .watch {
                    Button {kit.tab = .watch} label:{
                        Label("\(kit.exports.items.count)",systemImage:"arrow.down.circle").foregroundStyle(Color.ice)
                    }.buttonStyle(.plain).help(model.l("Отслеживаемые файлы","Watched files"))
                }
                Button {model.workIsland()} label:{
                    Label(model.l("На островок","Show on island"),systemImage:"capsule")
                }.buttonStyle(EdgeButton())
            }.padding(.horizontal,28).padding(.top,35).padding(.bottom,19)
            HStack(spacing:0){
                ForEach(WorkTool.allCases) { mode in
                    Button {
                        guard mode != kit.tab else {return}
                        model.turn((WorkTool.allCases.firstIndex(of:mode) ?? 0) > (WorkTool.allCases.firstIndex(of:kit.tab) ?? 0) ? 1:-1)
                        kit.tab=mode
                    } label:{
                        Text(mode.name(model.ru))
                            .font(.planet(13.5,mode==kit.tab ? 725:525))
                            .foregroundStyle(mode==kit.tab ? Color.white:model.skin.muted)
                            .lineLimit(1).minimumScaleFactor(0.9)
                            .padding(.bottom,12)
                            .overlay(alignment:.bottom) {
                                if mode==kit.tab {model.skin.accent.frame(height:2)}
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(mode==kit.tab ? .isSelected:[])
                    if mode != .files {Spacer(minLength:9)}
                }
            }.background(alignment:.bottom){Color.line.frame(height:1)}
            .padding(.horizontal,28)
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    switch kit.tab {
                    case .windows: WindowsTool(model:model)
                    case .media: FrameTool(model:model)
                    case .watch: ExportTool(model:model)
                    case .audio: AudioTool(model:model)
                    case .player: ListeningTool(model:model)
                    case .devices: AccessoryTool(model:model)
                    case .files: DocumentTool(model:model)
                    }
                }.frame(maxWidth:920,alignment:.leading).padding(.horizontal,28).padding(.vertical,24)
                    .frame(maxWidth:.infinity)
            }.id(kit.tab)
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear{kit.tick(model,force:true)}
        .onChange(of:kit.tab){_,_ in kit.tick(model,force:true)}
    }
}

struct ToolHeading:View {
    @Environment(\.studioSkin) private var interfaceSkin
    let name:String
    var hint:String?
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(name).font(.planet(18,675)).tracking(-0.3)
            if let hint {
                Text(hint).font(.planet(13,500)).foregroundStyle(interfaceSkin.muted).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}

struct ToolHint:View {
    @Environment(\.studioSkin) private var interfaceSkin
    let value:String
    var warning=false
    var body:some View {
        Text(value).font(.planet(12,500)).foregroundStyle(warning ? interfaceSkin.accent:interfaceSkin.muted)
            .lineSpacing(3).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct ToolEntry<Content:View>:View {
    @Environment(\.studioSkin) private var interfaceSkin
    var symbol:String
    var title:String
    var subtitle:String?
    var tint:Color? = nil
    @ViewBuilder var actions:()->Content
    var body:some View {
        HStack(spacing:12){
            Image(systemName:symbol).font(.system(size:16,weight:.medium)).frame(width:22).foregroundStyle(tint ?? interfaceSkin.muted)
            VStack(alignment:.leading,spacing:4){
                Text(title).font(.planet(14,600)).lineLimit(1).truncationMode(.middle)
                if let subtitle {Text(subtitle).font(.planet(12,500)).foregroundStyle(interfaceSkin.muted).lineLimit(2).truncationMode(.middle)}
            }
            Spacer(minLength:5)
            actions().fixedSize(horizontal:true,vertical:false)
        }.padding(.horizontal,16).padding(.vertical,11).frame(minHeight:53)
    }
}

struct WindowsTool:View {
    let model:EdgeModel
    var kit:Workbench {model.work}
    @FocusState private var typing:Bool
    private var matches:[RunningChoice] {
        kit.apps.filtered(search:kit.search,project:model.project,onlyProject:kit.perProject)
    }
    private func switchApp(_ choice:RunningChoice) {
        if !choice.activate() {model.flash(model.l("Не удалось активировать окно","Could not switch app"))}
    }
    var body:some View {
        @Bindable var kit=kit
        HStack(spacing:14) {
            ToolHeading(name:model.l("Сменить приложение","Switch apps"))
            Spacer()
            Button{model.openArrangement()} label:{
                Label(model.l("Окна и процессы…","Windows & processes…"),systemImage:"rectangle.split.2x1")
            }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
        }
        if kit.launchError {
            ToolHint(value:model.l("Подпись или версия не совпадает. Выберите YSKlanet Windows.app из этой же версии.",
                                   "Signature or version mismatch. Open YSKlanet Windows.app from this release."),warning:true)
        }
        HStack(spacing:14){
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundStyle(model.skin.muted)
                TextField(model.l("Найти открытую программу","Find an open app"),text:$kit.search)
                    .textFieldStyle(.plain).focused($typing)
                    .onSubmit {if let first=matches.first {switchApp(first)}}
                if !kit.search.isEmpty {
                    FlatIcon(symbol:"xmark.circle.fill",label:model.l("Сбросить","Reset")){kit.search=""}
                } else {Text("↩").foregroundStyle(model.skin.muted)}
            }.padding(.horizontal,12).frame(height:36)
                .background(Color.white.opacity(0.065),in:RoundedRectangle(cornerRadius:8))
            Picker(model.l("Область","Filter"),selection:$kit.perProject) {
                Text(model.l("Все","All")).tag(false)
                Text(model.l("На полке","On shelf")).tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width:165)
            FlatIcon(symbol:"arrow.clockwise",label:model.l("Обновить","Refresh")){kit.apps.refresh()}
        }.onAppear {typing=true}
        if matches.isEmpty {
            ToolHint(value:kit.perProject ? model.l("На полке нет открытых программ. Добавьте приложение в проект или выберите «Все».","No open shelf apps. Add an app to the project or select All.") :
                model.l("Открытых приложений по этому запросу нет.","No matching apps are open."))
        } else {
            VStack(spacing:0) {
                ForEach(matches) { choice in
                    appRow(choice)
                    Color.line.frame(height:1).padding(.leading,47)
                }
            }
        }
        ToolHint(value:model.l("Enter открывает первый результат. Для завершения программ выберите «Процессы» в YSKlanet Windows. Раскладка окон требует Универсального доступа.",
                               "Return activates the first result. To quit apps, choose Processes in YSKlanet Windows. Arranging windows requires Accessibility."))
        ToolHeading(name:model.l("Управление YSKlanet","YSKlanet controls")).padding(.top,6)
        Block {
            ToolEntry(symbol:"macwindow",title:model.l("Положение этой панели","Position this panel")) {
                if let window=kit.mainWindow {
                    if kit.apps.canUndo(window) {
                        FlatIcon(symbol:"arrow.uturn.backward",label:model.l("Вернуть","Restore")){kit.apps.undo(window)}
                    }
                    ForEach([WindowLayout.left,.center,.right,.full]){mode in
                        Button(mode.name(model.ru)){kit.apps.fit(window,mode:mode)}.buttonStyle(EdgeButton())
                    }
                }
            }
            Rule()
            ToolEntry(symbol:"keyboard",title:model.l("Вызвать переключатель","Show app switcher"),
                      subtitle:kit.keys.unavailable ? model.l("Сочетание занято","Shortcut unavailable") : "⌃⇧Space  ·  "+model.l("до выхода","this session")) {
                Toggle("",isOn:Binding(get:{kit.keys.registered},set:{ flag in
                    if flag {kit.keys.enable()} else {kit.keys.disable()}
                })).labelsHidden().toggleStyle(.switch).accessibilityLabel(model.l("Сочетание клавиш","Shortcut"))
            }
            Rule()
            ToolEntry(symbol:"hand.raised",title:model.l("Подтверждать выход и остановку захвата при закрытии","Confirm quitting and closing during capture")) {
                Toggle("",isOn:$kit.confirmQuit).labelsHidden().toggleStyle(.switch).accessibilityLabel(model.l("Защита выхода","Confirm quit"))
            }
            Rule()
            ToolEntry(symbol:"power",title:model.l("Завершать при закрытии главного окна","Quit on main window close"),
                      subtitle:model.l("Если нет активной работы. До выхода.","Only when idle. This session.")) {
                Toggle("",isOn:$kit.autoQuit).labelsHidden().toggleStyle(.switch).accessibilityLabel(model.l("Выход при закрытии","Quit on close"))
            }
        }
    }
    private func appRow(_ choice:RunningChoice)->some View {
        HStack(spacing:12){
            Button{switchApp(choice)} label:{
                HStack(spacing:13) {
                    #if EDGE_PREVIEWS
                    Image(systemName:["film","note.text","calendar","photo","text.alignleft"][Int(choice.id-12)%5]).frame(width:31).foregroundStyle(Color.ice)
                    #else
                    if let image=choice.owner.icon {Image(nsImage:image).resizable().frame(width:31,height:31)}
                    else {Image(systemName:"macwindow").frame(width:31)}
                    #endif
                    Text(choice.name).font(.planet(14,600)).lineLimit(1)
                    if choice.current {Circle().fill(model.skin.accent).frame(width:6,height:6)}
                    Spacer(minLength:3)
                    Text(choice.hidden ? model.l("Скрыто","Hidden"):model.l("Перейти","Switch"))
                        .font(.planet(12,500)).foregroundStyle(model.skin.muted)
                    Image(systemName:"arrow.up.right").font(.system(size:12)).foregroundStyle(model.skin.muted)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button(choice.hidden ? model.l("Показать","Show"):model.l("Скрыть","Hide")){
                    if !choice.toggleHidden(){model.flash(model.l("Действие недоступно","Action unavailable"))}
                    kit.apps.refresh()
                }
            } label:{Image(systemName:"ellipsis").frame(width:24,height:28)}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(model.l("Действия","Actions"))
        }.frame(height:50)
    }
}
