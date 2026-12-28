import SwiftUI

struct Workspace: View {
    @Bindable var model: EdgeModel
    @State private var askArchive = false
    private var item: WorkProject { model.project }

    var body: some View {
        VStack(spacing: 0) {
            header
            Color.line.frame(height: 1)
            if model.projects.storageUnavailable {
                ContentUnavailableView(model.l("Проекты недоступны", "Projects unavailable"), systemImage:"exclamationmark.triangle",
                    description:Text(model.l("Исходный файл сохранён. Проверьте права на папку и резервную копию.",
                                             "Original file preserved. Check folder access and your backup.")))
            } else {
                GeometryReader { geo in
                    HStack(alignment: .top, spacing: 0) {
                        TaskList(model: model).frame(width: geo.size.width * 0.535)
                        Color.line.frame(width: 1)
                        VStack(spacing: 0) {
                            ProjectMemo(model: model).frame(height: max(126, min(geo.size.height * 0.43, 244)))
                            Color.line.frame(height: 1).padding(.horizontal, 24)
                            ShelfView(model: model)
                        }
                    }
                    .id(item.id)
                }
            }
            Color.line.frame(height: 1)
            footer
        }
        .alert(model.l("Перенести проект в архив?", "Archive project?"), isPresented: $askArchive) {
            Button(model.l("Отмена","Cancel"), role:.cancel) {}
            Button(model.l("В архив","Archive")) { model.editProjects { $0.archive($0.active) } }
        } message: { Text(model.l("Вернуть проект можно в боковой панели.", "Restore it from the sidebar.")) }
    }

