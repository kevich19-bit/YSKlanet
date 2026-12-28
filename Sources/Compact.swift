import SwiftUI
import AppKit

enum QuickPage:String,CaseIterable,Identifiable,Sendable {
    case overview, favorites, project, focus, health, sound, visuals, activity
    var id:String {rawValue}
    var icon:String {
        switch self {
        case .overview:"house"
        case .favorites:"square.grid.2x2"
        case .project:"checklist"
        case .focus:"timer"
        case .health:"waveform.path.ecg"
        case .sound:"speaker.wave.2"
        case .visuals:"paintpalette"
        case .activity:"bell"
        }
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .overview:ru ? "Главная":"Home"
        case .favorites:ru ? "Избранное":"Favorites"
        case .project:ru ? "Проект":"Project"
        case .focus:ru ? "Фокус":"Focus"
        case .health:ru ? "Состояние Mac":"Mac health"
        case .sound:ru ? "Звук":"Sound"
        case .visuals:ru ? "Внешний вид":"Appearance"
        case .activity:ru ? "События":"Activity"
        }
    }
    func advance(_ direction:Int)->Self {
        let pages=Self.allCases
        let now=pages.firstIndex(of:self) ?? 0
        return pages[(now+pages.count+direction%pages.count)%pages.count]
    }
    static func size(for height:CGFloat)->NSSize {
        let h=height.isFinite ? height : 0
        return NSSize(width:372,height:min(614,max(372,floor(h-70))))
    }
}

extension MacDesk {
    var quickPage:QuickPage {
        get {QuickPage(rawValue:choices.tab) ?? .overview}
        set {if choices.tab != newValue.rawValue {choices.tab=newValue.rawValue}}
    }
    var showingStats:Bool {quickVisible && (quickPage == .health || quickPage == .overview)}
    var showingSound:Bool {quickVisible && (quickPage == .sound || quickPage == .overview)}
}

extension StationLink {
    /// Keep a one-glance description in the narrow menu. Full details are in the catalog.
    func quickDetail(_ ru:Bool)->String {
        switch self {
        case .editors:ru ? "Монтаж и макеты":"Video and design apps"
        case .profiles:ru ? "Вид для каждой программы":"Appearance per app"
        case .signals:ru ? "ИИ, рендер и сборки":"AI, renders and builds"
        case .arrange:ru ? "Раскладки, кнопки и микшер":"Layouts, buttons and mixer"
        case .input:ru ? "Касания, повторы и чистка":"Taps, key repeats and cleaning"
        case .media:ru ? "Снимки, текст и запись окна":"Screenshots, OCR and recording"
        case .resume:ru ? "Следующий шаг и материалы":"Next action and working set"
        case .cover:ru ? "Скрыть только YSKlanet":"Hide only YSKlanet"
        case .welcome:ru ? "Подготовить первый проект":"Set up a first project"
        case .watch:ru ? "Рост файла и паузы записи":"File growth and pauses"
        case .audio:ru ? "Выход, громкость и микрофон":"Output, volume and mic"
        default:detail(ru)
        }
    }
}

