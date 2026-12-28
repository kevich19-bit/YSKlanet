import SwiftUI

struct LocalUpdatePanel:View {
    let model:EdgeModel
    private var desk:UpdateSession {model.mac.updates}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        HStack(spacing:9) {
            ToolHeading(name:l("Сверка локальных версий","Local version check"))
            Spacer()
            if desk.total>0 {
                Button(desk.active ? l("Отменить","Cancel"):l("Сброс","Reset")){desk.reset()}.buttonStyle(EdgeButton())
            }
            if !desk.active {
                Button(l("Выбрать копии…","Choose copies…")){model.selectUpdates()}
                    .buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
            }
        }
        if desk.active {
            HStack(spacing:12) {
                ProgressView(value:Double(desk.rows.count),total:Double(desk.total)).tint(model.skin.accent)
                Text("\(desk.rows.count) / \(desk.total)").font(.figures(13))
            }
        }
        if desk.rejected {
            ToolHint(value:l("Укажите до 16 разных пакетов .app на локальном диске.","Choose up to 16 different .app bundles on a local disk."),warning:true)
        }
        if !desk.rows.isEmpty {
            UpdateTable(model:model,rows:desk.rows)
            if !desk.active {
                Button {
                    if let report=UpdateRow.report(desk.rows,ru:model.ru) {model.saveAs(report,name:"Local versions",ext:"txt")}
                } label:{Label(l("Сохранить сводку…","Save summary…"),systemImage:"square.and.arrow.up")}
                    .buttonStyle(EdgeButton())
            }
        } else if !desk.active {
            Block {
                ToolEntry(symbol:"square.stack.3d.up",title:l("До 16 программ","Up to 16 apps"),
                          subtitle:l("Выберите скачанные .app вне папки «Программы», например на подключённом образе.",
                                     "Choose downloaded .app bundles outside Applications, for example on a mounted image."),tint:model.skin.accent) {EmptyView()}
                ToolEntry(symbol:"checkmark.shield",title:l("Сверка издателя","Publisher match"),
                          subtitle:l("Сравним идентификатор, команду разработчика, канал поставки, версию и сборку.",
                                     "Compares bundle ID, signing team, distribution channel, version and build."),tint:model.skin.accent) {EmptyView()}
            }
        }
        ToolHint(value:l("Поиск ограничен зарегистрированными копиями в папках «Программы» этого Mac и пользователя. Для пары с другим расположением используйте «Образ и приложение». Интернет не используется. Копии не запускаются и не заменяются.",
                         "Looks for registered matches in the system and user Applications folders only. To compare other locations, choose Disk image & app. Offline only. No launch or replacement."))
    }
}

struct UpdateTable:View {
    let model:EdgeModel
    let rows:[UpdateRow]
    @State private var newerOnly=false
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var count:Int {rows.filter{$0.verdict == .newer}.count}
    private var filtered:[UpdateRow] {newerOnly ? rows.filter{$0.verdict == .newer}:rows}
    var body:some View {
        VStack(spacing:14) {
            HStack {
                Text(l("Новых версий","Newer copies")).font(.planet(14,640))
                Text("\(count) / \(rows.count)").font(.figures(13)).foregroundStyle(model.skin.accent)
                Spacer()
                Toggle(l("Только обновления","Newer only"),isOn:$newerOnly).toggleStyle(.checkbox)
            }
            ForEach(filtered) {row in
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:12) {
                        Text(row.title).font(.planet(15,700)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength:0)
                        Label(row.verdict.label(model.ru),systemImage:symbol(row.verdict))
                            .font(.planet(12,650)).fixedSize().foregroundStyle(row.verdict.caution || row.verdict == .newer ? model.skin.accent:model.skin.muted)
                    }
                    Text(row.bundle+"   ·   "+row.team).font(.figures(11)).lineLimit(1).truncationMode(.middle).foregroundStyle(model.skin.muted)
                    HStack(alignment:.firstTextBaseline,spacing:9) {
                        Text(row.current).font(.figures(13)).lineLimit(2)
                        Image(systemName:"arrow.right").font(.system(size:12)).foregroundStyle(model.skin.muted)
                        Text(row.offered).font(.figures(13)).lineLimit(2)
                    }
                }
                Color.line.frame(height:1)
            }
            if filtered.isEmpty {ToolHint(value:l("Новых версий не найдено.","No newer copies found."))}
        }.frame(maxWidth:.infinity,alignment:.leading).padding(15)
            .background(model.skin.rail,in:RoundedRectangle(cornerRadius:12))
    }
    private func symbol(_ result:UpdateRow.Verdict)->String {
        switch result {
        case .newer:"arrow.up.circle"
        case .same:"checkmark"
        case .older:"arrow.down"
        case .installed:"app"
        case .missing:"magnifyingglass"
        default:"exclamationmark.triangle"
        }
    }
}