    private var header:some View {
        GeometryReader { geo in
            let tight=geo.size.width<735
            let markWidth=min(205,max(110,geo.size.width*0.214))
            HStack(spacing:4) {
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:9) {
                        Text(model.date.formatted(.dateTime.weekday(.wide).day().month(.wide)
                            .locale(Locale(identifier:model.l("ru_RU","en_US")))).capitalizingFirst)
                            .font(.planet(12.5,600)).foregroundStyle(model.skin.muted)
                        if let scene=item.scene {
                            Text("·").foregroundStyle(model.skin.muted)
                            Text(scene.title ?? model.name(scene.theme)).font(.planet(12.5,550))
                                .foregroundStyle(model.skin.accent).lineLimit(1)
                        }
                        Spacer(minLength:0)
                        if !item.steps.isEmpty {
                            ProjectTicks(done:item.completed,total:item.steps.count,color:model.skin.accent)
                                .frame(width:tight ? 56:82,height:10).accessibilityHidden(true)
                            Text("\(item.completed) / \(item.steps.count)").font(.figures(12,575))
                                .foregroundStyle(model.skin.muted).fixedSize()
                                .accessibilityLabel(model.l("Выполнено","Completed")+" "+String(item.completed)+model.l(" из "," of ")+String(item.steps.count))
                        }
                    }
                    HStack(spacing:8) {
                        Circle().fill(Color(hex:item.color.rawValue)).frame(width:8,height:8).accessibilityHidden(true)
                        Button {model.deskSheet = .rename} label:{
                            Text(item.title).font(.planet(tight ? 27:32,685)).tracking(-0.5)
                                .lineLimit(1).truncationMode(.middle).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(item.title+" · "+model.l("Изменить название и цвет","Edit name and color"))
                        options
                    }
                    let next=item.handoff ?? item.next?.title
                    HStack(spacing:7) {
                        Image(systemName:next == nil ? (item.steps.isEmpty ? "plus":"checkmark"):"arrow.turn.down.right")
                            .font(.system(size:12.5,weight:.medium)).foregroundStyle(model.skin.accent)
                        Text(next ?? (item.steps.isEmpty ? model.l("Добавьте задачу или выберите план","Add a task or choose a plan"):
                                                            model.l("Все задачи выполнены","All tasks complete")))
                            .font(.planet(14.5,500)).foregroundStyle(model.skin.muted).lineLimit(1).help(next ?? "")
                    }.accessibilityElement(children:.combine)
                    HStack(spacing:tight ? 12:18) {
                        Button {if model.emptyStarter {model.showWelcome()} else {model.resumeWork()}} label:{
                            HStack(spacing:9) {
                                Text(model.emptyStarter ? model.l("Начать проект","Start a project"):model.l("Продолжить","Resume"))
                                if !model.emptyStarter {Text("⌘R").font(.figures(12,600)).opacity(0.82)}
                            }
                        }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
                            .help(model.l("Задача, заметка и материалы проекта","Task, note and project materials"))
                            .disabled(model.projects.storageUnavailable)
                        Button {if item.pins.isEmpty {model.resumeWork()} else {model.deskSheet = .openPins}} label:{
                            Label(item.pins.isEmpty ? model.l("Собрать набор","Build a set"):model.l("Открыть набор","Open set"),
                                  systemImage:item.pins.isEmpty ? "pin":"square.stack")
                                .font(.planet(13,650)).frame(height:34).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(model.projects.storageUnavailable)
                        Spacer(minLength:0)
                        if model.timer.phase != .ready {
                        Button {model.startTimer()} label: {
                            HStack(spacing:6) {
                                Image(systemName:model.timer.phase == .running ? "pause.fill":"play.fill")
                                    .font(.system(size:10)).foregroundStyle(model.skin.accent)
                                Text(model.text).font(.figures(13,625))
                            }.frame(height:34).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .help(model.l("Запустить или приостановить таймер","Start or pause timer"))
                            .accessibilityLabel(model.playTitle+" "+model.text)
                        }
                    }.lineLimit(1).padding(.top,6)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.leading,28).padding(.top,10)
                if model.mark != .quiet {
                    OrbitArt(model:model).frame(width:markWidth,height:146).padding(.horizontal,15)
                } else {Color.clear.frame(width:23)}
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(height:model.mark == .quiet ? 161:175).clipped()
            .background(LinearGradient(colors:[model.skin.background,model.skin.highlight.opacity(0.80)],
                                       startPoint:.leading,endPoint:.trailing))
    }

    private var options: some View {
        Menu {
            Button(model.l("Название и цвет…","Name and color…")) { model.deskSheet = .rename }
            Button(model.l("Библиотека шаблонов…","Template library…")) {model.openLibrary()}
                .disabled(model.projects.storageUnavailable)
            Button(model.l("Повторить проект или сохранить в файл…","Duplicate or save to file…")) {model.openProjectTransfer()}
                .disabled(model.projects.storageUnavailable)
            Button(model.l("Скопировать план в Markdown","Copy plan as Markdown")) { model.copyText(item.checklist()) }
            Divider()
            Button(model.l("Запомнить текущее оформление","Remember current look")) {
                if model.bindLook() {model.flash(model.l("Оформление привязано к проекту", "Saved project look"))}
            }.disabled(model.tryOn != nil || model.projects.storageUnavailable)
            if model.looks.contains(where:{$0 != nil}) {
                Menu(model.l("Применить и привязать сцену","Apply and save a scene here")) {
                    ForEach(model.looks.indices,id:\.self) {slot in
                        if let value=model.looks[slot] {
                            let name=value.title ?? model.name(value.theme)
                            Button {
                                if model.bindLook(slot) {
                                    model.flash(model.l("Сцена сохранена в проекте","Scene copied into project"))
                                }
                            } label:{
                                Label(String(slot+1)+"  "+name,systemImage:value==item.scene ? "checkmark":"paintbrush")
                            }
                        }
                    }
                }.disabled(model.tryOn != nil || model.projects.storageUnavailable)
            }
            if item.scene != nil {
                Button(model.l("Отвязать оформление","Unlink appearance")) { model.projects.edit { $0.scene = nil } }
            }
            Button(model.l("Перейти к оформлению…","Edit appearance…")) { model.page = .style }
            Divider()
            Button(model.l("Новый проект…","New project…")) { model.deskSheet = .newProject }
                .disabled(model.projects.book.list.count >= 32)
            Button(model.l("Архив проектов…","Archived projects…")) { model.deskSheet = .archive }
            Button(model.l("Перенести в архив…","Archive…")) { askArchive = true }
                .disabled(model.projects.book.projects.count < 2)
        } label: {
            Image(systemName:"ellipsis.circle").font(.system(size:18)).foregroundStyle(model.skin.muted).frame(width:26,height:28)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(model.l("Действия с проектом","Project actions"))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.projects.saveError {
                Label(model.l("Не удалось сохранить проект", "Project not saved"), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(model.skin.accent)
                Button(model.l("Повторить","Retry")) { model.projects.flush() }
                Button(model.l("Сохранить копию…","Save a copy…")){model.openProjectTransfer(recovery:true)}
            } else if let message = model.notice {
                Text(message).foregroundStyle(model.skin.accent).lineLimit(1)
            } else if let removal = model.pendingRestore, removal.project == item.id {
                Text(model.l("Убрано из проекта","Removed from project"))
                Button(model.l("Вернуть","Undo")) { model.restoreRemoval() }.buttonStyle(.plain)
                    .foregroundStyle(model.skin.accent)
            } else if model.tryOn != nil {
                Text(model.l("Примерка", "Preview") + " · \(model.trialSeconds)")
                Button(model.l("Оставить", "Keep")) { model.endTrial(keep: true) }
                Button(model.l("Вернуть", "Undo")) { model.endTrial(keep: false) }
            } else if model.timer.phase == .running,
                      let active = model.projects.book.list.first(where: { $0.id == model.activeTimerProject }) {
                Label(model.l("Таймер", "Timer") + " · " + active.title, systemImage: "timer").lineLimit(1)
            } else {
                HStack(spacing: 14) {
                    Button(model.l("⌘N   Новый проект","⌘N   New project")) { model.deskSheet = .newProject }
                    Button(model.l("⌘J   Заметка","⌘J   Quick note")) { model.onPad?() }
                    Button(model.l("⌘T   Шаблоны","⌘T   Templates")) { model.openLibrary() }
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 2)
            Button { model.showIslandPage(4); model.prefs.island = true
                if model.paused { model.togglePause() }
                model.setExpanded(true); model.pinned = true
            } label: {
                Label(model.l("На островок", "Pin to island"),systemImage: "rectangle.topthird.inset.filled")
            }.buttonStyle(.plain).lineLimit(1)
        }.font(.planet(12,500)).foregroundStyle(model.skin.muted).padding(.horizontal,26).frame(height:40)
    }
}

extension String {
    var capitalizingFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct ProjectTicks:View {
    let done:Int
    let total:Int
    let color:Color
    var body:some View {
        let n=max(1,min(12,total))
        HStack(spacing:2) {
            ForEach(0..<n,id:\.self){i in
                GeometryReader {cell in
                    let fraction=max(0,min(1,Double(done*n)/Double(max(total,1))-Double(i)))
                    Color.white.opacity(0.16).overlay(alignment:.leading){color.frame(width:cell.size.width*fraction)}
                }
            }
        }
    }
}

struct WorkspaceTitle: View {
    var value: String
    var body: some View { Text(value).font(.planet(18,675)).tracking(-0.3) }
}

struct TaskList: View {
    var model: EdgeModel
    @State private var filterCompleted = false
    @FocusState private var editing: Bool
    private var item: WorkProject { model.project }

    private func add() {
        if model.finishDraft(item.id,session:model.fileSession) {editing=true}
    }
    var body: some View {
        let id=item.id,session=model.fileSession
        let draft=Binding<String>(get:{model.taskDrafts[id] ?? ""},set:{model.holdDraft($0,for:id,session:session)})
        VStack(alignment:.leading,spacing:0) {
            HStack {
                WorkspaceTitle(value:model.l("Задачи","Tasks"))
                Spacer()
                FlatIcon(symbol:"books.vertical",label:model.l("Шаблоны  ⌘T","Templates  ⌘T")){model.openLibrary()}
                FlatIcon(symbol:"calendar",label:model.l("План проектов","Project schedule")){model.openAgenda()}
                if item.completed > 0 {
                    Button(filterCompleted ? model.l("Показать все","Show all") : model.l("Скрыть готовые","Hide done")) {
                        filterCompleted.toggle()
                    }.buttonStyle(.plain).font(.planet(12,500)).foregroundStyle(model.skin.muted)
                }
            }.frame(height: 28).padding(.top, 22)
            HStack(spacing: 9) {
                Button { if draft.wrappedValue.isEmpty { editing = true } else { add() } } label: {
                    Image(systemName:"plus").font(.system(size:15,weight:.medium)).frame(width: 18,height:28)
                }.buttonStyle(.plain).foregroundStyle(model.skin.accent).accessibilityLabel(model.l("Добавить", "Add"))
                TextField(model.l("Новая задача", "Add a task"), text:draft).textFieldStyle(.plain)
                    .font(.planet(14,500)).onSubmit(add).focused($editing)
                if !draft.wrappedValue.isEmpty {
                    FlatIcon(symbol:"return",label:model.l("Добавить", "Add"),color:model.skin.accent) { add() }
                }
            }.padding(.horizontal,1).frame(height:37)
                .overlay(alignment:.bottom){(editing ? model.skin.accent:Color.line).frame(height:1)}
                .padding(.vertical,10).disabled(item.steps.count >= 120)
            if item.steps.count >= 120 { Text(model.l("Лимит в 120 задач", "120 tasks limit")).foregroundStyle(.secondary) }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment:.leading, spacing:0) {
                        if item.steps.isEmpty {
                            templates
                        } else if filterCompleted && item.next == nil {
                            Text(model.l("Все задачи выполнены", "All tasks complete")).foregroundStyle(model.skin.muted).padding(.top, 20)
                        }
                        ForEach(item.steps.filter { !filterCompleted || !$0.done }) { step in
                            TaskLine(model:model,step:step).id(step.id)
                            Color.line.frame(height: 1).padding(.leading, 31)
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
                    .onChange(of: model.highlightedTask, initial:true) { _, id in
                        if let id { filterCompleted = false; reader.scrollTo(id,anchor:.center) }
                    }
            }
        }.padding(.leading, 30).padding(.trailing, 24).padding(.bottom, 12)
    }

    private var templates: some View {
        VStack(alignment:.leading, spacing: 0) {
            Text(model.l("Начните с плана", "Start with a plan")).font(.planet(13,600))
                .foregroundStyle(model.skin.muted).padding(.top, 8).padding(.bottom, 8)
            ForEach(ProjectKind.allCases.dropFirst(),id:\.self) { kind in
                Button {
                    model.projects.edit { $0.use(kind, model.prefs.language) }
                    model.turn(1)
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: kind.symbol).frame(width:18).foregroundStyle(model.skin.muted)
                        Text(kind.name(model.prefs.language))
                        Spacer()
                        Image(systemName:"arrow.down.left").font(.caption).foregroundStyle(model.skin.muted)
                    }.font(.planet(14,500)).frame(height: 38).contentShape(Rectangle())
                }.buttonStyle(.plain).help(kind.steps(model.prefs.language).joined(separator:" · "))
                Color.line.frame(height:1).padding(.leading,29)
            }
        }
    }
}

extension ProjectKind {
    var symbol: String {
        switch self {
        case .empty: "doc"
        case .video: "film"
        case .development: "chevron.left.forwardslash.chevron.right"
        case .design: "pencil.and.ruler"
        case .research: "text.book.closed"
        }
    }
}

struct TaskLine: View {
    var model: EdgeModel
    var step: WorkStep
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Button { model.toggleTask(step.id) } label: {
                Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17)).frame(width:24,height:28)
                    .foregroundStyle(step.done ? model.skin.muted : step.id==model.project.next?.id ? model.skin.accent:model.skin.muted)
            }.buttonStyle(.plain).accessibilityLabel(model.l("Отметить", "Toggle") + " " + step.title)
                .accessibilityValue(step.done ? model.l("Выполнено","Done") : model.l("Открыто","Open"))
            Button { model.deskSheet = .editTask(step.id) } label: {
                VStack(alignment:.leading,spacing:4) {
                    Text(step.title).font(.planet(14,step.id==model.project.next?.id ? 625:475)).strikethrough(step.done)
                        .multilineTextAlignment(.leading).foregroundStyle(step.done ? model.skin.muted : .white)
                    if let day=step.due {
                        let today=PlanDay(model.date)
                        let late=day<today && !step.done
                        Label(day.label(ru:model.ru,relativeTo:today),systemImage:late ? "clock.badge.exclamationmark":"calendar")
                            .font(.planet(11.5,625)).foregroundStyle(late ? model.skin.accent:model.skin.muted)
                            .accessibilityLabel((late ? model.l("Просрочено","Overdue"):model.l("Срок","Due"))+" "+day.label(ru:model.ru,relativeTo:today))
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button(model.l("Сделать следующей", "Move to next")) { model.projects.edit { $0.prioritize(step.id) } }
                Button(model.l("Изменить…", "Edit…")) { model.deskSheet = .editTask(step.id) }
                Button(model.l("Скопировать", "Copy")) { model.copyText(step.title) }
                Menu(model.l("Срок","Due date")) {
                    let today=PlanDay(model.date)
                    Button(model.l("Сегодня","Today")){model.schedule(step.id,for:model.project.id,on:today)}
                    Button(model.l("Завтра","Tomorrow")){model.schedule(step.id,for:model.project.id,on:today.plus(1))}
                    Button(model.l("Через неделю","In a week")){model.schedule(step.id,for:model.project.id,on:today.plus(7))}
                    Button(model.l("Выбрать дату…","Choose date…")){model.deskSheet = .editTask(step.id)}
                    if step.due != nil {Button(model.l("Без срока","No date")){model.schedule(step.id,for:model.project.id,on:nil)}}
                }
                Divider()
                Button(model.l("Удалить", "Delete"), role:.destructive) {
                    model.removeTask(step.id)
                }
            } label: { Image(systemName:"ellipsis").frame(width:22,height:23) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().opacity(hover ? 1 : 0.53)
                .accessibilityLabel(model.l("Действия с задачей","Task actions"))
        }.padding(.vertical, 7).frame(minHeight: 44)
            .background(model.highlightedTask == step.id ? model.skin.accent.opacity(0.13) : Color.clear)
            .onHover { hover = $0 }
    }
}


struct ProjectMemo: View {
    var model: EdgeModel
    var detached = false
    private var memo: Binding<String> {
        let id = model.project.id
        return Binding(get: { model.projects.book.list.first { $0.id == id }?.memo ?? "" }, set: { updated in
            guard updated.utf8.count <= 32768 else { model.flash(model.l("Лимит заметки 32 КБ","Note limit is 32 KB")); return }
            model.projects.edit(id) { $0.memo = updated }
        })
    }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:4) {
                if detached {
                    Circle().fill(Color(hex:model.project.color.rawValue)).frame(width:8,height:8)
                    Text(model.project.title).font(.planet(15,675)).lineLimit(1).padding(.leading,4)
                } else {
                    WorkspaceTitle(value:model.l("Заметка","Note"))
                }
                Spacer(minLength:4)
                if !model.project.memo.isEmpty {
                    FlatIcon(symbol:"doc.on.doc",label:model.l("Скопировать заметку","Copy note")) { model.copyText(model.project.memo) }
                }
                if !detached {
                    FlatIcon(symbol:"eyedropper",label:model.l("Взять цвет с экрана","Sample a color")) { model.sampleColor() }
                    FlatIcon(symbol:"macwindow.on.rectangle",label:model.l("Поверх окон  ⌘J","Float above windows  ⌘J")) { model.onPad?() }
                } else {
                    FlatIcon(symbol:"chevron.left",label:model.l("Предыдущий проект","Previous project")) { model.cycleProject(-1) }
                    FlatIcon(symbol:"chevron.right",label:model.l("Следующий проект","Next project")) { model.cycleProject(1) }
                }
            }.frame(height: 28)
            ZStack(alignment:.topLeading) {
                if memo.wrappedValue.isEmpty {
                    Text(model.l("На чём остановились?", "Where did you leave off?")).font(.planet(14,500))
                        .foregroundStyle(model.skin.muted).padding(.top, 1).allowsHitTesting(false)
                }
                TextEditor(text:memo).id(model.project.id).scrollContentBackground(.hidden).font(.planet(14,500))
                    .lineSpacing(4).padding(.horizontal,-5)
                    .accessibilityLabel(model.l("Заметка проекта","Project note"))
            }
            if !detached && !model.project.colors.isEmpty {
                PaletteStrip(model:model, colors:model.project.colors)
            }
            if detached, let text = model.notice {
                Text(text).font(.caption).foregroundStyle(model.skin.accent).lineLimit(1)
            }
        }.padding(.horizontal, detached ? 18 : 24).padding(.top, detached ? 12 : 22).padding(.bottom, 14)
    }
}

