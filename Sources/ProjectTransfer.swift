import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension EdgeModel {
    func openProjectTransfer(recovery:Bool=false) {
        guard deskSheet==nil,canUsePersonalUI,!projects.storageUnavailable else {return}
        openDesk(.transfer(recovery))
    }
    @discardableResult
    func addPortable(_ entry:ProjectPacket.Entry,name:String,restart:Bool,first:PlanDay?)->Bool {
        guard canUsePersonalUI,!projects.storageUnavailable,!projects.saveError,projects.book.list.count<32,
              entry.valid,let imported=entry.make(name:CleanInput.title(name),restart:restart,firstDeadline:first),
              imported.favoriteTools?.allSatisfy({StationLink(rawValue:$0) != nil}) != false else {return false}
        editProjects {book in
            book.list.append(imported)
            book.active=imported.id
        }
        return project.id==imported.id
    }
}

struct ProjectTransfer:View {
    enum Mode:Hashable {case duplicate,save,load}
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode:Mode
    @State private var source:ProjectPacket
    @State private var input:ProjectPacket?
    @State private var selected=0
    @State private var name=""
    @State private var shift=false
    @State private var date:Date
    @State private var restart=true
    @State private var notes=false
    @State private var confirm=false
    @State private var working=false
    @State private var failed=false
    @State private var epoch:UUID
    init(model:EdgeModel,recovery:Bool=false) {
        self.model=model
        _source=State(initialValue:ProjectPacket([model.project],form:.plan))
        _name=State(initialValue:Self.copyName(model.project.title,ru:model.ru))
        _mode=State(initialValue:recovery ? .save:.duplicate)
        _notes=State(initialValue:recovery)
        _epoch=State(initialValue:model.fileSession)
        _date=State(initialValue:model.date)
    }
    private static func copyName(_ title:String,ru:Bool)->String {
        CleanInput.title(String(title.prefix(68))+(ru ? " · Копия":" · Copy"))
    }
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var skin:StudioSkin {model.skin}
    private var item:ProjectPacket.Entry? {
        if mode == .load {
            guard let input,input.entries.indices.contains(selected) else {return nil}
            return input.entries[selected]
        }
        return source.entries.first
    }
    private var full:Bool {model.projects.book.list.count>=32}
    private var active:Bool {model.fileSession==epoch && model.canUsePersonalUI}
    private var canStart:Bool {
        guard !working,active else {return false}
        if mode == .save {return true}
        guard let item,!full,!model.projects.saveError,!CleanInput.title(name).isEmpty else {return false}
        if shift,let first=item.firstDate,let last=item.tasks.compactMap(\.due).max() {
            return ProjectPacket.rebased(last,first:first,to:PlanDay(date)) != nil
        }
        return true
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:11) {
                Image(systemName:"square.on.square").font(.system(size:18)).foregroundStyle(skin.accent)
                Text(l("Повторить проект","Reuse a project")).font(.planet(21,750))
                Spacer()
                if working {ProgressView().controlSize(.small)}
            }
            Picker(l("Действие","Action"),selection:$mode){
                Text(l("Новая копия","Duplicate")).tag(Mode.duplicate)
                Text(l("Сохранить в файл","Save to file")).tag(Mode.save)
                Text(l("Из файла","From file")).tag(Mode.load)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:.infinity).disabled(working)
                .onChange(of:mode){_,_ in updateSelection()}
            if mode == .save {
                exportOptions
            } else {
                if mode == .load {importOptions}
                if let item {preview(item)}
                if full || model.projects.saveError {
                    Text(full ? l("Достигнут предел в 32 проекта.","The limit of 32 projects has been reached."):
                            l("Сначала устраните ошибку сохранения.","Resolve the save error first."))
                        .foregroundStyle(skin.accent)
                }
            }
            Text(l("Полка, приложения, оформление и доступ к файлам остаются на этом Mac.",
                   "Materials, apps, appearance and file access stay on this Mac."))
                .foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:10) {
                Spacer()
                Button(l("Отмена","Cancel")){dismiss()}.buttonStyle(EdgeButton()).keyboardShortcut(.cancelAction)
                Button(mode == .save ? l("Выбрать место…","Save as…"):l("Создать проект","Create project")){
                    if mode == .save {confirm=true} else {create()}
                }.buttonStyle(EdgeButton(tint:skin.accent)).keyboardShortcut(.defaultAction).disabled(!canStart)
            }
        }.font(.planet(13,525)).padding(23).frame(width:530)
            .background(skin.background).foregroundStyle(.white).tint(skin.accent)
            .alert(l("Сохранить открытый текст?","Save unencrypted text?"),isPresented:$confirm) {
                Button(l("Отмена","Cancel"),role:.cancel){}
                Button(l("Выбрать место…","Choose folder…")){save()}
            } message: {
                Text(notes ? l("Файл содержит заметки и названия задач из всех проектов, включая архив. Выберите личную папку.","Includes notes and task titles from all projects, including archived ones. Choose a private folder."):
                        l("В JSON попадут название, формулировки задач, даты, цвета и набор инструментов. Проверьте текст перед отправкой.","JSON includes the name, task text, dates, colors and tool choices. Review it before sharing."))
            }
            .alert(l("Не удалось перенести план","Could not transfer the plan"),isPresented:$failed) {
                Button("OK"){}
            } message:{
                Text(l("Нужен исходный JSON из YSKlanet и корректные сроки. Существующие проекты сохранены.",
                       "Use the original JSON from YSKlanet with valid deadlines. Existing projects are preserved."))
            }
    }
    private var exportOptions:some View {
        VStack(alignment:.leading,spacing:13) {
            Toggle(l("Задачи и заметки всех проектов","Tasks and notes from all projects"),isOn:$notes)
                .toggleStyle(.switch).font(.planet(14,650))
            if notes {
                Label(l("Проектов","Projects")+" · \(model.projects.book.list.count)",systemImage:"text.book.closed")
                Text(l("Включая архив, выполненные задачи, заметки и время работы. При импорте можно выбрать один проект и сохранить его отдельно.",
                       "Includes archived projects, completion, notes and focus time. Import one project at a time into a separate copy."))
            } else {
                Label(model.project.title,systemImage:"list.bullet").lineLimit(1)
                Text(l("Шаблон текущего проекта с задачами и сроками. История работы и заметки исключены.",
                       "A reusable project plan including tasks and deadlines. Notes and history are excluded."))
            }
        }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
            .padding(15).background(skin.surface,in:RoundedRectangle(cornerRadius:11))
    }
    private var importOptions:some View {
        HStack {
            Button(l("Открыть JSON…","Open JSON…")){read()}.buttonStyle(EdgeButton()).disabled(working || !active)
            if let input,input.entries.count>1 {
                Picker(l("Проект","Project"),selection:$selected) {
                    ForEach(input.entries.indices,id:\.self){index in
                        Text("\(index+1) · "+input.entries[index].title).tag(index)
                    }
                }.labelsHidden().onChange(of:selected){_,_ in updateSelection()}
            } else {Spacer()}
        }
    }
    private func preview(_ item:ProjectPacket.Entry)->some View {
        let earliest=item.firstDate
        let target=PlanDay(date)
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Circle().fill(Color(hex:item.tag.rawValue)).frame(width:9,height:9)
                Text(item.title).font(.planet(15,700)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Label("\(item.tasks.count)",systemImage:"checklist").font(.figures(13,600))
                if let tools=item.tools {Label("\(tools.count)",systemImage:"star").font(.figures(13,600))}
            }
            if !item.tasks.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        ForEach(item.tasks.indices,id:\.self){i in
                            let task=item.tasks[i]
                            HStack {
                                Image(systemName:(!restart && task.done) ? "checkmark.circle.fill":"circle")
                                Text(task.title).lineLimit(1).help(task.title)
                                Spacer()
                                if let due=task.due {
                                    let day=shift ? ProjectPacket.rebased(due,first:earliest ?? due,to:target):due
                                    Text(day?.label(ru:model.ru,relativeTo:PlanDay(model.date)) ?? "—")
                                        .lineLimit(1).font(.planet(12)).foregroundStyle(shift ? skin.accent:skin.muted)
                                }
                            }.frame(height:24)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:min(144,CGFloat(item.tasks.count)*24)).foregroundStyle(skin.muted)
            }
            TextField(l("Название новой копии","New copy name"),text:$name).textFieldStyle(.roundedBorder)
                .onChange(of:name){_,value in if value.utf8.count>640 {name=CleanInput.title(value)}}
            if item.firstDate != nil {
                HStack {
                    Toggle(l("Сдвинуть первый срок на","Set first deadline to"),isOn:$shift).toggleStyle(.checkbox)
                    Spacer()
                    DatePicker(l("Первый срок","First deadline"),selection:$date,in:Agenda.range,displayedComponents:.date)
                        .labelsHidden().datePickerStyle(.field).fixedSize().disabled(!shift)
                        .environment(\.calendar,Calendar(identifier:.gregorian))
                }
            }
            if mode == .load && input?.form == .notes {
                Toggle(l("Начать заново без заметок и прогресса","Restart without notes and progress"),isOn:$restart)
                    .toggleStyle(.checkbox)
            }
        }.padding(15).background(skin.surface,in:RoundedRectangle(cornerRadius:11))
    }
    private func updateSelection() {
        name=Self.copyName(item?.title ?? "",ru:model.ru)
        restart=mode != .load || input?.form != .notes
        shift=false
    }
    private func create() {
        guard canStart,let item,model.addPortable(item,name:name,restart:restart,first:shift ? PlanDay(date):nil) else {failed=true;return}
        dismiss()
        model.flash(l("Создана отдельная копия","Separate copy created"))
    }
    private func save() {
        guard canStart else {return}
        let packet=notes ? ProjectPacket(model.projects.book.list,form:.notes):source
        working=true
        Task {
            let data=await Task.detached(priority:.userInitiated){packet.encode()}.value
            working=false
            guard case .transfer=model.deskSheet,active,let data else {failed=true;return}
            dismiss()
            Task { @MainActor in
                await Task.yield()
                guard active else {return}
                model.saveAs(data,name:packet.form == .plan ? "YSKlanet-Plan":"YSKlanet-Notes",ext:"json")
            }
        }
    }
    private func read() {
        guard active else {return}
        model.selectLocal(types:[.json]){grant in
            guard active,!working,case .transfer=model.deskSheet else {grant.close();return}
            let url=grant.url
            working=true
            input=nil
            Task {
                let packet=await Task.detached(priority:.userInitiated){()->ProjectPacket? in
                    guard StudioFile.component(url.lastPathComponent,allowed:["json"]),LocalNode.at(url)?.safeDocument==true else {return nil}
                    return ProjectPacket.decode(BoundedRead.bytes(url,limit:ProjectBook.maxBytes))
                }.value
                grant.close()
                working=false
                guard case .transfer=model.deskSheet,active,let packet else {failed=true;return}
                input=packet
                selected=0
                updateSelection()
            }
        }
    }
}
