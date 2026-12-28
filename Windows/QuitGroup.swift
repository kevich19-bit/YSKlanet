import SwiftUI
import AppKit
import Observation

/// Explicit per-app choices. Confirmation binds to this exact set for at most
/// one minute. No select-all, names from disk, persisted rule or forced exit.
struct QuitRoster<Item:Equatable> {
    struct Review:Identifiable {
        let id=UUID()
        let members:[Item]
        let created:TimeInterval
    }
    private(set) var chosen=[Item]()
    private(set) var review:Review?
    private(set) var message:(sent:Int,total:Int)?
    static var maximum:Int {6}
    mutating func add(_ app:Item) {
        guard chosen.count<Self.maximum,!chosen.contains(app) else {return}
        chosen.append(app)
        review=nil;message=nil
    }
    mutating func remove(_ app:Item) {
        chosen.removeAll{$0==app}
        review=nil;message=nil
    }
    mutating func prepare(at now:TimeInterval) {
        review=nil
        guard !chosen.isEmpty,chosen.count<=Self.maximum,now.isFinite,now>=0 else {return}
        review=Review(members:chosen,created:now)
    }
    mutating func cancel() {review=nil}
    mutating func clear() {review=nil;chosen=[];message=nil}
    mutating func submit(_ id:UUID,at now:TimeInterval,allowed:(Item)->Bool,send:(Item)->Bool) {
        guard let proposal=review,id==proposal.id else {return}
        review=nil
        let count=chosen.count
        guard proposal.members==chosen,(0..<60).contains(now-proposal.created),chosen.allSatisfy(allowed) else {
            message=(0,count)
            return
        }
        let targets=chosen
        chosen=[]
        var sent=0
        for app in targets where allowed(app) {
            if send(app) {sent+=1}
        }
        message=(sent,count)
    }
}

struct QuitGroup:View {
    let desk:ConsoleModel
    @State private var choice:NSRunningApplication?
    @State private var confirmation:QuitRoster<LocalApplication>.Review?
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    private var roster:QuitRoster<LocalApplication> {desk.roster}
    private var now:TimeInterval {ProcessInfo.processInfo.systemUptime}
    var body:some View {
        DeskSection(title:l("Закрыть несколько программ","Quit several apps")) {
            HStack(spacing:10) {
                RunningPicker(desk:desk,placeholder:l("Выберите программу","Select app"),selected:$choice,
                              filter:{$0.canQuit && !roster.chosen.contains($0)})
                Button(l("Добавить","Add")){
                    if let choice,let app=LocalApplication(choice),app.canQuit {desk.roster.add(app)}
                    choice=nil
                }.buttonStyle(DeskAction()).disabled(choice==nil || roster.chosen.count>=QuitRoster<LocalApplication>.maximum)
                Spacer(minLength:0)
                Text("\(roster.chosen.count) / 6").font(.figures(13,575)).foregroundStyle(Color.steel)
            }.padding(.vertical,12)
            ForEach(roster.chosen) {app in
                DeskDivider()
                HStack(spacing:8) {
                    if let icon=app.owner.icon {Image(nsImage:icon).resizable().frame(width:22,height:22)}
                    Text(app.label).lineLimit(1).foregroundStyle(app.canQuit ? Color.white:Color.steel)
                    Spacer()
                    Text("PID \(app.id)").font(.figures(12)).foregroundStyle(Color.steel)
                    Button{desk.roster.remove(app)} label:{Image(systemName:"xmark.circle")}
                        .buttonStyle(.plain).accessibilityLabel(l("Убрать","Remove")+" "+app.label)
                }.padding(.vertical,9)
            }
            if !roster.chosen.isEmpty {
                DeskDivider()
                HStack(spacing:12) {
                    Button(l("Снять выбор","Clear selection")){desk.roster.clear()}.buttonStyle(DeskAction())
                    Spacer()
                    Button(l("Попросить выйти…","Ask to quit…")) {
                        desk.roster.prepare(at:now)
                        confirmation=desk.roster.review
                    }.buttonStyle(DeskAction()).disabled(!roster.chosen.allSatisfy(\.canQuit))
                }.padding(.vertical,11)
            }
        }
        if let message=roster.message {
            DeskFootnote(value:l("Передано запросов","Requests submitted")+" · \(message.sent) / \(message.total). " +
                         l("Проверьте открытые окна и запросы сохранения.","Check for open windows and save prompts."),warn:message.sent != message.total)
        } else {
            DeskFootnote(value:l("Добавьте до шести сторонних программ по одной. Каждая может запросить сохранение или остаться открытой.",
                                 "Add up to six third-party apps one by one. Each app may prompt to save or stay open."))
        }
        Spacer(minLength:0)
            .onDisappear {choice=nil;confirmation=nil;desk.roster.clear()}
            .alert(l("Запросить обычный выход?","Request normal quit?"),isPresented:Binding(
                get:{confirmation != nil},set:{if !$0 {confirmation=nil}}),presenting:confirmation){group in
                    Button(l("Отмена","Cancel"),role:.cancel){desk.roster.cancel()}
                    Button(l("Попросить выйти","Ask to quit"),role:.destructive){
                        desk.roster.submit(group.id,at:now,allowed:{$0.canQuit},send:{$0.owner.terminate()})
                    }
                } message:{group in
                    let details=group.members.map{String($0.label.prefix(40))+" · PID "+String($0.id)}.joined(separator:"\n")
                    Text(details+"\n\n"+l("Сохраните работу. После подтверждения запрос будет отправлен сразу.","Save work first. Requests are sent immediately after confirmation."))
                }
    }
}
