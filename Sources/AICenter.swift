import SwiftUI

struct AICenter: View {
    let model: EdgeModel
    private enum Section: CaseIterable { case overview, processes, usage, codex, history }
    @State private var section = Section.overview
    @State private var filter = ""
    @State private var detail: AIJob?
    @State private var apps=false
    private var ai: AIHub { model.ai }
    private var demo: Bool { ai.showingExample }
    private var all: [AIJob] { demo ? Self.examples(model) : (ai.unavailable ? []:ai.jobs) }
    private var items: [AIJob] { all.filter { filter.isEmpty || $0.project == filter } }
    private var closed: [AIJob] { items.filter { $0.state.closed } }
    private var projects: [String] {
        let names = section == .codex ? (ai.feed?.chats ?? []).map(\.project) : all.map(\.project)
        return Set(names).sorted()
    }
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var tone:StudioSkin {model.skin}
    var body: some View {
        VStack(spacing:0) {
            header.padding(.horizontal,26).padding(.top,32).padding(.bottom,9)
            filters.padding(.horizontal,26)
            Color.line.frame(height:1)
            if section == .overview {
                ActivityOverview(model:model,demo:demo,digest:model.activity(example:demo)) {job in detail=job}
            } else if section == .processes && !demo {
                ProcessDesk(model:model){detail=$0}
            } else if section == .codex && !ai.unavailable && !demo {
                CodexChats(model:model,project:filter) { detail = $0 }
            } else if section == .usage {
                AgentUsageView(model:model,jobs:items,example:demo){detail=$0}
            } else {
                archive
            }
        }
        .background(tone.background)
        .onAppear { handleRequest() }
        .onChange(of:ai.wantsSources){handleRequest()}
        .onChange(of:model.background.presentSummary){handleRequest()}
        .onChange(of:model.background.openJobID){handleRequest()}
        .onChange(of:projects) { if !projects.contains(filter) { filter = "" } }
        .onChange(of:ai.feed != nil) {if ai.feed == nil && section == .codex {section = .overview; filter=""}}
        .onChange(of:demo) {if demo || section != .processes {section = .overview};filter="";handleRequest()}
        .onChange(of:ai.unavailable) {if ai.unavailable {if section != .processes {section = .overview};detail=nil}}
        .onChange(of:ai.folder) {if ai.folder == nil {if section != .processes {section = .overview};detail=nil}}
        .sheet(item:$detail) { item in AIDetail(model:model,id:item.id,example:demo) }
        .sheet(isPresented:$apps) {FollowPicker(model:model)}
    }
    private func handleRequest() {
        let desk=model.background
        if ai.wantsSources,!demo {
            ai.wantsSources=false
            filter=""
            section = .processes
            return
        }
        guard desk.presentSummary else {return}
        let requested=desk.openJobID
        desk.openJobID=nil
        desk.presentSummary=false
        filter=""
        section = .overview
        if let requested,!ai.unavailable {detail=ai.jobs.first{$0.id==requested}}
    }