struct FloatingMemo: View {
    var model: EdgeModel
    var body: some View {
        ProjectMemo(model:model,detached:true).background(model.skin.background).foregroundStyle(.white)
            .preferredColorScheme(.dark).tint(model.skin.accent).environment(\.studioSkin,model.skin)
    }
}

extension Material.Kind {
    var symbol: String {
        switch self {
        case .app: "app"
        case .file: "doc"
        case .folder: "folder"
        case .web: "link"
        case .snippet: "text.quote"
        }
    }
}

struct ShelfView: View {
    let model: EdgeModel
    @State private var dropping = false
    private var items: [Material] { model.project.pins + model.project.shelf.filter { !$0.pinned } }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:5) {
                WorkspaceTitle(value:model.l("Полка","Shelf"))
                Spacer()
                FlatIcon(symbol:"tray.full",label:model.l("Временная полка","Temporary shelf")+" · ⌘Y") {model.openTransit()}
                Menu {
                    Button(model.l("Файлы и папки…", "Files and folders…")) { model.chooseFiles() }
                    Button(model.l("Редакторы…","Editors…")){model.openEditors()}
                    Menu(model.l("Приложение","Application")) {
                        ForEach(MacTool.allCases.filter(\.installed),id:\.self) { app in
                            Button {
                                let item = Material(kind:.app,title:model.toolName(app),content:app.rawValue)
                                model.projects.edit { $0.shelf.append(item) }
                                model.flash(model.l("Добавлено в быстрый запуск","Added to quick launch"))
                            } label: { Label(model.toolName(app),systemImage:app.symbol) }
                                .disabled(items.contains { $0.kind == .app && $0.content == app.rawValue })
                        }
                    }
                    Button(model.l("Ссылка…","Link…")) { model.deskSheet = .link }
                    Button(model.l("Фрагмент текста…","Snippet…")) { model.deskSheet = .snippet }
                } label: {
                    HStack(spacing:4) {
                        Image(systemName:"plus").font(.system(size:12, weight:.medium))
                        Text(model.l("Добавить","Add")).font(.planet(13,600))
                    }.foregroundStyle(model.skin.accent)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .disabled(items.count >= 48)
            }.frame(height:28)
            if items.isEmpty {
                Button { model.chooseFiles() } label: {
                    VStack(spacing:8) {
                        Image(systemName:"tray.and.arrow.down").font(.system(size:21))
                        Text(model.l("Перетащите файлы и папки", "Drop files and folders")).font(.planet(13,600))
                            .multilineTextAlignment(.center)
                        Text(model.l("или выберите в Finder","or choose in Finder")).font(.planet(12,500))
                    }.foregroundStyle(dropping ? model.skin.accent : model.skin.muted)
                        .frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(model.skin.muted.opacity(0.35),
                            style:StrokeStyle(lineWidth:1,dash:[4,5])))
                }.buttonStyle(.plain)
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(items) { item in
                            MaterialLine(model:model,item:item)
                            Color.line.frame(height:1).padding(.leading,28)
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
            }
        }.padding(.horizontal,24).padding(.vertical,17)
            .background(dropping ? model.skin.accent.opacity(0.09) : .clear)
            .contentShape(Rectangle())
            .dropDestination(for:URL.self) { urls, _ in
                model.addFiles(urls, to:model.project.id)
            } isTargeted: { dropping = $0 }
    }
}

