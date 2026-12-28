import SwiftUI
import AppKit

struct ActivityOverview:View {
    let model:EdgeModel
    let demo:Bool
    let digest:ActivityDigest
    let show:(AIJob)->Void
    @State private var phase:ActivityPhase?
    @State private var query=""
    @State private var project=""
    @FocusState private var searchFocus:Bool
    private var skin:StudioSkin {model.skin}
    private var jobs:[AIJob] {demo ? AICenter.examples(model):model.ai.jobs}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var titles:[String] {
        Set(digest.lines.map(\.project).filter{!$0.isEmpty}).sorted {$0.localizedStandardCompare($1) == .orderedAscending}
    }
    private var available:[ActivityPhase] {
        ActivityPhase.allCases.filter{digest.counts[$0,default:0]>0}
    }
    private func clear() {phase=nil;project="";query="";searchFocus=false}
    var body:some View {
        GeometryReader { geo in
            let side=min(310,max(198,geo.size.width*0.302))
            HStack(spacing:0) {
                overview(geo.size,side:side)
                    .frame(width:side,height:geo.size.height)
                Color.line.frame(width:1)
                VStack(spacing:0) {
                    if digest.lines.isEmpty {start}
                    else {
                        filterBar
                        results
                    }
                    if !demo {footer}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .onChange(of:demo){clear()}
        .onChange(of:titles){if !titles.contains(project){project=""}}
        .onChange(of:available){if let phase,!available.contains(phase){self.phase=nil}}
    }

    private func overview(_ size:CGSize,side:CGFloat)->some View {
        let dim=min(side*0.96,max(143,size.height*0.40))
        return VStack(spacing:0) {
            if model.mark != .quiet {
                OrbitArt(model:model)
                .frame(width:dim,height:dim)
                .overlay {
                    if !demo && (model.mac.choices.globeScroll==true || model.mac.choices.threeTap) {
                        GlobeInput(model:model) {direction,vertical in
                            phase=ActivityPhase.next(after:phase,in:available,direction:direction)
                            if model.prefs.design.turn == .off {model.turn(direction,vertical:vertical)}
                        }
                    }
                }
                .frame(maxWidth:.infinity)
                .padding(.top,min(23,max(8,size.height*0.025)))
                .padding(.bottom,5)
            } else {
                Text(l("По состоянию","Filter by status")).font(.planet(14.5,650))
                    .frame(maxWidth:.infinity,alignment:.leading).padding(20)
            }
            if !digest.lines.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:4) {
                        countRow(nil,l("Все задачи","All tasks"),digest.lines.count)
                        Color.line.frame(height:1).padding(.horizontal,9).padding(.vertical,4)
                        ForEach(available,id:\.self) { state in
                            countRow(state,state.label(model.ru),digest.counts[state,default:0])
                        }
                    }.padding(.horizontal,side>242 ? 19:10)
                }.scrollBounceBehavior(.basedOnSize)
            } else {
                VStack(spacing:9) {
                    Text("YSKlanet").font(.wordmark(22,675)).tracking(-0.65)
                    Text(l("На этом Mac","On this Mac")).font(.planet(12.5)).foregroundStyle(skin.muted)
                }.padding(.top,8)
                Spacer(minLength:0)
            }
            if !demo {sourceMenu}
        }
        .frame(maxHeight:.infinity,alignment:.top)
        .background(skin.rail.opacity(0.39))
    }
    private func countRow(_ key:ActivityPhase?,_ text:String,_ count:Int)->some View {
        let active=phase==key
        return Button {
            if key==nil {clear()}
            else {phase=active ? nil:key}
        } label:{
            HStack(spacing:8) {
                if let key {Circle().fill(key.tint(skin)).frame(width:6,height:6).accessibilityHidden(true)}
                Text(text).font(.planet(13,active ? 700:550)).foregroundStyle(active ? .white:skin.muted).lineLimit(1)
                    .minimumScaleFactor(.init(0.94))
                Spacer(minLength:3)
                Text(String(count)).font(.figures(13,625)).foregroundStyle(active ? .white:skin.muted)
            }.padding(.horizontal,10).frame(height:33)
                .background(active ? Color.white.opacity(0.070):Color.clear,in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
    }
    private var sourceMenu:some View {
        Menu {
            ForEach(ActivitySource.allCases){source in
                Toggle(source.label(model.ru),isOn:Binding(get:{model.mac.choices.includes(source)},
                    set:{model.mac.choices.setActivity(source,show:$0)}))
                    .disabled(model.mac.choices.includes(source) && ActivitySource.allCases.filter{model.mac.choices.includes($0)}.count == 1)
            }
            Divider()
            Button(l("Показать все источники","Show all sources")){model.mac.choices.hiddenActivities=nil}
            if !model.background.watched.isEmpty {
                Divider()
                ForEach(model.background.watched){item in
                    Button(l("Перестать следить за ","Stop following ")+item.title){model.background.remove(item.id)}
                }
            }
        } label:{
            HStack(spacing:8){
                Image(systemName:"slider.horizontal.3")
                Text(l("Состав сводки","Overview settings")).font(.planet(12.5,600))
                if let hidden=model.mac.choices.hiddenActivities {
                    Text(String(ActivitySource.allCases.count-hidden.count)).font(.figures(12,575))
                }
            }.foregroundStyle(skin.muted)
        }.fixedSize().menuStyle(.borderlessButton).frame(maxWidth:.infinity,alignment:.leading).padding(.leading,23).frame(height:49)
            .help(l("Фильтр сводки и мини-панели. Задачи продолжат работу.","A filter for the summary and mini panel. Jobs keep running."))
    }
    private var filterBar:some View {
        HStack(spacing:9) {
            Image(systemName:"magnifyingglass").foregroundStyle(skin.muted)
            TextField(l("Найти задачу","Find task"),text:$query).textFieldStyle(.plain)
                .font(.planet(13.5)).focused($searchFocus)
                .onChange(of:query){if query.count>128 {query=String(query.prefix(128))}}
                .onExitCommand {query="";searchFocus=false}
            if !query.isEmpty {
                FlatIcon(symbol:"xmark.circle.fill",label:l("Очистить","Clear")){query=""}
            }
            if titles.count>1 {
                Menu {
                    Button(l("Все проекты","All projects")){project=""}
                    Divider()
                    ForEach(titles,id:\.self) {name in Button(name){project=name}}
                } label:{
                    HStack(spacing:6){
                        Image(systemName:"folder")
                        Text(project.isEmpty ? l("Все проекты","All projects"):project).lineLimit(1).truncationMode(.middle)
                        Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold))
                    }.font(.planet(12.5,575)).foregroundStyle(project.isEmpty ? skin.muted:skin.accent)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(maxWidth:145,alignment:.trailing)
            }
        }.frame(height:54).padding(.horizontal,22)
            .overlay(alignment:.bottom){Color.line.frame(height:1)}
    }
    @ViewBuilder private var results:some View {
        let rows=digest.matching(query,phase:phase,project:project)
        if rows.isEmpty {
            VStack(spacing:12) {
                Text(l("Нет совпадений","No matches")).font(.planet(16,675))
                Button(l("Сбросить фильтры","Reset filters"),action:clear).buttonStyle(EdgeButton())
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(rows){item in
                        ActivityResult(model:model,item:item,demo:demo) {
                            if case .job(let id)=item.id,let job=jobs.first(where:{$0.id==id}) {show(job)}
                            else if !demo {
                                if item.id == .feed {model.pickStatuses()} else {model.openActivity(item.id)}
                            }
                        }
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var start:some View {
        VStack(alignment:.leading,spacing:12) {
            Spacer(minLength:10)
            Text(l("Что отслеживать?","What would you like to track?")).font(.planet(22,725)).tracking(-0.4)
                .fixedSize(horizontal:false,vertical:true)
            Text(l("Здесь видны сроки, таймеры и работа в фоне. Чтобы оставить список поверх окон, откройте мини-панель.",
                   "See deadlines, timers and work in progress. Open the mini panel to keep the list above other windows."))
                .font(.planet(13.5,500)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
            VStack(spacing:0) {
                option("calendar",l("Добавить срок в проект","Set a project deadline")) {model.openAgenda()}
                option("arrow.down.doc",l("Отслеживать файл","Watch a file")) {
                    model.mac.choices.setActivity(.exports,show:true)
                    model.selectExport()
                }
                option("folder.badge.plus",l("Подключить папку YSK Status","Link a YSK Status folder")){model.pickStatuses()}
            }.padding(.top,5)
            Button(l("Посмотреть пример","See example")){model.ai.showingExample=true}
                .buttonStyle(.plain).foregroundStyle(skin.accent).font(.planet(13.5,650)).padding(.top,4)
            Spacer(minLength:12)
        }.padding(.horizontal,30).frame(maxWidth:560,maxHeight:.infinity,alignment:.leading)
    }
    private func option(_ icon:String,_ text:String,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            HStack(spacing:12) {
                Image(systemName:icon).frame(width:20).foregroundStyle(skin.accent)
                Text(text).font(.planet(13.5,625)).lineLimit(1)
                Spacer(minLength:0)
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(skin.muted)
            }.frame(height:43).contentShape(Rectangle()).overlay(alignment:.bottom){Color.line.frame(height:1)}
        }.buttonStyle(.plain)
    }
    private var footer:some View {
        HStack(spacing:9) {
            if model.ai.unavailable {
                Image(systemName:"exclamationmark.triangle").foregroundStyle(skin.accent)
                Text(l("Статусы недоступны","Feed unavailable"))
                Spacer(minLength:8)
                Button(l("Выбрать папку","Choose folder")){model.pickStatuses()}.buttonStyle(.plain).foregroundStyle(skin.accent)
            } else if model.ai.folder != nil {
                Circle().fill(Color(hex:0x8ACEB2)).frame(width:6,height:6)
                Text(model.ai.observing ? l("Наблюдение Codex","Watching Codex"):"YSK Status")
                Spacer(minLength:5)
                if let latest = model.ai.jobs.first {
                    if Calendar.current.isDate(model.date,inSameDayAs:latest.date) {
                        Text(l("Последняя запись ","Latest entry "))+Text(latest.date,style:.time)
                    } else {
                        Text(latest.date,format:.dateTime.day().month().hour().minute())
                    }
                }
                FlatIcon(symbol:"arrow.clockwise",label:l("Обновить","Refresh")){model.ai.reload()}
            } else {
                Image(systemName:"internaldrive")
                Text(l("Локальные задачи","Local tasks"))
                Spacer(minLength:4)
                if !digest.lines.isEmpty {
                    Button(l("Подключить YSK Status…","Link YSK Status…")){model.pickStatuses()}.buttonStyle(.plain).foregroundStyle(skin.accent)
                }
            }
        }.font(.planet(12,575)).lineLimit(1).foregroundStyle(skin.muted)
            .padding(.horizontal,22).frame(height:49)
            .overlay(alignment:.top){Color.line.frame(height:1)}
    }
}

private struct ActivityResult:View {
    let model:EdgeModel
    let item:ActivityLine
    let demo:Bool
    let open:()->Void
    @State private var hover=false
    private var skin:StudioSkin {model.skin}
    private var color:Color {item.phase.tint(skin)}
    private var pinned:Bool {!demo && model.background.order==item.id}
    private var trace:[TaskChange] {
        guard !demo,case .job(let id)=item.id,item.phase != .stale else {return []}
        return Array(model.ai.changes.lazy.filter{$0.code==id}.suffix(8))
    }
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        HStack(spacing:4) {
            Button(action:open) {
                HStack(alignment:.top,spacing:13) {
                    Image(systemName:item.statusIcon).font(.system(size:16,weight:.medium))
                        .frame(width:22,height:20).foregroundStyle(color).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:6) {
                        HStack(alignment:.firstTextBaseline,spacing:9) {
                            Text(item.title).font(.planet(15.5,675)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength:0)
                            Text(item.state).font(.planet(12.5,625)).foregroundStyle(color).lineLimit(1).layoutPriority(1)
                        }
                        HStack(alignment:.firstTextBaseline,spacing:8) {
                            Text(item.description(model.ru)).font(.planet(12.5,500)).foregroundStyle(skin.muted)
                                .lineLimit(1).truncationMode(.tail)
                            Spacer(minLength:0)
                            if let percent=item.percent {
                                Text("\(percent)%").font(.figures(12,600)).foregroundStyle(color).layoutPriority(1)
                            }
                        }
                        HStack(alignment:.center,spacing:8) {
                            Text(item.project).font(.planet(11.5,575)).lineLimit(1).foregroundStyle(skin.muted)
                            if let when=item.when {
                                Text("·").foregroundStyle(skin.muted)
                                Group {
                                if Calendar.current.isDate(model.date,inSameDayAs:when) {
                                    Text(when,style:.time)
                                } else {
                                    Text(when,format:.dateTime.day().month(.twoDigits).hour().minute())
                                }
                            }.font(.figures(10.5,500)).foregroundStyle(skin.muted)
                            }
                            Spacer(minLength:0)
                            if let percent=item.percent,item.phase != .recent {
                                let points=trace
                                if points.compactMap(\.percentage).count>=2 {
                                    ProgressTrace(data:points,accent:color).frame(width:78,height:16)
                                } else {
                                    AIMeter(value:percent,color:color).frame(width:88).layoutPriority(1)
                                }
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,17).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityElement(children:.combine).help(item.title+"\n"+item.description(model.ru))
            if !demo && !model.prefs.hideIslandContent {
                FlatIcon(symbol:pinned ? "pin.fill":"pin",label:pinned ? l("Открепить","Unpin"):l("Закрепить в сводке","Keep on top"),
                    color:pinned ? skin.accent:skin.muted) {model.pinActivity(item.id)}
                    .opacity(pinned || hover ? 1:0.6)
            }
        }.padding(.leading,20).padding(.trailing,demo ? 24:10)
            .overlay(alignment:.bottom){Color.line.frame(height:1).padding(.leading,55)}
            .background(hover ? Color.white.opacity(0.035):Color.clear)
            .onHover {hover=$0}
            .contextMenu {
                Button(l("Открыть","Open"),action:open)
                if !demo && !model.prefs.hideIslandContent {
                    Button(pinned ? l("Открепить","Unpin"):l("Оставить сверху","Keep on top")){model.pinActivity(item.id)}
                    RevisitActions(model:model,item:item)
                    if case .step = item.id {
                        Button(l("Отметить выполненной","Mark complete")){model.completeActivity(item.id)}
                    }
                    if item.percent != nil && (item.phase == .running || (item.id == .focus && item.phase == .waiting)) {
                        Button(l("Примерить на краю · 20 с","Preview at edge · 20 s")) {model.tryActivityOnEdge(item.id)}
                            .disabled(model.tryOn != nil || !model.animating || model.deskSheet != nil)
                    }
                    if item.id == .focus {Button(model.playTitle) {model.startTimer()}}
                    if case .application(let id) = item.id {
                        Button(l("Завершить наблюдение","Stop watching")){model.background.remove(id)}
                    }
                    if case .file(let id) = item.id {
                        Button(l("Завершить наблюдение","Stop watching")){model.work.exports.remove(id)}
                    }
                    if case .job(let id) = item.id,model.ai.active.contains(where:{$0.id==id}) {
                        Button(l("Показать на островке","Show on island")){model.ai.selected=id;model.presentAIIsland()}
                    }
                }
            }
    }
}

struct FollowPicker:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var choices:[NSRunningApplication]=[]
    private var desk:BackgroundDesk {model.background}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private func refresh() {
        guard model.mayFloatActivity else {choices=[];return}
        choices=NSWorkspace.shared.runningApplications.filter{desk.canFollow($0) && !($0.localizedName ?? "").isEmpty}
            .sorted{($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Text(l("Следить за приложением","Follow an app")).font(.planet(19,725))
                Spacer()
                Text("\(desk.watched.count)/\(FollowedApplication.maximum)").font(.figures(12,575))
                FlatIcon(symbol:"arrow.clockwise",label:l("Обновить","Refresh"),action:refresh)
            }
            Text(l("До четырёх приложений на шесть часов. Видно, когда программа закрылась. Содержимое окон и результат работы не считываются.",
                   "Follow up to four apps for six hours. Reports app exit only. Window contents and job results stay private."))
                .foregroundStyle(model.skin.muted).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                LazyVStack(spacing:1) {
                    ForEach(desk.watched) {app in
                        HStack {
                            Text(app.title).lineLimit(1)
                            Spacer()
                            Button(l("Убрать","Remove")) {desk.remove(app.id);refresh()}.buttonStyle(EdgeButton())
                        }.padding(.horizontal,10).frame(height:42)
                    }
                    if !desk.watched.isEmpty {Color.line.frame(height:1)}
                    ForEach(choices,id:\.processIdentifier){app in
                        Button {
                            guard model.mayFloatActivity,desk.canFollow(app) else {refresh();return}
                            model.mac.choices.setActivity(.applications,show:true)
                            desk.follow(app)
                            refresh()
                        } label:{
                            HStack {
                                if let icon=app.icon {Image(nsImage:icon).resizable().frame(width:24,height:24)}
                                Text(app.localizedName ?? "").lineLimit(1)
                                Spacer()
                                Image(systemName:"plus").foregroundStyle(model.skin.accent)
                            }.padding(.horizontal,10).frame(height:40).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(height:222).background(model.skin.rail,in:RoundedRectangle(cornerRadius:9))
            HStack {
                Text(l("При блокировке список очищается.","Cleared when Mac locks.")).font(.planet(12)).foregroundStyle(model.skin.muted)
                Spacer()
                Button(l("Готово","Done")){dismiss()}.keyboardShortcut(.cancelAction).buttonStyle(EdgeButton(tint:model.skin.accent))
            }
        }.font(.planet(13)).padding(22).frame(width:460).background(model.skin.background).foregroundStyle(.white)
            .environment(\.studioSkin,model.skin).preferredColorScheme(.dark)
            .onAppear(perform:refresh).onChange(of:desk.epoch){choices=[];dismiss()}
            .onChange(of:model.mayFloatActivity){if !model.mayFloatActivity {choices=[];dismiss()}}
    }
}

extension ActivityPhase {
    /// Nil is the real "All tasks" filter. Every displayed row is also directly accessible.
    static func next(after current:Self?,in options:[Self],direction:Int)->Self? {
        guard !options.isEmpty else {return nil}
        let index=current.flatMap{options.firstIndex(of:$0)}.map{$0+1} ?? 0
        let next=(index+(direction>=0 ? 1:-1)+options.count+1)%(options.count+1)
        return next==0 ? nil:options[next-1]
    }
}

/// Receives only events routed to the globe in our own window. Never installs a monitor.
private struct GlobeInput:NSViewRepresentable {
    let model:EdgeModel
    let choose:(Int,Bool)->Void
    func makeNSView(context:Context)->Surface {Surface(frame:.zero)}
    func updateNSView(_ v:Surface,context:Context) {
        v.model=model
        v.choose=choose
        let taps=model.mac.choices.threeTap && model.prefs.gestures.enabled
        if taps != v.taps {
            v.taps=taps
            v.allowedTouchTypes=taps ? [.indirect]:[]
            v.fingers.cancel()
        }
        let scrolling=model.mac.choices.globeScroll==true
        if v.scrolling != scrolling {
            v.scrolling=scrolling
            v.gate=ScrollGate()
        }
        v.toolTip=scrolling ? model.l("Прокрутите для смены фильтра","Scroll to switch task filters"):nil
    }
    static func dismantleNSView(_ v:Surface,coordinator:()) {
        v.fingers.cancel()
        v.choose=nil
        v.model=nil
    }
    final class Surface:NSView {
        weak var model:EdgeModel?
        var choose:((Int,Bool)->Void)?
        var taps=false
        var scrolling=false
        var gate=ScrollGate()
        let fingers=TouchRelay()
        override var mouseDownCanMoveWindow:Bool {false}
        private var eligible:EdgeModel? {
            guard let m=model,window?.isKeyWindow==true,m.page == .ai,m.deskSheet==nil,
                  m.running,!m.mac.cleaning.active,!m.ai.showingExample else {return nil}
            return m
        }
        private func touch(_ event:NSEvent) {
            guard taps,let m=eligible else {fingers.cancel();return}
            fingers.sample(event,in:self,model:m)
        }
        override func touchesBegan(with event:NSEvent){touch(event)}
        override func touchesMoved(with event:NSEvent){touch(event)}
        override func touchesEnded(with event:NSEvent){touch(event)}
        override func touchesCancelled(with event:NSEvent){fingers.cancel()}
        override func scrollWheel(with event:NSEvent) {
            guard scrolling,let m=eligible,m.mac.choices.globeScroll==true,
                  event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty else {
                gate=ScrollGate();super.scrollWheel(with:event);return
            }
            if event.phase.contains(.cancelled) {gate=ScrollGate();return}
            guard let item=gate.receive(dx:event.scrollingDeltaX,dy:event.scrollingDeltaY,now:event.timestamp,
                precise:event.hasPreciseScrollingDeltas,began:event.phase.contains(.began),
                momentum:!event.momentumPhase.isEmpty,cancelled:false) else {return}
            choose?(item.direction,item.vertical)
        }
    }
}
