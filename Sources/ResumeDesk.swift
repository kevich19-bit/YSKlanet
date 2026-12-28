import SwiftUI
import AppKit

extension EdgeModel {
    func resumeWork() {
        guard deskSheet==nil,canUsePersonalUI,!projects.storageUnavailable else {return}
        openDesk(.resume)
    }

    /// The selection is scoped to the current project and file session. Reconnect
    /// preserves a pin's identity, but never turns a document into an app or URL.
    @discardableResult
    func attach(_ selected:Material,to projectID:UUID,replacing item:Material?=nil)->Bool {
        guard canUsePersonalUI,project.id==projectID,selected.valid,
              selected.kind == .file || selected.kind == .folder else {return false}
        var value=selected
        value.pinned=true
        return projects.edit(projectID) {p in
            if let item {
                guard item.kind==value.kind,let i=p.shelf.firstIndex(of:item) else {return}
                value.id=item.id
                value.pinned=item.pinned
                p.shelf[i]=value
            } else if p.pins.count<6 && p.shelf.count<48 {
                p.shelf.append(value)
            }
        }
    }

    func pinFile(replacing item:Material?=nil) {
        guard canUsePersonalUI,!projects.storageUnavailable else {return}
        let epoch=fileSession,origin=project.id
        let panel=filePicker()
        panel.allowsMultipleSelection=false
        if let item {
            panel.canChooseDirectories=item.kind == .folder
            panel.canChooseFiles=item.kind == .file
        }
        panel.prompt=item==nil ? l("Закрепить","Pin"):l("Заменить ссылку","Reconnect")
        guard panel.runModal() == .OK,canUsePersonalUI,epoch==fileSession,origin==project.id,let url=panel.url else {return}
        guard let value=ShelfAccess.make(url),attach(value,to:origin,replacing:item) else {
            flash(l("Проверьте тип материала, доступ и свободное место.","Check the item type, access and available space."));return
        }
        flash(item==nil ? l("Добавлено в набор","Pinned to set"):l("Ссылка обновлена","Reference updated"))
    }
    func pin(_ item:Material) {
        guard canUsePersonalUI,item.kind != .snippet,project.shelf.contains(item),item.pinned || project.pins.count<6 else {return}
        projects.edit {p in
            if let index=p.shelf.firstIndex(of:item) {p.shelf[index].pinned.toggle()}
        }
    }

    /// Revalidate the exact items presented to the user on confirmation.
    func openSelection(_ selection:[Material],in origin:UUID,session:UUID) {
        guard origin==project.id,session==fileSession,canUsePersonalUI,(1...6).contains(selection.count),
              Set(selection.map(\.id)).count==selection.count,
              selection.allSatisfy({$0.pinned && $0.valid && project.pins.contains($0)}) else {return}
        for item in selection {
            guard origin==project.id,session==fileSession,canUsePersonalUI else {return}
            useMaterial(item)
        }
    }
}