struct MaterialLine: View {
    var model: EdgeModel
    let item: Material
    var body: some View {
        HStack(spacing:4) {
            Button { model.useMaterial(item) } label: {
                HStack(spacing:11) {
                    Image(systemName:item.kind.symbol).foregroundStyle(model.skin.muted).frame(width:17)
                    VStack(alignment:.leading,spacing:2) {
                        Text(item.title).font(.planet(13,600)).lineLimit(1).truncationMode(.middle)
                        if item.kind == .web {
                            Text(CleanInput.web(item.content)?.host ?? "").font(.caption).foregroundStyle(model.skin.muted).lineLimit(1)
                        } else if item.kind == .snippet {
                            Text(model.l("Скопировать текст","Copy snippet")).font(.caption).foregroundStyle(model.skin.muted)
                        }
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.kind == .web ? item.content : item.title)
            if item.kind != .snippet {
                FlatIcon(symbol:item.pinned ? "pin.fill" : "pin",
                         label:item.pinned ? model.l("Убрать из набора","Unpin from set") : model.l("В набор запуска","Pin to set"),
                         color:item.pinned ? model.skin.accent : model.skin.muted) {
                    model.projects.edit { p in
                        if let i = p.shelf.firstIndex(where:{ $0.id == item.id }) { p.shelf[i].pinned.toggle() }
                    }
                }.disabled(!item.pinned && model.project.pins.count >= 6)
            }
            Menu {
                if item.kind == .file || item.kind == .folder {
                    if item.kind == .file {
                        EditorMenu(model:model,item:item)
                        let ext=(item.title as NSString).pathExtension.lowercased()
                        if TransitShelf.accepted.contains(ext) {
                            Button(model.l("На временную полку","Add to temporary shelf")){model.openTransit(item)}
                        }
                        if StudioFile.readable.contains(ext) {
                            Button(model.l("Свойства и кадры","Inspect media")) {model.useOnWorkbench(item,tool:.media)}
                        }
                        if StudioFile.sound.contains(ext) {
                            Button(model.l("Добавить в очередь","Queue for playback")) {model.useOnWorkbench(item,tool:.player)}
                        }
                        if StudioFile.watchable.contains(ext) {
                            Button(model.l("Следить за изменениями","Watch changes")) {model.useOnWorkbench(item,tool:.watch)}
                        }
                    }
                    Button(model.l("Выбрать заново…","Reconnect…")){model.pinFile(replacing:item)}
                    Button(model.l("Показать в Finder", "Show in Finder")) { model.useMaterial(item,reveal:true) }
                } else if item.kind != .app {
                    Button(model.l("Изменить…", "Edit…")) { model.deskSheet = .editMaterial(item.id) }
                    Button(model.l("Скопировать оригинал", "Copy original")) { model.copyText(item.content) }
                }
                Divider()
                Button(model.l("Убрать с полки", "Remove from shelf"),role:.destructive) {
                    model.removeMaterial(item.id)
                }
            } label: { Image(systemName:"ellipsis").frame(width:20,height:26) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(model.l("Действия с материалом","Material actions"))
        }.padding(.vertical,6).frame(minHeight: 40)
    }
}