    private var header: some View {
        HStack(spacing:12) {
            Text(model.title(.ai)).tracking(-0.65).font(.planet(25,750)).lineLimit(1)
            if demo {
                Text(l("Пример","Example")).font(.planet(12.5,650)).foregroundStyle(tone.accent)
            }
            Spacer(minLength:0)
            if model.tryOn != nil {
                TrialControls(model:model)
            } else if demo {
                Button(l("Закрыть пример","Close example")) { ai.showingExample=false }.buttonStyle(EdgeButton())
            } else {
                Button {
                    if model.background.visible {model.background.closePanel?()} else {model.background.showPanel?()}
                } label: {
                    Label(model.background.visible ? l("Скрыть панель","Hide panel"):l("Мини-панель","Mini panel"),
                          systemImage:"rectangle.on.rectangle")
                }.buttonStyle(EdgeButton()).disabled(!model.mayFloatActivity)
                    .help(model.mayFloatActivity ? l("Задачи поверх других окон","Keep tasks above other windows"):
                        l("Отключите скрытие данных, чтобы открыть панель","Turn off privacy mode to open the panel"))
                Menu {
                    Button(l("Отслеживать файл…","Track file…")){model.mac.choices.setActivity(.exports,show:true);model.selectExport()}
                    Button(l("Отслеживать загрузку…","Watch a download…")){model.mac.choices.setActivity(.exports,show:true);model.openTool(.watch)}
                    Button(l("Следить за приложением…","Follow an app…")){apps=true}.disabled(!model.mayFloatActivity)
                    Button(l("Запланировать задачу…","Schedule a task…")){model.openAgenda()}
                    Button(l("Открыть таймер","Open timer")){model.page = .focus}
                    Divider()
                    Button(l("Источники процессов…","Process sources…")){section = .processes;filter=""}
                    Button(l("Подключить папку статусов…","Link status folder…")){model.pickStatuses()}
                } label: {
                    Label(l("Добавить","Add"),systemImage:"plus")
                        .font(.planet(12.5,700)).foregroundStyle(tone.ink).padding(.horizontal,12)
                        .frame(height:29).background(tone.copper,in:RoundedRectangle(cornerRadius:7))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            Menu {
                if !demo,!ai.jobs.isEmpty,!ai.unavailable {
                    Button(l("Открыть на островке","Show on island")){model.presentAIIsland()}
                        .disabled(model.prefs.hideIslandContent)
                }
                if !demo {
                    Button(l("Посмотреть пример","See example")) {ai.showingExample=true}
                    Button(l("Связать другую папку…","Link another folder…")){model.pickStatuses()}
                    if ai.folder != nil || ai.unavailable {
                        Button(l("Обновить статусы","Refresh status feed")){ai.reload()}
                        Button(l("Отключить папку","Unlink folder")) {ai.stop(forget:true);model.background.order=nil}
                    }
                    Divider()
                    Toggle(l("Показать на островке, если нужен ответ","Show requests for help on the island"),isOn:Binding(
                        get:{model.mac.choices.showTaskRequests==true},set:{
                            model.mac.choices.showTaskRequests=$0 ? true:nil
                            if !$0 {model.ai.dismissAlerts()}
                        }))
                    Toggle(l("Знак следит за курсором","Mark follows pointer"),isOn:Binding(
                        get:{model.prefs.globeFollows},set:{model.prefs.globeFollows=$0}))
                    Toggle(l("Прокрутка над знаком меняет фильтр","Scroll over mark to switch filters"),isOn:Binding(
                        get:{model.mac.choices.globeScroll==true},set:{model.mac.choices.globeScroll=$0 ? true:nil}))
                    Toggle(l("Счётчик в строке меню","Task count in menu bar"),isOn:Binding(
                        get:{model.mac.readouts.contains(.activity)},set:{_ in model.mac.toggleReadout(.activity)}))
                        .disabled(!model.mac.readouts.contains(.activity) && model.mac.readouts.count>=StatusReadout.maximum)
                } else {
                    Button(l("Вернуться к моим задачам","Back to my tasks")) {ai.showingExample=false}
                }
            } label: { Image(systemName:"ellipsis.circle").font(.system(size:18)).foregroundStyle(tone.muted) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(l("Настройки центра задач","Task center settings"))
        }
    }

    private var filters: some View {
        HStack(spacing:14) {
            ForEach(Section.allCases,id:\.self) { tab in
                if (tab != .codex || (!demo && ai.feed != nil && !ai.unavailable)) && (tab != .processes || !demo) {
                    let title = switch tab {
                    case .overview: l("Сводка","Overview")
                    case .processes: l("Источники","Sources")
                    case .history: l("История","History")
                    case .usage: l("Токены","Tokens")
                    case .codex: l("Чаты Codex","Codex chats")
                    }
                    Button { section = tab;filter="" } label: {
                        HStack(spacing:5) {
                            Text(title)
                            if tab == .history && !closed.isEmpty { Text("\(closed.count)").foregroundStyle(tone.muted) }
                            if tab == .codex, let feed = ai.feed {
                                Text("\(feed.chats.count)").foregroundStyle(ai.observing ? Color.ice : tone.muted)
                            }
                        }.monospacedDigit().lineLimit(1)
                        .font(.planet(13.5,section == tab ? 675:550))
                        .foregroundStyle(section == tab ? Color.white : tone.muted)
                        .frame(height:40).overlay(alignment:.bottom) {
                            if section == tab { tone.accent.frame(height:2) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(section == tab ? .isSelected : [])
                }
            }
            Spacer(minLength:6)
            if section != .overview && section != .processes {
                Menu {
                    Button(l("Все проекты","All projects")) { filter = "" }
                    Divider()
                    ForEach(projects,id:\.self) { name in Button(name) { filter = name } }
                } label: {
                    Label(filter.isEmpty ? l("Все проекты","All projects") : filter,systemImage:"folder")
                        .lineLimit(1).truncationMode(.middle)
                }.menuStyle(.borderlessButton).frame(minWidth:65,maxWidth:137,alignment:.trailing)
            }
        }
    }

    @ViewBuilder private var archive: some View {
        if closed.isEmpty {
            ContentUnavailableView(model.l("Здесь будут завершённые задачи","Completed tasks will appear here"),
                                   systemImage:"clock.arrow.circlepath")
        } else {
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(closed) { job in
                        Button { detail = job } label: {
                            HStack(spacing:12) {
                                Image(systemName:job.state.symbol).font(.title3).foregroundStyle(job.state.color)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(job.title).font(.headline).lineLimit(1)
                                    Text(job.agent + " · " + job.project).foregroundStyle(model.skin.muted).lineLimit(1)
                                }
                                Spacer()
                                if job.result != nil { Image(systemName:"paperclip").foregroundStyle(Color.ice) }
                                Text(job.date,format:.dateTime.day().month().hour().minute()).foregroundStyle(model.skin.muted)
                                Image(systemName:"chevron.right").font(.caption).foregroundStyle(model.skin.muted)
                            }.padding(.vertical,15).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Color.line.frame(height:1)
                    }
                }.padding(25)
            }
        }
    }

    // Isolated examples. Never persisted, notified, or displayed on the live island.
    static func examples(_ model: EdgeModel) -> [AIJob] {
        let t = model.date.timeIntervalSince1970
        let p = model.l("Выпуск о камерах","Camera episode")
        return [
            AIJob(id:"cut",agent:"FFmpeg",project:p,title:model.l("Рендер анимации","Rendering animation"),
                  detail:model.l("768 из 1 200 кадров","768 of 1,200 frames"),state:.running,updated:t,progress:64),
            AIJob(id:"research",agent:"YSK Agent",project:model.l("Исследование","Research"),title:model.l("Сравнение камер","Comparing cameras"),
                  detail:model.l("Проверены 3 из 4 источников","3 of 4 sources checked"),state:.running,updated:t-40,progress:75,usage:TokenSnapshot(input:6140,output:980,budget:9000)),
            AIJob(id:"design",agent:model.l("Дизайнер","Designer"),project:p,title:model.l("Обложка выпуска","Cover design"),
                  detail:model.l("Выбрать один из двух вариантов","Choose one of two versions"),state:.review,updated:t-150,usage:TokenSnapshot(input:440,output:730)),
            AIJob(id:"text",agent:"Codex",project:p,title:model.l("Сценарий","Script"),
                  detail:model.l("Готовы текст и раскадровка","Script and storyboard ready"),state:.complete,updated:t-300,progress:100,usage:TokenSnapshot(input:2120,output:2155,budget:4000))
        ]
    }
}
