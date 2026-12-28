import SwiftUI
import UniformTypeIdentifiers

extension EdgeModel {
    func openLibrary() {
        guard deskSheet==nil,canUsePersonalUI,!projects.storageUnavailable else {return}
        openDesk(.library)
    }
    func store(_ item:PlanTemplate,replacing original:PlanTemplate?=nil)->Bool {
        guard canUsePersonalUI,!projects.storageUnavailable,!projects.saveError,
              item.entry.tools?.allSatisfy({StationLink(rawValue:$0) != nil}) != false,
              projects.update({$0.saveTemplate(item,replacing:original)}) else {return false}
        projects.flush()
        return !projects.saveError
    }
}

struct PlanLibrary:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var examples:[PlanTemplate]
    @State private var current:PlanTemplate?
    @State private var name:String
    @State private var due:Date
    @State private var shift=false
    @State private var draft:PlanDraft?
    @State private var remove=false
    @State private var share=false
    @State private var working=false
    @State private var issue:String?
    @State private var epoch:UUID
    @State private var search=""
    init(model:EdgeModel) {
        self.model=model
        let examples=StartingPlan.allCases.compactMap{$0.template(model.prefs.language)}
        let item=model.projects.book.library.first ?? examples.first
        _examples=State(initialValue:examples)
        _current=State(initialValue:item)
        _name=State(initialValue:item?.entry.title ?? "")
        _due=State(initialValue:model.date)
        _epoch=State(initialValue:model.fileSession)
    }
    private var skin:StudioSkin {model.skin}
    private var mine:[PlanTemplate] {model.projects.book.library}
    private var active:Bool {model.fileSession==epoch && model.canUsePersonalUI}
    private var full:Bool {mine.count>=PlanTemplate.limit}
    private var blocked:Bool {model.projects.saveError || model.projects.storageUnavailable || !active}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var failure:String {l("Проверьте название, сроки, место и доступ к проектам.","Check the name, dates, storage and project access.")}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:14) {
                Text(l("Шаблоны","Templates")).font(.planet(22,725))
                if working {ProgressView().controlSize(.small)}
                Spacer()
                if draft==nil {
                    Button(l("Из проекта","From project")){fromProject()}.buttonStyle(EdgeButton())
                        .disabled(blocked || full).help(model.project.title)
                    Button(l("Из файла…","Import…")){read()}.buttonStyle(EdgeButton()).disabled(blocked || full)
                    FlatIcon(symbol:"xmark",label:l("Закрыть","Close")){dismiss()}.keyboardShortcut(.cancelAction)
                }
            }.padding(.horizontal,22).frame(height:61)
            Divider()
            if let editing=Binding($draft) {
                PlanDraftEditor(model:model,draft:editing,cancel:{draft=nil},commit:save)
            } else {
                HStack(spacing:0) {
                    index.frame(width:224).background(skin.rail)
                    Divider()
                    if let current {preview(current)}
                }
            }
        }.frame(width:724,height:504).background(skin.background).disabled(working)
            .interactiveDismissDisabled(draft != nil || working)
            .alert(l("Удалить шаблон?","Delete template?"),isPresented:$remove){
                Button(l("Отмена","Cancel"),role:.cancel){}
                Button(l("Удалить","Delete"),role:.destructive){delete()}
            } message: {Text(l("Проекты на его основе сохранятся.","Projects created from it will stay intact."))}
            .alert(l("Проверили текст?","Have you checked the wording?"),isPresented:$share) {
                Button(l("Отмена","Cancel"),role:.cancel){}
                Button(l("Экспортировать…","Export…")){export()}
            } message:{
                Text(l("JSON содержит название шаблона, задачи, исходные сроки, цвета и избранные инструменты. Файл не зашифрован.",
                       "The unencrypted JSON contains the template name, tasks, original dates, colors and favorite tools."))
            }
            .alert(l("Действие не выполнено","Action unavailable"),isPresented:Binding(get:{issue != nil},set:{if !$0 {issue=nil}})){
                Button("OK"){}
            } message: {Text(issue ?? failure)}
            .onChange(of:model.suspended){_,value in if value {dismiss()}}
    }
    private var index:some View {
        VStack(alignment:.leading,spacing:9) {
            TextField(l("Найти шаблон","Find a template"),text:$search).textFieldStyle(.roundedBorder)
                .onChange(of:search){_,s in if s.count>100 {search=String(s.prefix(100))}}
                .padding(.horizontal,14)
            ScrollView {
                VStack(alignment:.leading,spacing:3) {
                    section(l("Мои","Mine")+"   \(mine.count) / \(PlanTemplate.limit)",items:mine)
                    section(l("Готовые планы","Included plans"),items:examples)
                }.padding(.horizontal,10)
            }.scrollBounceBehavior(.basedOnSize)
        }.padding(.top,16)
    }
    private func section(_ title:String,items:[PlanTemplate])->some View {
        let visible=items.filter {search.isEmpty || $0.entry.title.localizedStandardContains(search)}
        return VStack(alignment:.leading,spacing:1) {
            Text(title).font(.planet(12.5,650)).foregroundStyle(skin.muted).padding(.leading,9).padding(.vertical,7)
            if visible.isEmpty {
                Text(items.isEmpty ? l("Сохраните задачи через «Из проекта».","Use From project to save your tasks."):l("Нет совпадений","No matches"))
                    .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
                    .padding(.horizontal,9).padding(.bottom,5)
            }
            ForEach(visible) {item in
                let selected=item.id==current?.id
                Button{select(item)} label:{
                    HStack(spacing:9) {
                        Circle().fill(Color(hex:item.entry.tag.rawValue)).frame(width:7,height:7)
                        Text(item.entry.title).font(.planet(13,selected ? 675:500)).lineLimit(1)
                        Spacer(minLength:0)
                        if selected {Image(systemName:"chevron.right").font(.caption2)}
                    }.foregroundStyle(selected ? .white:skin.muted).padding(.horizontal,9).frame(height:31)
                        .background(selected ? Color.white.opacity(0.07):.clear).contentShape(Rectangle())
                }.help(item.entry.title).buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
            }
        }
    }
    private func preview(_ template:PlanTemplate)->some View {
        let local=mine.contains(template)
        let entry=template.entry
        let capacity=model.projects.book.list.count>=32
        let first=entry.firstDate
        let possible=entry.tasks.compactMap(\.due).max().map {
            !shift || ProjectPacket.rebased($0,first:first ?? $0,to:PlanDay(due)) != nil
        } ?? true
        return VStack(alignment:.leading,spacing:13) {
            HStack(spacing:10) {
                Text(entry.title).font(.planet(19,725)).lineLimit(1).help(entry.title)
                Spacer(minLength:4)
                if local {
                    FlatIcon(symbol:"pencil",label:l("Изменить шаблон","Edit template")){draft=PlanDraft(template,original:template)}
                        .disabled(blocked)
                }
                FlatIcon(symbol:"plus.square.on.square",label:l("Создать копию","Make a copy")) {
                    draft=PlanDraft(template,copySuffix:l(" · копия"," · copy"))
                }.disabled(blocked || full)
                FlatIcon(symbol:"square.and.arrow.up",label:l("Поделиться шаблоном","Share template")){share=true}
                if local {FlatIcon(symbol:"trash",label:l("Удалить","Delete")){remove=true}.disabled(blocked)}
            }
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if entry.tasks.isEmpty {Text(l("Нет задач","No tasks")).foregroundStyle(skin.muted)}
                    ForEach(entry.tasks.indices,id:\.self){i in
                        let step=entry.tasks[i]
                        HStack(alignment:.firstTextBaseline,spacing:11) {
                            Text(String(format:"%02d",i+1)).font(.figures(12)).foregroundStyle(skin.muted)
                            Text(step.title).font(.planet(13.5)).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:3)
                            if let day=step.due {
                                let date=shift ? ProjectPacket.rebased(day,first:first ?? day,to:PlanDay(due)):day
                                Text(date?.label(ru:model.ru,relativeTo:PlanDay(model.date)) ?? "—")
                                    .font(.planet(12)).foregroundStyle(shift ? skin.accent:skin.muted).fixedSize()
                            }
                        }
                    }
                    if !entry.palette.isEmpty {
                        HStack(spacing:5) {
                            ForEach(entry.palette,id:\.self){color in
                                Circle().fill(Color(hex:color)).frame(width:12,height:12).accessibilityLabel(Swatch.hex(color))
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.id(template.id)
            Divider()
            TextField(l("Название нового проекта","New project name"),text:$name).textFieldStyle(.roundedBorder)
                .onChange(of:name){_,s in if s.count>80 || s.utf8.count>640 {name=CleanInput.title(s)}}
            if first != nil {
                HStack {
                    Toggle(l("Сдвинуть первый срок на","Set first deadline to"),isOn:$shift).toggleStyle(.checkbox)
                    Spacer()
                    PlanDateField(model:model,date:$due).disabled(!shift)
                }
            }
            Text(capacity ? l("В книге уже 32 проекта.","The book already holds 32 projects."):
                 !possible ? l("Выберите более ранний срок.","Choose an earlier date."):
                 full ? l("В библиотеке 24 шаблона. Для нового освободите место.","The library is full. Remove one to add a new template."):
                 l("Откроется новый проект без файлов и заметок.","A fresh project will open without files or notes."))
                .font(.planet(12.5)).foregroundStyle(capacity || !possible ? skin.accent:skin.muted)
                .fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(l("Создать проект","Create project")) {
                    guard active,model.addPortable(entry,name:name,restart:true,first:shift ? PlanDay(due):nil) else {issue=failure;return}
                    dismiss()
                }.buttonStyle(EdgeButton(tint:skin.accent,large:true)).keyboardShortcut(.defaultAction)
                    .disabled(capacity || blocked || !possible || CleanInput.title(name).isEmpty)
            }
        }.padding(21).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private func select(_ item:PlanTemplate?) {
        current=item
        name=item?.entry.title ?? ""
        shift=false;due=model.date
    }
    private func fromProject() {
        guard let item=PlanTemplate(model.project,as:model.project.title) else {issue=failure;return}
        draft=PlanDraft(item)
    }
    private func save(_ item:PlanTemplate,original:PlanTemplate?) {
        guard active,model.store(item,replacing:original) else {issue=failure;return}
        draft=nil;search="";select(item)
    }
    private func delete() {
        guard active,let current,model.projects.update({$0.deleteTemplate(current)}) else {issue=failure;return}
        model.projects.flush()
        if model.projects.saveError {issue=failure}
        select(mine.first ?? examples.first)
    }
    private func export() {
        guard active,let data=current?.packet.encode() else {issue=failure;return}
        dismiss()
        Task { @MainActor in
            await Task.yield()
            guard active else {return}
            model.saveAs(data,name:"YSKlanet-Plan",ext:"json")
        }
    }
    private func read() {
        guard active,!working else {return}
        model.selectLocal(types:[.json]){grant in
            guard active,!working,model.deskSheet == .library,draft==nil else {grant.close();return}
            let url=grant.url
            working=true
            Task {
                let item=await Task.detached(priority:.userInitiated){()->PlanTemplate? in
                    guard StudioFile.component(url.lastPathComponent,allowed:["json"]),LocalNode.at(url)?.safeDocument==true else {return nil}
                    return PlanTemplate.imported(BoundedRead.bytes(url,limit:PlanTemplate.maxBytes))
                }.value
                grant.close()
                working=false
                guard active,model.deskSheet == .library else {return}
                guard let item,item.entry.tools?.allSatisfy({StationLink(rawValue:$0) != nil}) != false else {
                    issue=l("Выберите исходный JSON одного шаблона. Копии с личными заметками открываются через «Повторить проект».",
                            "Select one original plan JSON. Use Reuse a project for personal backups.")
                    return
                }
                draft=PlanDraft(item)
            }
        }
    }
}

private struct PlanDateField:View {
    let model:EdgeModel
    @Binding var date:Date
    var body:some View {
        DatePicker(model.l("Срок","Due date"),selection:$date,in:Agenda.range,displayedComponents:.date)
            .datePickerStyle(.field).labelsHidden().fixedSize()
            .environment(\.calendar,Calendar(identifier:.gregorian))
            .environment(\.locale,Locale(identifier:model.l("ru_RU","en_US")))
    }
}

struct PlanDraft {
    struct Line:Identifiable {
        let id=UUID()
        var text:String
        var due:PlanDay?
    }
    let source:PlanTemplate
    let original:PlanTemplate?
    var name:String
    var tag:TagColor
    var lines:[Line]
    init(_ value:PlanTemplate,original:PlanTemplate?=nil,copySuffix:String="") {
        self.original=original
        self.source=value
        self.name=String(value.entry.title.prefix(80-copySuffix.count))+copySuffix
        self.tag=value.entry.tag
        self.lines=value.entry.tasks.map{Line(text:$0.title,due:$0.due)}
    }
    var ready:Bool {
        !CleanInput.title(name).isEmpty && !lines.isEmpty && lines.count<=120 &&
        lines.allSatisfy{!CleanInput.title($0.text,max:240).isEmpty}
    }
    func make()->PlanTemplate? {
        guard ready else {return nil}
        var entry=source.entry
        entry.title=CleanInput.title(name)
        entry.tag=tag
        entry.tasks=lines.map{.init(title:CleanInput.title($0.text,max:240),done:false,due:$0.due)}
        return PlanTemplate(entry:entry,id:original?.id ?? UUID())
    }
    mutating func move(_ id:UUID,by offset:Int) {
        guard let i=lines.firstIndex(where:{$0.id==id}),(-1...1).contains(offset),lines.indices.contains(i+offset) else {return}
        lines.swapAt(i,i+offset)
    }
}

private struct PlanDraftEditor:View {
    let model:EdgeModel
    @Binding var draft:PlanDraft
    var cancel:()->Void
    var commit:(PlanTemplate,PlanTemplate?)->Void
    @State private var newLine=""
    @FocusState private var focus:Bool
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:11) {
                TextField(l("Название шаблона","Template name"),text:$draft.name)
                    .textFieldStyle(.roundedBorder).font(.planet(16,650))
                    .onChange(of:draft.name){_,s in if s.count>80 || s.utf8.count>640 {draft.name=CleanInput.title(s)}}
                ForEach(TagColor.allCases,id:\.self){tag in
                    Button {draft.tag=tag} label:{
                        Circle().fill(Color(hex:tag.rawValue)).frame(width:17,height:17)
                            .overlay {if draft.tag==tag {Image(systemName:"checkmark").font(.caption2.bold()).foregroundStyle(.black)}}
                            .frame(width:23,height:25).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(Swatch.hex(tag.rawValue))
                        .accessibilityAddTraits(draft.tag==tag ? .isSelected:[])
                }
            }
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:4) {
                        ForEach($draft.lines) { $line in
                            field($line).id(line.id)
                        }
                    }
                }
                HStack {
                    TextField(l("Добавить задачу и нажать ↩","Add a task and press ↩"),text:$newLine)
                        .textFieldStyle(.roundedBorder).focused($focus)
                        .onChange(of:newLine){_,s in if s.count>240 || s.utf8.count>1920 {newLine=CleanInput.title(s,max:240)}}
                        .onSubmit {append(reader)}
                    FlatIcon(symbol:"plus",label:l("Добавить задачу","Add task"),color:skin.accent){append(reader)}
                        .disabled(CleanInput.title(newLine,max:240).isEmpty)
                    Text("\(draft.lines.count) / 120").font(.figures(12)).foregroundStyle(skin.muted)
                }.disabled(draft.lines.count>=120)
            }
            Divider()
            HStack(spacing:12) {
                Text(l("Останутся задачи, даты, цвета и избранное. Проверьте текст перед обменом.",
                       "Only tasks, dates, colors and favorites stay. Review all text before sharing."))
                    .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                Button(l("Отмена","Cancel")){cancel()}.buttonStyle(EdgeButton()).keyboardShortcut(.cancelAction)
                Button(l("Сохранить шаблон","Save template")) {
                    if let item=draft.make() {
                        if draft.original==item {cancel()} else {commit(item,draft.original)}
                    }
                }.buttonStyle(EdgeButton(tint:skin.accent)).disabled(!draft.ready || !newLine.isEmpty)
                    .help(l("Чтобы включить новую задачу в план, нажмите ↩.","Press ↩ to add the new task before saving."))
            }
        }.padding(21)
    }
    private func append(_ reader:ScrollViewProxy) {
        let title=CleanInput.title(newLine,max:240)
        guard !title.isEmpty,draft.lines.count<120 else {return}
        let item=PlanDraft.Line(text:title)
        draft.lines.append(item)
        newLine=""
        focus=true
        DispatchQueue.main.async {reader.scrollTo(item.id,anchor:.bottom)}
    }
    private func field(_ line:Binding<PlanDraft.Line>)->some View {
        let id=line.wrappedValue.id
        return HStack(spacing:5) {
            TextField(l("Задача","Task"),text:line.text).textFieldStyle(.roundedBorder)
                .onChange(of:line.wrappedValue.text){_,s in
                    if s.count>240 || s.utf8.count>1920 {line.wrappedValue.text=CleanInput.title(s,max:240)}
                }
            if line.wrappedValue.due != nil {
                PlanDateField(model:model,date:Binding(get:{line.wrappedValue.due?.date() ?? model.date},
                                                      set:{line.wrappedValue.due=PlanDay($0)}))
            }
            FlatIcon(symbol:line.wrappedValue.due==nil ? "calendar.badge.plus":"calendar.badge.minus",
                     label:line.wrappedValue.due==nil ? l("Добавить срок","Set a date"):l("Убрать срок","Remove date")){
                line.wrappedValue.due=line.wrappedValue.due==nil ? PlanDay(model.date):nil
            }
            FlatIcon(symbol:"chevron.up",label:l("Выше","Move up")) {draft.move(id,by:-1)}.disabled(draft.lines.first?.id==id)
            FlatIcon(symbol:"chevron.down",label:l("Ниже","Move down")) {draft.move(id,by:1)}.disabled(draft.lines.last?.id==id)
            FlatIcon(symbol:"minus.circle",label:l("Убрать из шаблона","Remove from plan")){draft.lines.removeAll{$0.id==id}}
        }.padding(.trailing,4).frame(height:30)
    }
}