struct ResumeDesk:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var omit=Set<UUID>()
    @State private var review:[Material]=[]
    @State private var request=false
    @State private var origin:UUID
    @State private var epoch:UUID
    @State private var first=""
    @State private var intent:String
    init(model:EdgeModel) {
        self.model=model
        _intent=State(initialValue:model.project.handoff ?? "")
        _origin=State(initialValue:model.project.id)
        _epoch=State(initialValue:model.fileSession)
    }
    private var p:WorkProject {model.project}
    private var active:Bool {origin==p.id && epoch==model.fileSession && model.canUsePersonalUI}
    private var skin:StudioSkin {model.skin}
    private var selection:[Material] {p.pins.filter{!omit.contains($0.id)}}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var handoff:Binding<String> {
        Binding(get:{intent},set:{value in
            guard active else {return}
            guard value.count<=240,value.utf8.count<=1920 else {return}
            let text=CleanInput.title(value,max:240)
            if !value.isEmpty && text.isEmpty && !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {return}
            let next=text.isEmpty ? nil:text
            if next==p.handoff || model.projects.edit(origin,{$0.handoff=next}) {intent=value}
        })
    }
    private var memo:Binding<String> {
        Binding(get:{p.memo},set:{value in
            guard active else {return}
            guard value.utf8.count<=32768 else {model.flash(l("Лимит заметки 32 КБ","Note limit is 32 KB"));return}
            model.projects.edit(origin){$0.memo=value}
        })
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Circle().fill(Color(hex:p.color.rawValue)).frame(width:9,height:9)
                Text(p.title).font(.planet(20,725)).lineLimit(1)
                Spacer()
                Text(l("Продолжить работу","Resume work")).foregroundStyle(skin.muted).font(.planet(13,575))
                FlatIcon(symbol:"xmark",label:l("Закрыть","Close")){dismiss()}.keyboardShortcut(.cancelAction)
            }.padding(.horizontal,22).frame(height:61)
            Divider()
            HStack(alignment:.top,spacing:0) {
                context.frame(width:360)
                Divider()
                materials.background(skin.rail)
            }
            Divider()
            footer.padding(.horizontal,21).frame(height:63)
        }.frame(width:714,height:483).background(skin.background).disabled(!active)
            .onChange(of:active){_,value in if !value {dismiss()}}
            .onDisappear{model.projects.flush()}
            .alert(l("Открыть выбранные материалы?","Open selected items?"),isPresented:$request) {
                Button(l("Отмена","Cancel"),role:.cancel){}
                Button(l("Открыть","Open")) {
                    guard active else {return}
                    dismiss()
                    model.openSelection(review,in:origin,session:epoch)
                }
            } message: {
                Text(review.map{$0.kind == .web ? $0.content:$0.title}.joined(separator:"\n"))
            }
    }
    private var context:some View {
        VStack(alignment:.leading,spacing:9) {
            if let previous=p.recentStep {
                Text(l("Последняя задача","Last task")).font(.planet(12.5,600)).foregroundStyle(skin.muted)
                Label(previous.title,systemImage:previous.done ? "checkmark.circle.fill":"circle.dotted")
                    .font(.planet(13)).lineLimit(1).help(previous.title)
            }
            Text(l("Следующий шаг","Next task")).font(.planet(12.5,625)).foregroundStyle(skin.accent)
            if let next=p.next {
                Button {
                    if active {model.toggleTask(next.id)}
                } label:{
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Image(systemName:"circle").foregroundStyle(skin.accent)
                        Text(next.title).font(.planet(16,675)).lineLimit(2).multilineTextAlignment(.leading)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(l("Отметить выполненной","Mark complete")+" · "+next.title)
                    .accessibilityLabel(l("Отметить выполненной","Mark complete")+" "+next.title)
            } else {
                HStack {
                    TextField(l("Добавить задачу","Add a task"),text:$first).textFieldStyle(.roundedBorder)
                        .onChange(of:first){_,s in if s.count>240 || s.utf8.count>1920 {first=CleanInput.title(s,max:240)}}
                        .onSubmit(add)
                    FlatIcon(symbol:"plus",label:l("Добавить","Add"),color:skin.accent,action:add)
                        .disabled(CleanInput.title(first,max:240).isEmpty || p.steps.count>=120)
                }
            }
            TextField(l("Что сделать при возвращении?","When I come back…"),text:handoff,axis:.vertical)
                .textFieldStyle(.roundedBorder).lineLimit(1...2)
            Divider().padding(.vertical,4)
            Text(l("Заметка проекта","Project note")).font(.planet(14.5,675))
            ZStack(alignment:.topLeading) {
                if p.memo.isEmpty {
                    Text(l("На чём остановились?","Where did you leave off?")).foregroundStyle(skin.muted)
                        .padding(.top,1).allowsHitTesting(false)
                }
                TextEditor(text:memo).scrollContentBackground(.hidden).font(.planet(13.5)).lineSpacing(3)
                    .padding(.horizontal,-5).accessibilityLabel(l("Заметка проекта","Project note"))
            }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private func add() {
        guard active,p.steps.count<120,!CleanInput.title(first,max:240).isEmpty else {return}
        if model.projects.edit(origin,{$0.add(first)}) {first=""}
    }
    private var materials:some View {
        let options=p.shelf.filter{!$0.pinned && $0.kind != .snippet}
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(l("Набор","Working set")).font(.planet(16,675))
                Spacer()
                Text("\(p.pins.count) / 6").font(.figures(12,575)).foregroundStyle(skin.muted)
            }
            Text(l("Выберите, что открыть сейчас. Снятие галочки не открепляет материал.",
                   "Choose what to open now. Unchecked items stay pinned."))
                .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                VStack(spacing:0) {
                    ForEach(p.pins){item in
                        pinRow(item)
                        Divider()
                    }
                    if p.pins.isEmpty {
                        Text(l("Закрепите первый материал здесь или нажмите значок булавки на полке.",
                               "Pin an item here or use the pin icon on the shelf."))
                            .font(.planet(14,575)).fixedSize(horizontal:false,vertical:true).padding(.top,19)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.scrollBounceBehavior(.basedOnSize)
            HStack(spacing:13) {
                Button(l("Закрепить файл…","Pin file…")){model.pinFile()}.buttonStyle(EdgeButton())
                    .disabled(p.pins.count>=6 || p.shelf.count>=48)
                if !options.isEmpty {
                    Menu(l("С полки","From shelf")) {
                        ForEach(options){item in
                            Button(item.title){omit.remove(item.id);model.pin(item)}
                        }
                    }.menuStyle(.borderlessButton).fixedSize().disabled(p.pins.count>=6)
                }
            }
        }.padding(21).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private func pinRow(_ item:Material)->some View {
        HStack(spacing:6) {
            Toggle(isOn:Binding(get:{!omit.contains(item.id)},set:{enabled in
                if enabled {omit.remove(item.id)} else {omit.insert(item.id)}
            })) {
                Label(item.title,systemImage:item.kind.symbol).lineLimit(1).truncationMode(.middle)
            }.toggleStyle(.checkbox).help(item.kind == .web ? item.content:item.title)
            Spacer(minLength:0)
            Menu {
                Button(l("Открыть отдельно","Open only this item")){model.useMaterial(item)}
                if item.kind == .file || item.kind == .folder {
                    Button(l("Показать в Finder","Show in Finder")){model.useMaterial(item,reveal:true)}
                    Button(l("Выбрать заново…","Reconnect…")){model.pinFile(replacing:item)}
                }
                Button(l("Открепить","Unpin")){model.pin(item)}
            } label:{Image(systemName:"ellipsis").frame(width:22,height:20)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(l("Действия","Actions")+" "+item.title)
        }.frame(height:34)
    }
    private var footer:some View {
        HStack(spacing:11) {
            if model.projects.saveError {
                Text(l("Не сохранено","Not saved")).foregroundStyle(skin.accent)
                Button(l("Повторить","Retry")){model.projects.flush()}.buttonStyle(EdgeButton())
            } else if let notice=model.notice {
                Text(notice).font(.planet(12.5)).foregroundStyle(skin.accent).lineLimit(2)
            } else {
                Text(l("Изменения сохраняются в проекте.","Changes are saved in the project."))
                    .font(.planet(12.5)).foregroundStyle(skin.muted).lineLimit(2)
            }
            Spacer(minLength:0)
            Button(l("К проекту","Go to project")){dismiss()}.buttonStyle(EdgeButton(large:true))
            Button(l("Открыть выбранное","Open selected")+" (\(selection.count))") {
                review=selection;request=true
            }.buttonStyle(EdgeButton(tint:skin.accent,large:true)).disabled(selection.isEmpty)
        }
    }
}
