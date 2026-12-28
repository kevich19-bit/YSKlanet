import SwiftUI

extension EdgeModel {
    func openAgenda(_ date:PlanDay?=nil) {
        guard deskSheet==nil,!suspended,!projects.storageUnavailable else {return}
        openDesk(.agenda(date))
    }
    func schedule(_ task:UUID,for project:UUID,on date:PlanDay?) {
        guard date?.valid != false else {return}
        projects.edit(project) {p in
            guard let index=p.steps.firstIndex(where:{$0.id==task}) else {return}
            p.steps[index].due=date
            p.lastStep=task
        }
    }
}

struct Agenda:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var date:Date
    @State private var period:AgendaPeriod
    @State private var projectOnly=false
    @State private var includeDone=false
    @State private var draft=""
    @State private var confirmExport=false
    @State private var pendingExport:[PlanItem]=[]
    @State private var failed=false
    @State private var exporting=false
    init(model:EdgeModel,selected:PlanDay?) {
        self.model=model
        _date=State(initialValue:selected?.date() ?? model.date)
        _period=State(initialValue:selected==nil ? .week:.day)
    }
    private var skin:StudioSkin {model.skin}
    private var today:PlanDay {PlanDay(model.date)}
    private var day:PlanDay {PlanDay(date)}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var collection:[PlanItem] {
        model.projects.book.plan(period,from:day,today:today,project:projectOnly ? model.project.id:nil,includeDone:includeDone)
    }
    private func add() {
        let when=day
        if model.projects.edit(nil,{ $0.add(draft,due:when) }) {
            draft=""
            if period == .late || period == .all {period = .day}
        } else {failed=true}
    }
    var body:some View {
        let values=collection
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:13) {
                Image(systemName:"calendar").foregroundStyle(skin.accent).font(.system(size:20))
                Text(l("План проектов","Project schedule")).font(.planet(21,750))
                Text(String(values.count)).font(.figures(13,575)).foregroundStyle(skin.muted)
                Spacer()
                Button(l("Готово","Done")){dismiss()}.buttonStyle(EdgeButton()).keyboardShortcut(.cancelAction)
            }
            HStack(spacing:12) {
                Picker(l("Срок","Range"),selection:$period) {
                    ForEach(AgendaPeriod.allCases){slot in Text(slot.name(model.ru)).tag(slot)}
                }.labelsHidden().pickerStyle(.segmented)
                Spacer(minLength:0)
                Button(l("Сегодня","Today")){date=model.date;period = .day}.buttonStyle(EdgeButton())
                DatePicker(l("Дата","Date"),selection:$date,in:Self.range,displayedComponents:.date)
                    .labelsHidden().datePickerStyle(.field).fixedSize()
                    .onChange(of:date){_,_ in if period == .all || period == .late {period = .day}}
            }
            HStack {
                Toggle(l("Только этот проект","Current project"),isOn:$projectOnly)
                Spacer()
                Toggle(l("Показывать готовые","Include completed"),isOn:$includeDone).disabled(period == .late)
            }.toggleStyle(.checkbox).font(.planet(12.5))
            VStack(spacing:0) {
                if values.isEmpty {
                    VStack(alignment:.center,spacing:8) {
                        Image(systemName:"calendar.badge.checkmark").font(.system(size:23)).foregroundStyle(skin.accent)
                        Text(period == .late ? l("Нет просроченных задач","No overdue tasks"):l("Ничего не запланировано","Nothing scheduled"))
                            .font(.planet(15,675))
                        Text(l("Укажите дату в задаче или добавьте её ниже.","Set a date in a task or add one below."))
                            .foregroundStyle(skin.muted)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:0) {
                            ForEach(values) {entry in
                                if entry.id != values.first?.id {Color.line.frame(height:1).padding(.leading,50)}
                                row(entry)
                            }
                        }
                    }.id(period.rawValue+String(day.code)).scrollBounceBehavior(.basedOnSize)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(skin.surface.opacity(0.82),in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:7) {
                    Text(model.project.title).lineLimit(1).truncationMode(.middle)
                    Text("·  "+day.label(ru:model.ru,relativeTo:today)).fixedSize()
                }.font(.planet(12,600)).foregroundStyle(skin.muted)
                HStack(spacing:10) {
                    TextField(l("Новая задача на эту дату","New task for this date"),text:$draft)
                        .textFieldStyle(.roundedBorder).onSubmit{if !draft.isEmpty {add()}}
                        .onChange(of:draft){_,v in if v.count>240 {draft=String(v.prefix(240))}}
                    Button(l("Добавить","Add")){add()}.buttonStyle(EdgeButton(tint:skin.accent))
                        .disabled(CleanInput.title(draft,max:240).isEmpty || model.project.steps.count>=120)
                }
            }
            HStack(spacing:13) {
                Button(l("Экспорт .ics…","Export .ics…")){
                    pendingExport=values.filter{!$0.step.done}
                    confirmExport=true
                }.buttonStyle(EdgeButton()).disabled(!values.contains{!$0.step.done} || exporting)
                if exporting {ProgressView().controlSize(.small)}
                Text(l("Только названия и даты открытых задач в списке.","Only titles and dates of open tasks in the list."))
                    .font(.planet(12)).foregroundStyle(skin.muted)
            }
        }.frame(width:552,height:475).padding(24)
            .background(skin.background).foregroundStyle(Color.white).font(.planet(13,525)).tint(skin.accent)
            .environment(\.studioSkin,skin).environment(\.calendar,Calendar(identifier:.gregorian))
            .alert(l("Создать файл календаря?","Create a calendar file?"),isPresented:$confirmExport) {
                Button(l("Отмена","Cancel"),role:.cancel){pendingExport=[]}
                Button(l("Продолжить","Continue")){export()}
            } message:{
                Text(l("Событий на весь день — \(pendingExport.count). В файле будут названия задач. При импорте в облачный календарь их получит его сервис.",
                       "\(pendingExport.count) all-day events. The file includes task titles. Importing it into a cloud calendar shares them with that provider."))
            }
            .alert(l("Не удалось выполнить действие","Could not complete the action"),isPresented:$failed){
                Button("OK"){}
            }
    }
    private func export() {
        let list=pendingExport
        pendingExport=[]
        exporting=true
        Task {
            let data=await Task.detached(priority:.userInitiated){PlanCalendar.export(list,at:Date())}.value
            exporting=false
            guard let data,!model.suspended,case .agenda=model.deskSheet else {failed=true;return}
            dismiss()
            Task { @MainActor in
                await Task.yield()
                guard !model.suspended else {return}
                model.saveAs(data,name:"YSKlanet",ext:"ics")
            }
        }
    }
    static var range:ClosedRange<Date> {
        let a=PlanDay(year:1900,month:1,day:1)?.date() ?? Date(timeIntervalSince1970:0)
        let b=PlanDay(year:2200,month:12,day:31)?.date() ?? Date()
        return a...b
    }
    private func row(_ entry:PlanItem)->some View {
        let done=entry.step.done
        let date=entry.date.label(ru:model.ru,relativeTo:today)
        let overdue=entry.date<today && !done
        return HStack(spacing:10) {
            Button {model.projects.edit(entry.project){$0.toggle(entry.step.id)}} label:{
                Image(systemName:done ? "checkmark.circle.fill":"circle")
                    .font(.system(size:17)).frame(width:24,height:28).foregroundStyle(done ? skin.accent:skin.muted)
            }.buttonStyle(.plain)
                .accessibilityLabel((done ? l("Вернуть","Reopen"):l("Завершить","Complete"))+" "+entry.step.title)
            Button {
                dismiss()
                model.selectProject(entry.project)
                model.page = .desk
                model.highlight(entry.step.id)
            } label:{
                VStack(alignment:.leading,spacing:3) {
                    Text(entry.step.title).font(.planet(14,650)).lineLimit(2).strikethrough(done)
                        .foregroundStyle(done ? skin.muted:Color.white).multilineTextAlignment(.leading)
                    Text(entry.name).lineLimit(1).font(.planet(12)).foregroundStyle(skin.muted)
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Text(date).font(.planet(12,600)).foregroundStyle(overdue ? skin.accent:skin.muted)
            Menu {
                Button(l("Сегодня","Today")){model.schedule(entry.step.id,for:entry.project,on:today)}
                Button(l("Завтра","Tomorrow")){model.schedule(entry.step.id,for:entry.project,on:today.plus(1))}
                Button(l("Через неделю","In a week")){model.schedule(entry.step.id,for:entry.project,on:today.plus(7))}
                Button(l("Без срока","No date")){model.schedule(entry.step.id,for:entry.project,on:nil)}
            } label:{Image(systemName:"ellipsis").frame(width:25,height:25)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(l("Перенести срок","Reschedule"))
        }.padding(.horizontal,13).padding(.vertical,9)
    }
}
