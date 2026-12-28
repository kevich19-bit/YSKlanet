import SwiftUI

struct DeskDialog: View {
    @Bindable var model: EdgeModel
    let mode: DeskSheet
    @State private var name = ""
    @State private var value = ""
    @State private var removeTracking = true
    @State private var selected = ProjectKind.empty
    @State private var color = TagColor.orange
    @State private var deleteProject: WorkProject?
    @State private var hasDue=false
    @State private var due=Date()
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        switch mode {
        case .library:model.l("Шаблоны","Templates")
        case .welcome:model.l("Начало работы","Getting started")
        case .resume:model.l("Продолжить работу","Resume work")
        case .editors:model.l("Редакторы","Editors")
        case .profiles:model.l("Автопрофили","App profiles")
        case .identity:model.l("Шрифт и знак","Type and mark")
        case .newProject: model.l("Новый проект", "New project")
        case .rename: model.l("Название и цвет","Name and color")
        case .archive: model.l("Архив проектов","Archived projects")
        case .editTask: model.l("Изменить задачу", "Edit task")
        case .transfer:model.l("Повторить проект","Reuse a project")
        case .agenda:model.l("План проектов","Project schedule")
        case .link: model.l("Добавить ссылку","Add link")
        case .snippet: model.l("Новый фрагмент","New snippet")
        case .editMaterial: model.l("Изменить материал","Edit item")
        case .palette: model.l("Поиск и команды","Search and commands")
        case .openPins: model.l("Открыть набор", "Open set")
        }
    }

    private var editing: Material? {
        guard case .editMaterial(let id) = mode else { return nil }
        return model.project.shelf.first { $0.id == id }
    }

    private var action: String {
        switch mode {
        case .newProject: model.l("Создать","Create")
        case .link, .snippet: model.l("Добавить","Add")
        case .openPins: model.l("Открыть","Open")
        case .archive: model.l("Готово", "Done")
        default: model.l("Сохранить","Save")
        }
    }

    private var isLink: Bool { mode == .link || editing?.kind == .web }
    private var web: URL? { CleanInput.web(value,clean:removeTracking) }
    private var canSave: Bool {
        let hasName = !CleanInput.title(name).isEmpty
        switch mode {
        case .newProject: return hasName && model.projects.book.list.count < 32
        case .rename: return hasName
        case .archive: return true
        case .editTask: return !CleanInput.title(name, max:240).isEmpty && name.count <= 240
        case .link,.snippet,.editMaterial:
            return isLink ? web != nil : hasName && value.utf8.count <= 8192 && !value.isEmpty
        case .palette,.agenda,.transfer,.identity,.profiles,.editors,.resume,.welcome,.library: return false
        case .openPins: return !model.project.pins.isEmpty
        }
    }

    var body: some View {
        Group {
            if mode == .palette {
                CommandPalette(model:model)
            } else if mode == .library {
                PlanLibrary(model:model)
            } else if mode == .welcome {
                WelcomeDesk(model:model)
            } else if mode == .resume {
                ResumeDesk(model:model)
            } else if mode == .editors {
                EditorDesk(model:model)
            } else if mode == .profiles {
                ProfileDesk(model:model)
            } else if mode == .identity {
                IdentityDesk(model:model)
            } else if case .transfer(let recovery)=mode {
                ProjectTransfer(model:model,recovery:recovery)
            } else if case .agenda(let selected)=mode {
                Agenda(model:model,selected:selected)
            } else {
                VStack(alignment:.leading,spacing:18) {
                    Text(title).font(.planet(22,725)).tracking(-0.4)
                    switch mode {
                    case .newProject,.rename: projectFields
                    case .editTask:
                        field(model.l("Задача","Task"))
                        HStack(spacing:11) {
                            Toggle(model.l("Срок","Due date"),isOn:$hasDue).toggleStyle(.checkbox)
                            Spacer()
                            Button(model.l("Завтра","Tomorrow")){
                                due=PlanDay(model.date).plus(1)?.date() ?? model.date;hasDue=true
                            }.buttonStyle(EdgeButton())
                            DatePicker(model.l("Дата","Date"),selection:$due,in:Agenda.range,displayedComponents:.date)
                                .labelsHidden().datePickerStyle(.field).fixedSize().disabled(!hasDue)
                                .environment(\.calendar,Calendar(identifier:.gregorian))
                        }
                    case .archive: archive
                    case .link,.snippet,.editMaterial: materialFields
                    case .openPins: launch
                    case .palette,.agenda,.transfer,.identity,.profiles,.editors,.resume,.welcome,.library: EmptyView()
                    }
                    HStack {
                        Spacer()
                        if mode != .archive {
                            Button(model.l("Отмена","Cancel")) { dismiss() }
                                .buttonStyle(EdgeButton(large:true)).keyboardShortcut(.cancelAction)
                        }
                        Button(action) { commit() }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
                            .disabled(!canSave).keyboardShortcut(.defaultAction)
                    }.padding(.top, 4)
                }.padding(26).frame(width: 472)
                    .onAppear(perform: load)
            }
        }.background(model.skin.background).tint(model.skin.accent).foregroundStyle(.white)
            .alert(model.l("Удалить проект насовсем?", "Delete project permanently?"),isPresented:Binding(
                get:{ deleteProject != nil },set:{ if !$0 { deleteProject = nil } }),presenting:deleteProject) { item in
                Button(model.l("Отмена","Cancel"),role:.cancel) {}
                Button(model.l("Удалить","Delete"),role:.destructive) {
                    model.projects.update { $0.list.removeAll { $0.archived && $0.id == item.id } }
                }
            } message: { item in
                Text(model.l("«\(item.title)» и его заметки будут удалены. Файлы в Finder останутся.",
                             "“\(item.title)” and its notes will be deleted. Finder files will be kept."))
            }
    }

    private func field(_ placeholder: String) -> some View {
        TextField(placeholder,text:$name).textFieldStyle(.plain).font(.planet(15,500))
            .padding(11).background(model.skin.surface,in:RoundedRectangle(cornerRadius:7)).focused($focused)
            .onSubmit { if canSave { commit() } }
    }

    @ViewBuilder private var projectFields: some View {
        field(model.l("Название проекта","Project name"))
        HStack(spacing:14) {
            ForEach(TagColor.allCases,id:\.self) { tag in
                Button { color = tag } label: {
                    Circle().fill(Color(hex:tag.rawValue)).frame(width:23,height:23)
                        .overlay { if tag == color { Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(model.skin.ink) } }
                }.buttonStyle(.plain).accessibilityLabel(colorName(tag)).accessibilityAddTraits(tag == color ? .isSelected : [])
            }
        }
        if mode == .newProject {
            Picker(model.l("План","Plan"),selection:$selected) {
                ForEach(ProjectKind.allCases,id:\.self) { kind in
                    Label(kind.name(model.prefs.language),systemImage:kind.symbol).tag(kind)
                }
            }
            if selected != .empty {
                Text(selected.steps(model.prefs.language).joined(separator:"  ·  "))
                    .foregroundStyle(model.skin.muted).fixedSize(horizontal:false, vertical:true)
            }
            if model.projects.book.list.count >= 32 {
                Text(model.l("Достигнут предел в 32 проекта. Проверьте архив.","32 projects limit reached. Review your archive."))
            }
        }
    }

    private func colorName(_ tag: TagColor) -> String {
        switch tag {
        case .orange: model.l("Оранжевый","Orange")
        case .ice: model.l("Голубой","Blue")
        case .teal: model.l("Бирюзовый","Teal")
        case .gold: model.l("Золотой","Gold")
        case .rose: model.l("Розовый","Pink")
        case .lilac: model.l("Сиреневый","Lilac")
        }
    }

    @ViewBuilder private var materialFields: some View {
        field(isLink ? model.l("Название, по желанию","Optional name") : model.l("Название","Name"))
        if isLink {
            TextField("https://",text:$value).textFieldStyle(.plain).padding(11).background(model.skin.surface,in:RoundedRectangle(cornerRadius:7))
                .onSubmit { if canSave { commit() } }
            Toggle(model.l("Убрать UTM, gclid и другие метки", "Remove UTM, gclid and other trackers"),isOn:$removeTracking)
            Text(web?.absoluteString ?? model.l("Укажите ссылку HTTPS без логина и пароля.", "Enter an HTTPS link without credentials."))
                .font(.planet(12,500)).foregroundStyle(model.skin.muted).lineLimit(4).textSelection(.enabled)
        } else {
            TextEditor(text:$value).scrollContentBackground(.hidden).font(.planet(14,500))
                .padding(10).background(model.skin.surface,in:RoundedRectangle(cornerRadius:7)).frame(height:122)
                .accessibilityLabel(model.l("Текст фрагмента","Snippet text"))
            HStack {
                ForEach(["{project}","{task}","{date}","{time}"],id:\.self) { token in
                    Button(token) { value += token }.buttonStyle(EdgeButton())
                }
            }
            Text(value.utf8.count > 8192 ? model.l("Лимит фрагмента 8 КБ", "Snippet limit is 8 KB") :
                model.l("При копировании подставятся проект, следующая задача, дата и время.",
                        "Copy to fill in the project, next task, date and time."))
                .font(.planet(12,500)).foregroundStyle(model.skin.muted).fixedSize(horizontal:false,vertical:true)
        }
    }

    @ViewBuilder private var archive: some View {
        let list = model.projects.book.list.filter(\.archived)
        if list.isEmpty { Text(model.l("В архиве пока нет проектов.", "No archived projects.")).foregroundStyle(model.skin.muted) }
        else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(list) { item in
                        HStack {
                            Circle().fill(Color(hex:item.color.rawValue)).frame(width:9,height:9)
                            Text(item.title).lineLimit(1)
                            Spacer()
                            Button(model.l("Вернуть","Restore")) {
                                model.editProjects { $0.restore(item.id) }
                                model.page = .desk
                                dismiss()
                            }.buttonStyle(EdgeButton())
                            FlatIcon(symbol:"trash",label:model.l("Удалить","Delete")) { deleteProject = item }
                        }
                    }
                }
            }.frame(maxHeight: 250).scrollBounceBehavior(.basedOnSize)
        }
    }

    private var launch: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(model.l("Откроются закреплённые материалы проекта «\(model.project.title)».",
                         "This will open pinned items for “\(model.project.title)”."))
                .foregroundStyle(model.skin.muted).fixedSize(horizontal:false,vertical:true)
            ForEach(model.project.pins) { item in
                Label(item.kind == .web ? item.content : item.title,systemImage:item.kind.symbol).lineLimit(2)
            }
        }
    }

    private func load() {
        switch mode {
        case .rename:
            name = model.project.title
            color = model.project.color
        case .newProject:
            color = TagColor.allCases[model.projects.book.list.count % TagColor.allCases.count]
        case .editTask(let id):
            let task=model.project.steps.first{$0.id==id}
            name=task?.title ?? ""
            due=task?.due?.date() ?? model.date
            hasDue=task?.due != nil
        case .editMaterial: name = editing?.title ?? ""; value = editing?.content ?? ""; removeTracking = false
        default: break
        }
        focused = true
    }

    private func commit() {
        guard canSave else { return }
        let title = CleanInput.title(name)
        switch mode {
        case .newProject:
            model.editProjects { $0.create(title, color:color, kind:selected, lang:model.prefs.language) }
            model.page = .desk
        case .rename: model.projects.edit { $0.title = title; $0.color = color }
        case .editTask(let id):
            model.projects.edit { p in
                if let i = p.steps.firstIndex(where:{ $0.id == id }) {
                    p.steps[i].title = CleanInput.title(name,max:240)
                    p.lastStep=id
                    p.steps[i].due=hasDue ? PlanDay(due):nil
                }
            }
        case .link,.snippet,.editMaterial:
            let material = Material(id: editing?.id ?? UUID(),kind:isLink ? .web : .snippet,
                                    title:title.isEmpty ? CleanInput.title(web?.host ?? "", max:160) : title,
                                    content:isLink ? (web?.absoluteString ?? "") : value, pinned:editing?.pinned ?? false)
            guard material.valid, model.projects.edit(nil, { p in
                if let i = p.shelf.firstIndex(where:{ $0.id == material.id }) { p.shelf[i] = material }
                else { p.shelf.append(material) }
            }) || editing == material else { return }
        case .openPins:
            let items = model.project.pins
            dismiss()
            for item in items { model.useMaterial(item) }
            return
        case .archive,.palette,.agenda,.transfer,.identity,.profiles,.editors,.resume,.welcome,.library: break
        }
        dismiss()
    }
}
