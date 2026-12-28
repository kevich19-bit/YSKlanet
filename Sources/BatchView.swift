import SwiftUI

struct BatchTool:View {
    let model:EdgeModel
    private var batch:BatchDesk {model.work.batch}
    @State private var review:FileSeries?
    @State private var reversing=false
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        if let request=model.finderRequest {
            FinderReview(model:model,request:request)
        } else {
            controlsBody
        }
    }
    @ViewBuilder private var controlsBody:some View {
        @Bindable var batch=batch
        HStack(spacing:10) {
            ToolHeading(name:l("Серия файлов","Batch files"),
                        hint:l("До 64 документов или медиа за раз на одном диске.","Up to 64 documents or media files at a time on the same volume."))
            Spacer()
            if batch.phase == .reading || batch.writing {ProgressView().controlSize(.small)}
            if batch.inventory==nil {
                Button(l("Папка…","Folder…")){model.selectLocal(folder:true){batch.choose($0)}}
                    .buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(batch.locked)
            } else {
                Button(batch.receipt==nil ? l("Сброс","Reset"):l("Готово","Done")){batch.reset()}
                    .buttonStyle(EdgeButton()).disabled(batch.writing)
            }
        }
        if let message {ToolHint(value:message,warning:[.partial,.blocked,.failed].contains(batch.phase))}
        if let receipt=batch.receipt {
            if let undo=batch.undo {
                Button(l("Вернуть прежние имена…","Undo changes…")){reversing=true;review=undo}
                    .buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(batch.writing)
            }
            BatchChanges(series:receipt,model:model)
        } else if let inventory=batch.inventory {
            controls(inventory)
            selection
        } else {
            ToolHint(value:l("Выберите папку до 1200 элементов. Ссылки, скрытые файлы и вложенные папки пропускаются.",
                             "Choose a local folder with up to 1,200 entries. Hidden files, links and subfolders are skipped."))
            ToolHint(value:l("В Finder выделите файлы и выберите «Службы» в контекстном меню для переноса или смены имён. Выделите папку для создания нового документа.",
                             "In Finder, select files and choose Services in the shortcut menu to rename or move them. Select one folder to create a document."))
        }
        Color.clear.frame(height:1)
            .sheet(item:$review){plan in
                VStack(alignment:.leading,spacing:15) {
                    Text(reversing ? l("Вернуть файлы?","Undo these changes?"):l("Изменить оригиналы?","Change the original files?"))
                        .font(.planet(20,740))
                    BatchChanges(series:plan,model:model)
                    Text(l("Каждый перенос проверяется отдельно. Если имя занято или оригинал изменился, замены не будет. Сохраняйте резервные копии важных файлов.",
                           "Each move is checked individually. An occupied name or changed source blocks replacement. Keep backups of important files."))
                        .font(.planet(12)).foregroundStyle(model.skin.muted)
                    HStack {
                        Spacer()
                        Button(l("Отмена","Cancel")){review=nil}.buttonStyle(EdgeButton()).keyboardShortcut(.cancelAction)
                        Button(reversing ? l("Вернуть","Restore"):l("Изменить","Apply")) {
                            batch.apply(plan,backward:reversing)
                            review=nil
                        }.buttonStyle(EdgeButton(tint:model.skin.accent))
                    }
                }.padding(22).frame(width:675,height:500).background(model.skin.background).preferredColorScheme(.dark)
            }
    }
    private func controls(_ inventory:FolderInventory)->some View {
        @Bindable var b=batch
        return VStack(alignment:.leading,spacing:13) {
            HStack(spacing:10) {
                Image(systemName:"folder").foregroundStyle(model.skin.accent)
                Text(inventory.source.root.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Image(systemName:"arrow.right").foregroundStyle(model.skin.muted)
                Text(batch.output?.root.lastPathComponent ?? l("Здесь же","Same folder"))
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(model.skin.muted)
                Spacer()
                if batch.output != nil {
                    FlatIcon(symbol:"xmark",label:l("Оставить в исходной папке","Keep in original folder")){batch.destination(nil)}
                }
                Button(l("Куда…","Move to…")){model.selectLocal(folder:true){batch.destination($0)}}.buttonStyle(EdgeButton())
            }
            Divider()
            HStack(spacing:12) {
                Picker(l("Правило","Naming"),selection:$b.rule) {
                    ForEach(NamingRule.allCases){mode in Text(mode.title(model.ru)).tag(mode)}
                }.labelsHidden().frame(width:139)
                if batch.rule != .unchanged {
                    if batch.rule == .replace {
                        TextField(l("Найти","Find"),text:$b.find).textFieldStyle(.roundedBorder)
                    }
                    TextField(batch.rule == .replace ? l("Заменить на","Replacement"):l("Текст","Text"),text:$b.base)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of:b.base){_,value in if value.utf8.count>120 {b.base=String(value.prefix(40))}}
                }
                if batch.rule == .sequence {
                    Stepper(value:$b.first,in:1...99900) {
                        Text(l("С ","From ")+String(format:"%03d",batch.first)).font(.figures(13))
                    }.fixedSize()
                }
            }
        }.padding(15).background(model.skin.surface,in:RoundedRectangle(cornerRadius:10)).disabled(batch.locked)
    }
    private var selection:some View {
        @Bindable var b=batch
        let plan=batch.plan
        let entries=batch.entries
        let names=Dictionary(uniqueKeysWithValues:plan?.steps.map{($0.id,$0.nextName)} ?? [])
        return VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                TextField(l("Поиск по имени","Filter by name"),text:$b.query).textFieldStyle(.roundedBorder)
                Button(l("Выбрать до 64","Select up to 64")){batch.markVisible(true)}.buttonStyle(EdgeButton())
                Button(l("Снять","Deselect")){batch.markVisible(false)}.buttonStyle(EdgeButton())
                Text("\(batch.selected.count) / 64").font(.figures(12))
            }
            HStack {
                Text(l("В папке","In folder")+" · "+String(batch.inventory?.entries.count ?? 0))
                    .font(.planet(12,600)).foregroundStyle(model.skin.muted)
                Spacer()
                Button(l("Проверить изменения…","Review changes…")){reversing=false;review=plan}
                    .buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(plan==nil)
            }
            if !batch.selected.isEmpty,plan==nil {
                ToolHint(value:l("Проверьте шаблон, совпадения и папку. Все отмеченные файлы должны получить новое имя или новое место.",
                                 "Check the pattern, matches and folder. All selected files need a new name or location."),warning:true)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(entries) {item in
                        Button {batch.toggle(item.id)} label:{
                            HStack(spacing:10) {
                                let active=batch.selected.contains(item.id)
                                Image(systemName:active ? "checkmark.square.fill":"square").foregroundStyle(active ? model.skin.accent:model.skin.muted)
                                Text(item.name).frame(maxWidth:.infinity,alignment:.leading)
                                if let target=names[item.id] {
                                    Image(systemName:"arrow.right").foregroundStyle(model.skin.muted)
                                    Text(target).foregroundStyle(model.skin.accent).frame(maxWidth:.infinity,alignment:.leading)
                                } else {Text(item.readableSize).font(.figures(12)).foregroundStyle(model.skin.muted)}
                            }.lineLimit(1).truncationMode(.middle).padding(.horizontal,13).frame(height:37).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(batch.selected.contains(item.id) ? .isSelected:[])
                            .disabled(!batch.selected.contains(item.id) && batch.selected.count>=FileSeries.maximum)
                        Divider()
                    }
                }
            }.frame(height:266).background(model.skin.surface.opacity(0.7),in:RoundedRectangle(cornerRadius:10))
        }.disabled(batch.locked)
    }
    private var message:String? {
        switch batch.phase {
        case .idle,.ready,.reading:return nil
        case .writing:return l("Изменяю файлы…","Applying changes…")
        case .failed:return l("Нужна доступная локальная папка владельца до 1200 элементов.","Choose an accessible local folder you own, with up to 1,200 entries.")
        case .blocked:return l("Не удалось применить серию. Проверьте имена, диск, права и состояние файлов.","Couldn’t apply this batch. Check names, volume, permissions and files.")
        case .done:return l("Готово. Для отмены не меняйте файлы и оставьте исходные имена свободными.","Done. Undo requires unchanged files and unoccupied original names.")
        case .partial:return l("Часть изменений не удалось отменить. Проверьте обе папки по списку операций.","Some changes could not be reversed. Review the list and both folders.")
        case .restored:return l("Исходные имена и расположение восстановлены.","Original file names and locations restored.")
        }
    }
}

struct BatchChanges:View {
    let series:FileSeries
    let model:EdgeModel
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            Text(series.from.root.path).textSelection(.enabled).font(.planet(12)).lineLimit(2).truncationMode(.middle)
            if series.from.root != series.to.root {
                Text("→ "+series.to.root.path).textSelection(.enabled).font(.planet(12)).foregroundStyle(model.skin.accent).lineLimit(2)
            }
            Divider()
            ScrollView {
                VStack(spacing:8) {
                    ForEach(series.steps) {step in
                        HStack(alignment:.firstTextBaseline,spacing:9) {
                            Text(step.item.name).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                            Image(systemName:"arrow.right").foregroundStyle(model.skin.muted)
                            Text(step.nextName).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                        }.font(.planet(13)).textSelection(.enabled)
                        Divider()
                    }
                }
            }.frame(minHeight:110,maxHeight:295)
        }.padding(14).background(model.skin.surface,in:RoundedRectangle(cornerRadius:10))
    }
}
