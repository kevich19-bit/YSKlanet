import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct BrewView:View {
    let model:EdgeModel
    @State private var query=""
    @State private var onlyUpdates=false
    @State private var amount=40
    private var desk:BrewDesk {model.mac.brew}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        @Bindable var desk=desk
        HStack(spacing:11) {
            ToolHeading(name:"Homebrew",hint:desk.index?.kind.rawValue)
            Spacer()
            if desk.grant != nil {
                Button(desk.scanning ? l("Стоп","Stop"):l("Закрыть","Close")) {desk.reset()}
                    .buttonStyle(EdgeButton())
            }
            Button(l("Выбрать папку…","Choose folder…")) {
                model.selectLocal(folder:true) {access in
                    desk.start(access);amount=40;query="";onlyUpdates=false
                }
            }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(desk.scanning)
        }
        if desk.scanning {
            HStack {ProgressView().controlSize(.small);Text(l("Чтение списка…","Reading list…"))}
        }
        if desk.error {
            ToolHint(value:l("Проверьте папку Cellar или Caskroom и доступ к ней. Отчёт должен быть JSON v2 до 2 МиБ.",
                             "Check the selected Cellar or Caskroom. Reports must be JSON v2 up to 2 MiB."),warning:true)
        }
        if let source=desk.index {
            results(source)
        } else {
            directoryInfo
        }
        Block {
            ToolEntry(symbol:"doc.text",title:l("Доступные обновления","Available updates"),
                      subtitle:l("Выберите сохранённый результат brew outdated --json=v2.",
                                 "Select saved output of brew outdated --json=v2."),tint:model.skin.accent) {
                Button(l("Загрузить JSON…","Import JSON…")) {
                    model.selectPackage([.json],title:l("Сверить","Compare")){desk.importReport($0)}
                }.buttonStyle(EdgeButton()).disabled(desk.index==nil || desk.scanning)
            }
            Rule()
            HStack {
                Text("brew outdated --json=v2").font(.figures(12)).textSelection(.enabled)
                Spacer()
                Button(l("Скопировать","Copy")) {model.copyText("brew outdated --json=v2")}.buttonStyle(EdgeButton())
            }.padding(.horizontal,16).padding(.vertical,13)
        }
        ToolHint(value:l("YSKlanet работает с локальными данными. Команды доступны для просмотра и копирования. Их запуск в Терминале может изменить установку Homebrew и обратиться к сети.",
            "YSKlanet uses local data. Commands are previews you can copy. Running them in Terminal can modify Homebrew and use the network."))
            .sheet(item:$desk.command) {entry in BrewCopy(model:model,entry:entry)}
    }
    private var directoryInfo:some View {
        VStack(alignment:.leading,spacing:13) {
            ToolHeading(name:l("Где искать пакеты","Where to find packages"),
                hint:l("В окне выбора нажмите ⇧⌘G и введите путь к нужной папке.",
                       "Press ⇧⌘G in the chooser and enter the directory path."))
            Block {
                ForEach(Array(["/opt/homebrew/Cellar","/opt/homebrew/Caskroom","/usr/local/Cellar","/usr/local/Caskroom"].enumerated()),id:\.element) {i,path in
                    if i>0 {Rule()}
                    HStack(spacing:12) {
                        Image(systemName:"folder").foregroundStyle(model.skin.accent)
                        Text(path).font(.figures(12)).textSelection(.enabled)
                        Spacer()
                        Text(i<2 ? "Apple Silicon":"Intel").font(.planet(12)).foregroundStyle(model.skin.muted)
                        FlatIcon(symbol:"doc.on.doc",label:l("Копировать путь","Copy path")) {model.copyText(path)}
                    }.padding(.horizontal,16).padding(.vertical,9)
                }
            }
        }
    }
    @ViewBuilder private func results(_ source:BrewIndex)->some View {
        let filtered=source.entries.filter{
            (query.isEmpty || $0.name.localizedStandardContains(query)) && (!onlyUpdates || $0.manualVersion != nil)
        }
        HStack {
            TextField(l("Название пакета","Package name"),text:$query).textFieldStyle(.roundedBorder)
            Text("\(filtered.count) / \(source.entries.count)").font(.figures(12))
            Button(l("Список .md…","Export .md…")) {
                model.saveAs(Data(source.markdown.utf8),name:"Brew-"+source.kind.rawValue,ext:"md")
            }.buttonStyle(EdgeButton()).disabled(source.entries.isEmpty)
        }
        if desk.hasReport {
            Toggle(l("Только обновления из отчёта","Updates in report")+" · \(source.updates)",isOn:$onlyUpdates)
                .toggleStyle(.checkbox)
        }
        if let plan=desk.plan {
            BrewPlanView(model:model,plan:plan).disabled(desk.scanning)
        } else if desk.hasReport && source.updates>0 {
            ToolHint(value:l("Отметьте до 12 пакетов. Закреплённые версии и неоднозначные имена в план не входят.",
                             "Select up to 12 items. Pinned versions and ambiguous names are excluded."))
        }
        if source.partial {
            ToolHint(value:l("Показана часть папки. Лимит 3000 пакетов и 64 версии на пакет.",
                             "Partial list. Limited to 3,000 packages and 64 versions per package."),warning:true)
        }
        if filtered.isEmpty {ToolHint(value:l("Подходящих пакетов нет.","No matching packages."))}
        else {
            LazyVStack(spacing:0) {
                ForEach(Array(filtered.prefix(amount).enumerated()),id:\.element.id) {i,item in
                    if i>0 {Rule()}
                    ToolEntry(symbol:item.pinned ? "pin":(source.kind == .formula ? "shippingbox":"app"),
                        title:item.name,subtitle:versions(item),tint:item.manualVersion == nil ? model.skin.muted:model.skin.accent) {
                        if item.plannable {
                            let selected=desk.chosen.contains(item.id)
                            FlatIcon(symbol:selected ? "checkmark.square.fill":"square",label:l("Добавить в план","Add to plan")){desk.toggle(item)}
                                .accessibilityValue(selected ? l("Выбрано","Selected"):l("Не выбрано","Not selected"))
                                .disabled(desk.scanning || (!selected && desk.chosen.count>=BrewPlan.maxItems))
                        }
                        FlatIcon(symbol:"folder",label:l("Показать в Finder","Reveal in Finder")) {
                            if source.directory.valid,LocalNode.at(item.url)?.folder==true {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            }
                        }
                        Button(l("Команда…","Command…")) {
                            desk.action = .info
                            desk.command=item
                        }.buttonStyle(EdgeButton())
                    }
                }
            }.background(model.skin.surface,in:RoundedRectangle(cornerRadius:13))
        }
        if filtered.count>amount {Button(l("Показать ещё","Show more")) {amount+=40}.buttonStyle(EdgeButton())}
    }
    private func versions(_ item:BrewEntry)->String {
        let source=item.versions.joined(separator:", ")
        let diff=item.manualVersion.map{"  →  "+$0} ?? ""
        return source+diff+(item.pinned ? l("  ·  Закреплено","  ·  Pinned"):"")
    }
}