struct Compact:View {
    let model:EdgeModel
    let size:NSSize
    var close:()->Void
    @State private var searching=false
    @State private var query=""
    @FocusState private var focused:Bool
    var skin:StudioSkin {model.skin}
    var mac:MacDesk {model.mac}
    var tab:QuickPage {mac.quickPage}
    var concealed:Bool {model.prefs.hideIslandContent || !model.canUsePersonalUI}
    var canNavigate:Bool {model.deskSheet==nil && model.canUsePersonalUI && !mac.cleaning.active}
    func l(_ r:String,_ e:String)->String {model.l(r,e)}
    func navigate(_ action:()->Void) {
        guard canNavigate else {return}
        close()
        action()
    }
    func go(_ link:StationLink) {navigate {model.follow(link)}}
    func jump(_ page:Page) {navigate {model.page=page;model.onOpen?()}}
    private func choose(_ page:QuickPage) {
        stopSearch()
        guard tab != page else {return}
        mac.quickPage=page
        if mac.showingStats {model.beat(force:true)}
        if mac.showingSound {model.work.audio.refresh()}
    }
    private func stopSearch() {
        focused=false;searching=false;query=""
    }
    private func beginSearch() {
        searching=true;focused=true
    }
    var body:some View {
        VStack(spacing:0) {
            head
            if model.work.live.isRecording {
                Button {model.work.live.stop()} label:{
                    HStack(spacing:8) {
                        Image(systemName:"stop.circle.fill")
                        Text(l("Остановить запись окна","Stop window recording")).font(.planet(13,700))
                        Spacer()
                    }.padding(.horizontal,12).frame(height:34).background(Color.red.opacity(0.20),in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain).padding(.bottom,9)
            }
            if !canNavigate {
                Spacer()
                Image(systemName:"macwindow").font(.system(size:26)).foregroundStyle(skin.accent).padding(.bottom,10)
                Text(l("Завершите действие в основном окне.","Finish the action in the main window."))
                    .multilineTextAlignment(.center).foregroundStyle(skin.muted)
                Button(l("Показать окно","Show window")){close();model.onOpen?()}
                    .buttonStyle(EdgeButton()).padding(.top,13)
                Spacer()
            } else {
                if searching {searchField} else {pages}
                ScrollView {
                    VStack(alignment:.leading,spacing:11) {
                        if searching {results} else {
                            switch tab {
                            case .overview:MacOverview(model:model,close:close)
                            case .favorites:favorites
                            case .project:project
                            case .focus:focus
                            case .health:health
                            case .sound:sound
                            case .visuals:visuals
                            case .activity:activity
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,13)
                }.id(searching ? "search":tab.id)
                foot
            }
        }
        .font(.planet(13,550)).foregroundStyle(Color.white)
        .padding(.horizontal,15).frame(width:size.width,height:size.height)
        .background(skin.rail).tint(skin.accent)
        .colorScheme(.dark).environment(\.studioSkin,skin).environment(\.locale,model.interfaceLocale)
        .onExitCommand {if searching {stopSearch()} else {close()}}
    }
    private var head:some View {
        HStack(spacing:8) {
            Image(nsImage:planetTemplate(model.mark)).resizable().renderingMode(.template).scaledToFit()
                .frame(width:24,height:24).foregroundStyle(skin.accent).accessibilityHidden(true)
            Text("YSKlanet").font(.wordmark(18,675)).tracking(-0.45)
            Spacer(minLength:0)
            if model.timer.phase == .running || model.timer.phase == .paused {
                Button {choose(.focus)} label:{
                    HStack(spacing:5) {
                        Image(systemName:model.timer.phase == .running ? "timer":"pause.fill").font(.system(size:12))
                        Text(model.text).font(.figures(13,625))
                    }.foregroundStyle(skin.accent)
                }.buttonStyle(.plain).accessibilityLabel(model.timerTitle+" "+model.text)
            }
            if !concealed && model.mayFloatActivity {
                icon(model.background.visible ? "rectangle.fill.on.rectangle.fill":"rectangle.on.rectangle",l("Мини-панель задач","Task panel")) {
                    close()
                    if model.background.visible {model.background.closePanel?()} else {model.background.showPanel?()}
                }
            }
            icon(searching ? "xmark":"magnifyingglass",searching ? l("Закрыть поиск","Close search"):l("Найти инструмент","Find a tool")) {
                if searching {stopSearch()} else {beginSearch()}
            }
            icon("arrow.up.left.and.arrow.down.right",l("Открыть окно","Open window")) {close();model.onOpen?()}
        }.frame(height:52)
    }
    private var pages:some View {
        HStack(spacing:2) {
            ForEach(QuickPage.allCases) {page in
                Button {choose(page)} label:{
                    Image(systemName:page.icon)
                        .font(.system(size:15.5,weight:tab==page ? .semibold:.medium))
                        .frame(maxWidth:.infinity).frame(height:33)
                        .foregroundStyle(tab==page ? skin.accent:skin.muted)
                        .overlay(alignment:.bottom){if tab==page {skin.accent.frame(width:24,height:2)}}
                        .overlay(alignment:.topTrailing) {
                            if page == .activity,!concealed,mac.feed.count>0 {
                                Circle().fill(skin.accent).frame(width:5,height:5).padding(5)
                            }
                        }.contentShape(Rectangle())
                }.buttonStyle(QuickPress()).accessibilityLabel(page.name(model.ru)).help(page.name(model.ru))
                    .accessibilityAddTraits(tab==page ? .isSelected:[])
            }
        }.padding(.vertical,3)
        .overlay(alignment:.bottom){Color.line.frame(height:1).allowsHitTesting(false)}
        .accessibilityElement(children:.contain).accessibilityLabel(l("Разделы","Sections"))
        .accessibilityAdjustableAction {direction in choose(tab.advance(direction == .increment ? 1:-1))}
    }
    private var foot:some View {
        VStack(spacing:0) {
            Color.line.frame(height:1)
            HStack(spacing:7) {
                Button {jump(.settings)} label:{
                    Label(l("Настройки","Settings"),systemImage:"gearshape").font(.planet(13,650)).padding(.horizontal,5).frame(height:31)
                }.buttonStyle(QuickPress())
                Spacer()
                icon("rectangle.slash",l("Скрыть YSKlanet при показе экрана","Hide YSKlanet for screen sharing")){close();model.requestPresentation()}
                icon(model.paused ? "play.circle":"pause.circle",model.paused ? l("Включить эффекты","Resume effects"):l("Пауза эффектов","Pause effects"),active:model.paused) {model.togglePause()}
                icon(concealed ? "eye.slash.fill":"eye",concealed ? l("Показывать данные","Show personal content"):l("Скрыть данные в панели и островке","Hide content in the panel and island"),active:concealed) {model.prefs.hideIslandContent.toggle()}
                Divider().frame(height:16).padding(.horizontal,5)
                icon("power",l("Завершить YSKlanet","Quit YSKlanet")){close();model.onQuit?()}
            }.frame(height:51)
        }.foregroundStyle(skin.muted)
    }
    private var searchField:some View {
        HStack(spacing:10) {
            Image(systemName:"magnifyingglass").foregroundStyle(skin.muted)
            TextField(l("Искать по инструментам","Find a tool"),text:$query).focused($focused)
                .textFieldStyle(.plain).font(.planet(14)).onSubmit {
                    if let first=matches.first {go(first)}
                }.onChange(of:query){_,q in if q.count>80 {query=String(q.prefix(80))}}
        }.padding(.horizontal,12).frame(height:41).background(skin.surface,in:RoundedRectangle(cornerRadius:10))
    }
    private var matches:[StationLink] {StationLink.matches(query)}
    @ViewBuilder private var results:some View {
        heading(l("Инструменты","Tools"),detail:String(matches.count))
        if matches.isEmpty {hint(l("Совпадений нет. Попробуйте другое слово.","No matches. Try another word."))}
        else {links(matches)}
    }
    private var favorites:some View {
        Group {
            HStack {
                heading(tab.name(model.ru))
                if mac.hasProjectSet && !concealed {
                    Text(model.project.title).font(.planet(12.5)).foregroundStyle(skin.muted).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength:2)
                Button(l("Изменить","Edit")) {navigate{model.openMac(.catalog)}}.buttonStyle(.plain)
                    .font(.planet(12.5,650)).foregroundStyle(skin.accent)
            }
            if mac.favorites.isEmpty {
                hint(l("Закрепите до восьми инструментов или выберите готовый набор.","Pin up to eight tools or choose a preset."))
            } else {
                links(mac.favorites,shortcuts:mac.hotkeys.count>0)
            }
            Button {navigate {model.openMac(.catalog)}} label:{
                HStack(spacing:10) {
                    Image(systemName:"square.grid.3x3").frame(width:20).foregroundStyle(skin.accent)
                    Text(l("Все инструменты","All tools")).font(.planet(13,625))
                    Spacer()
                    Text(String(StationLink.allCases.count)).font(.figures(12,575)).foregroundStyle(skin.muted)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundStyle(skin.muted)
                }.padding(.horizontal,12).frame(height:39).contentShape(Rectangle())
            }.buttonStyle(QuickPress())
        }
    }
    func heading(_ title:String,detail:String?=nil)->some View {
        HStack(alignment:.firstTextBaseline,spacing:9) {
            Text(title).font(.planet(16,750)).tracking(-0.25)
            if let detail {Text(detail).font(.figures(12,550)).foregroundStyle(skin.muted)}
        }
        .padding(.horizontal,3).padding(.vertical,1)
    }
    func group<Content:View>(@ViewBuilder _ content:()->Content)->some View {
        VStack(spacing:0,content:content).frame(maxWidth:.infinity)
            .background(skin.background.opacity(0.55))
            .overlay(alignment:.top){Color.line.frame(height:1).allowsHitTesting(false)}
            .overlay(alignment:.bottom){Color.line.frame(height:1).allowsHitTesting(false)}
    }
    func separator(_ x:CGFloat=13)->some View {Color.line.frame(height:1).padding(.leading,x)}
    private func shortName(_ link:StationLink)->String {
        switch link {
        case .shelf:l("Полка","Shelf")
        case .watch:l("Экспорт","Exports")
        case .audio:l("Звук","Audio")
        case .arrange:l("Микшер","Mixer")
        case .monitor:l("Мониторинг","Stats")
        case .devices:l("Устройства","Devices")
        case .player:l("Плеер","Player")
        case .display:l("Экран","Display")
        case .gestures:l("Жесты","Gestures")
        case .style:l("Темы","Themes")
        default:link.title(model.ru)
        }
    }
    private func jumpLinks(_ items:[StationLink])->some View {
        HStack(spacing:4) {
            ForEach(items) {link in
                Button {go(link)} label: {
                    VStack(spacing:6) {
                        Image(systemName:link.symbol).font(.system(size:16,weight:.medium))
                            .foregroundStyle(skin.accent).frame(height:20)
                        Text(shortName(link)).font(.planet(12.5,625)).foregroundStyle(skin.muted)
                            .lineLimit(1).minimumScaleFactor(0.90)
                    }.frame(maxWidth:.infinity).frame(height:57).contentShape(Rectangle())
                }.buttonStyle(QuickPress()).help(link.detail(model.ru))
                    .accessibilityLabel(link.title(model.ru))
            }
        }
        .overlay(alignment:.top){Color.line.frame(height:1).allowsHitTesting(false)}
    }
    @ViewBuilder func links(_ items:[StationLink],shortcuts:Bool=false)->some View {
        if !searching && [.project,.health,.sound,.visuals].contains(tab) {
            jumpLinks(items)
        } else {
            list(items,shortcuts:shortcuts)
        }
    }
    private func list(_ items:[StationLink],shortcuts:Bool)->some View {
        let verbose=searching || (items.count<8 && size.height>=605) || items.count<=5
        let height:CGFloat=verbose ? 54:(size.height<605 ? 36:42)
        return group {
            ForEach(items) {link in
                if items.first != link {separator(44)}
                Button {go(link)} label: {
                    HStack(spacing:10) {
                        Image(systemName:link.symbol).font(.system(size:16,weight:.medium))
                            .foregroundStyle(skin.muted).frame(width:21)
                        VStack(alignment:.leading,spacing:2) {
                            Text(link.title(model.ru)).font(.planet(13.5,675)).lineLimit(1)
                            if verbose {
                                Text(link.quickDetail(model.ru)).font(.planet(11.5,500)).foregroundStyle(skin.muted)
                                    .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                            }
                        }
                        Spacer(minLength:2)
                        if shortcuts,let index=items.firstIndex(of:link) {
                            Text(mac.hotkeys.chord.rawValue+String(index+1)).font(.figures(11.5)).foregroundStyle(skin.muted)
                        }
                        Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundStyle(skin.muted)
                    }.padding(.horizontal,12).frame(height:height).contentShape(Rectangle())
                }.buttonStyle(QuickPress()).help(link.detail(model.ru))
            }
        }
    }
    func icon(_ symbol:String,_ title:String,active:Bool=false,action:@escaping ()->Void)->some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:15,weight:.medium)).frame(width:30,height:30)
                .foregroundStyle(active ? skin.accent:skin.muted).contentShape(Rectangle())
        }.buttonStyle(QuickPress()).accessibilityLabel(title).help(title)
    }
    func hint(_ value:String)->some View {
        Text(value).font(.planet(12.5,500)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
            .padding(.horizontal,4)
    }
}

struct QuickPress:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        QuickHighlight(configuration:configuration)
    }
    private struct QuickHighlight:View {
        let configuration:ButtonStyleConfiguration
        @State var hovered=false
        func makeOpacity()->Double {configuration.isPressed ? 0.14:(hovered ? 0.066:0)}
        var body:some View {
            configuration.label.background(Color.white.opacity(makeOpacity()),in:RoundedRectangle(cornerRadius:8))
                .onHover {hovered=$0}
        }
    }
}
