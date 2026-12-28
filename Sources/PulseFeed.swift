import SwiftUI
import Foundation
import Observation

struct Pulse:Identifiable,Equatable,Sendable {
    enum Source:String,CaseIterable,Sendable {
        case focus,device,export,movie,assistant,maintenance,display,temperature,notice,project,application
        var icon:String {
            switch self {
            case .focus:"timer"
            case .device:"cable.connector"
            case .export:"arrow.down.circle"
            case .movie:"film"
            case .assistant:"terminal"
            case .notice:"text.viewfinder"
            case .project:"checklist"
            case .application:"app"
            case .maintenance:"folder.badge.gearshape"
            case .display:"display"
            case .temperature:"thermometer.medium"
            }
        }
    }
    let id=UUID()
    let source:Source
    let message:String
    let date:Date
    let at:TimeInterval
    var line:String {date.formatted(date:.omitted,time:.shortened)+"  ·  "+message}
    func compact(_ ru:Bool)->String {
        source == .notice ? (ru ? "Фрагмент уведомления":"Notification crop"):message
    }
    func displayed(revealing:UUID?,ru:Bool)->String {
        source == .notice && id != revealing ? compact(ru):message
    }
    static func redactDigits(_ value:String)->String {
        var result=String.UnicodeScalarView()
        var inNumber=false
        for scalar in sanitize(value).unicodeScalars {
            if CharacterSet.decimalDigits.contains(scalar) {
                if !inNumber {result.append("•")}
                inNumber=true
            } else {
                result.append(scalar)
                inNumber=false
            }
        }
        return String(result)
    }
    static func sanitize(_ value:String)->String {
        var result=String.UnicodeScalarView()
        for scalar in value.unicodeScalars.prefix(320) {
            if scalar.properties.generalCategory == .format {continue}
            if CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) {
                if result.last != " " {result.append(" ")}
            } else {result.append(scalar)}
        }
        return String(result).trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

@Observable @MainActor
final class PulseFeed {
    static let maximum=30
    static let lifetime:TimeInterval=900
    private(set) var rows:[Pulse]=[]
    private(set) var pinned=Set<UUID>()
    let draft=NoticeDraft()
    private(set) var revealing:UUID?
    @ObservationIgnored private var hideAt:TimeInterval=0
    func conceal() {
        if revealing != nil {revealing=nil}
        hideAt=0
    }
    func reveal(_ item:Pulse,at now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        let closing=revealing==item.id
        conceal()
        expire(now)
        guard !closing,now.isFinite,now>=item.at,item.source == .notice,rows.contains(item) else {return}
        revealing=item.id
        hideAt=now+20
    }
    static func mayCopy(_ items:[Pulse])->Bool {
        !items.isEmpty && items.count<=maximum && (items.count==1 || !items.contains{$0.source == .notice})
    }
    var ordered:[Pulse] {rows.filter{pinned.contains($0.id)} + rows.filter{!pinned.contains($0.id)}}
    func pin(_ item:Pulse) {
        guard rows.contains(where:{$0.id==item.id}) else {return}
        if pinned.contains(item.id) {pinned.remove(item.id)}
        else if pinned.count<5 {pinned.insert(item.id)}
    }
    var count:Int {rows.count}
    func emit(_ source:Pulse.Source,_ value:String,at now:TimeInterval=ProcessInfo.processInfo.systemUptime,
              date:Date=Date()) {
        guard now.isFinite else {return}
        expire(now)
        let message=Pulse.sanitize(value)
        guard !message.isEmpty else {return}
        if let latest=rows.first,latest.source==source,latest.message==message,now-latest.at<2 {return}
        rows.insert(Pulse(source:source,message:message,date:date,at:now),at:0)
        while rows.count>Self.maximum {
            if let index=rows.lastIndex(where:{!pinned.contains($0.id)}) {rows.remove(at:index)}
            else {pinned.remove(rows.removeLast().id)}
        }
        if let revealing,!rows.contains(where:{$0.id==revealing}) {conceal()}
    }
    func expire(_ now:TimeInterval) {
        if revealing != nil && (!now.isFinite || now>=hideAt || now<hideAt-20) {conceal()}
        guard let oldest=rows.last,let first=rows.first else {return}
        guard now.isFinite,now>=first.at else {clear();return}
        if now-oldest.at>=Self.lifetime {
            rows.removeAll{now-$0.at>=Self.lifetime}
            pinned.formIntersection(rows.map(\.id))
            if let revealing,!rows.contains(where:{$0.id==revealing}) {conceal()}
        }
    }
    func remove(_ id:UUID) {
        if revealing==id {conceal()}
        rows.removeAll{$0.id==id};pinned.remove(id)
    }
    func clear() {
        conceal()
        draft.clear()
        if !rows.isEmpty {rows=[]}
        if !pinned.isEmpty {pinned=[]}
    }
}

extension EdgeModel {
    func post(_ source:Pulse.Source,_ value:String) {
        guard running,!prefs.hideIslandContent,mac.choices.personalFeed else {return}
        mac.feed.emit(source,value)
    }
    func copyPulses(_ items:[Pulse],includeTime:Bool=true) {
        mac.feed.expire(ProcessInfo.processInfo.systemUptime)
        guard running,!prefs.hideIslandContent,mac.choices.personalFeed,PulseFeed.mayCopy(items),
              items.allSatisfy({mac.feed.rows.contains($0)}) else {return}
        let text=items.map{includeTime ? $0.line:$0.message}.joined(separator:"\n")
        copyText(text,localOnly:items.contains{$0.source == .notice})
    }
    func goToPulse(_ item:Pulse) {
        switch item.source {
        case .assistant,.application:revealSummary()
        case .project:follow(.projects)
        case .notice:openMac(.feed)
        case .focus:page = .focus;onOpen?()
        case .device:openTool(.devices)
        case .export:openTool(.watch)
        case .movie:openTool(.media)
        case .maintenance:openMac(.cleaner)
        case .display:openMac(.display)
        case .temperature:page = .monitor;onOpen?()
        }
    }
}

struct PulseView:View {
    let model:EdgeModel
    @State private var query=""
    @State private var filter=0
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        @Bindable var desk=model.mac
        let feed=desk.feed
        let matches=feed.ordered.filter{item in
            (query.isEmpty || item.displayed(revealing:feed.revealing,ru:model.ru).localizedStandardContains(query)) &&
            (filter==0 || (filter==1 && feed.pinned.contains(item.id)) || (filter==2 && item.source == .notice))
        }
        let general=matches.filter{$0.source != .notice}
        HStack {
            ToolHeading(name:l("События YSKlanet","YSKlanet activity"))
            Spacer()
            Button(l("Очистить","Clear")){feed.clear()}.buttonStyle(EdgeButton()).disabled(feed.rows.isEmpty)
        }
        Block {
            CheckRow(icon:"bell",title:l("Сохранять события сеанса","Keep recent events"),
                 detail:l("До 30 сообщений за 15 минут в памяти. Сон и скрытие данных очищают список.",
                          "Up to 30 messages in memory for 15 minutes. Sleep and privacy mode clear the list."),
                 value:$desk.choices.personalFeed)
        }
        if desk.choices.personalFeed && !model.prefs.hideIslandContent {
            NoticeImport(model:model)
        }
        if model.prefs.hideIslandContent {
            ToolHint(value:l("Включено скрытие данных островка. История приостановлена.","Island details are hidden. Activity is paused."),warning:true)
        }
        if !feed.rows.isEmpty {
            HStack(spacing:10) {
                TextField(l("Поиск по событиям","Filter events"),text:$query).textFieldStyle(.roundedBorder)
                    .onChange(of:query){_,v in if v.count>100 {query=String(v.prefix(100))}}
                Picker(l("Источник","Show"),selection:$filter) {
                    Text(l("Все","All")).tag(0)
                    Text(l("Закреплённые","Pinned")).tag(1)
                    Text(l("Уведомления","Notifications")).tag(2)
                }.labelsHidden().frame(width:142)
                if filter != 2 {
                    Button(l("Копировать · ","Copy · ")+String(general.count)){model.copyPulses(general)}
                        .buttonStyle(EdgeButton()).disabled(general.isEmpty)
                        .help(l("Только события YSKlanet","YSKlanet events only"))
                }
            }
            Block {
                ForEach(Array(matches.enumerated()),id:\.element.id) {i,item in
                    if i>0 {Rule()}
                    let visible=item.id==feed.revealing
                    let title=item.displayed(revealing:feed.revealing,ru:model.ru)
                    ToolEntry(symbol:item.source.icon,title:title,
                              subtitle:item.date.formatted(date:.omitted,time:.standard),tint:model.skin.accent) {
                        let isPinned=feed.pinned.contains(item.id)
                        FlatIcon(symbol:isPinned ? "pin.fill":"pin",label:isPinned ? l("Открепить","Unpin"):l("Закрепить","Pin")) {
                            feed.pin(item)
                        }.disabled(!isPinned && feed.pinned.count>=5)
                        if item.source == .notice {
                            FlatIcon(symbol:visible ? "eye.slash":"eye",label:visible ? l("Скрыть","Hide"):
                                     l("Показать на 20 с","Reveal for 20 s")) {feed.reveal(item)}
                        } else {
                            FlatIcon(symbol:"arrow.up.right",label:l("К инструменту","Open tool")) {model.goToPulse(item)}
                        }
                        FlatIcon(symbol:"doc.on.doc",label:l("Скопировать","Copy")) {model.copyPulses([item],includeTime:item.source != .notice)}
                        FlatIcon(symbol:"xmark",label:l("Убрать","Dismiss")){feed.remove(item.id)}
                    }.help(item.compact(model.ru)).privacySensitive(item.source == .notice)
                }
            }
            if matches.isEmpty {ToolHint(value:l("Совпадений нет","No matches"))}
        } else {
            VStack(spacing:12) {
                Image(systemName:"bell").font(.system(size:28,weight:.light)).foregroundStyle(model.skin.accent)
                Text(l("Список пуст","No activity")).font(.planet(16,650))
                Text(l("Здесь появятся сигналы таймера, экспорта, аксессуаров и центра задач.",
                       "Timer, export, accessory and task events appear here."))
                    .font(.planet(13)).foregroundStyle(model.skin.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            }.padding(.vertical,35).frame(maxWidth:.infinity)
        }
        ToolHint(value:l("Личные фрагменты открываются на 20 секунд. Копируйте их по одному. Текст останется в буфере этого Mac до следующей копии. Закрепление сохраняет срок в 15 минут.",
                         "Reveal a private clip for 20 seconds. Copy clips one at a time to this Mac’s pasteboard. They stay there until replaced. Pins keep the 15-minute limit."))
            .onChange(of:filter) {_,_ in feed.conceal()}
            .onDisappear {feed.conceal()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) {_ in feed.conceal()}
            .onChange(of:feed.count) {_,n in if n==0 {query="";filter=0}}
            .onChange(of:model.suspended) {_,v in if v {query="";filter=0}}
    }
}