private struct BrewCopy:View {
    let model:EdgeModel
    let entry:BrewEntry
    @Environment(\.dismiss) private var close
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        @Bindable var desk=model.mac.brew
        let line=desk.action.command(for:entry)
        VStack(alignment:.leading,spacing:17) {
            Text(entry.name).font(.planet(21,750))
            Picker(l("Действие","Action"),selection:$desk.action) {
                ForEach(BrewAction.allCases) {action in
                    Text(action.title(model.ru)).tag(action).disabled(action.command(for:entry)==nil)
                }
            }.pickerStyle(.menu)
            Text(line ?? l("Недоступно","Unavailable")).font(.figures(13)).textSelection(.enabled)
                .padding(14).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
            let changes=[BrewAction.upgrade,.pin,.unpin].contains(desk.action)
            ToolHint(value:changes ?
                l("При выполнении в Терминале команда изменит Homebrew. Кнопка только копирует текст.",
                  "Changes Homebrew if run in Terminal. This button only copies the text."):
                l("Команда не будет выполнена автоматически.","The command will not run automatically."),warning:changes)
            HStack {
                Button(l("Закрыть","Close")){close()}.buttonStyle(EdgeButton()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(l("Копировать команду","Copy command")){
                    if let line {model.copyText(line);close()}
                }.buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(line==nil)
            }
        }.padding(24).frame(width:480).background(model.skin.background).preferredColorScheme(.dark)
    }
}

private struct BrewPlanView:View {
    let model:EdgeModel
    let plan:BrewPlan
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        Block {
            SettingRow(icon:"checklist",title:l("План обновления","Upgrade plan")+" · "+String(plan.entries.count),
                       detail:l("Сначала проверьте список зависимостей в Терминале.","Review dependencies in Terminal first.")) {
                Button(l("Очистить","Clear")){model.mac.brew.deselect()}.buttonStyle(EdgeButton())
            }
            ForEach(plan.entries,id:\.name) {item in
                Rule()
                HStack {
                    Text(item.name).font(.planet(12.5,625))
                    Spacer()
                    Text(item.installed.joined(separator:", ")+" → "+item.reported)
                        .font(.figures(11.5)).foregroundStyle(model.skin.muted)
                }.padding(.horizontal,16).padding(.vertical,8)
            }
            Rule()
            VStack(alignment:.leading,spacing:10) {
                Text(plan.preview).font(.figures(12)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button(l("Пробная команда","Copy dry run")){model.copyText(plan.preview)}.buttonStyle(EdgeButton())
                    Button(l("Строки Brewfile","Copy Brewfile")){model.copyText(plan.brewfile)}.buttonStyle(EdgeButton())
                    Spacer()
                    Button(l("План JSON…","Save JSON…")){
                        if let data=plan.data {model.saveAs(data,name:"YSKlanet-Brew",ext:"json")}
                    }.buttonStyle(EdgeButton(tint:model.skin.accent))
                }
                ToolHint(value:plan.kind==BrewKind.formula.rawValue ?
                    l("План для отдельной утилиты Tools/brew_plan.py в исходниках. Установка в приложении не запускается.",
                      "This plan works with Tools/brew_plan.py in the source kit. The app does not run installs."):
                    l("Для Cask доступна сверка. Установка Cask может запросить системные разрешения.",
                      "Casks are review-only. Installing casks can request system privileges."))
            }.padding(16)
        }
    }
}
