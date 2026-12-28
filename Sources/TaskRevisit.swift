import SwiftUI

/// A one-shot reminder is scoped to an existing identity and this unlocked session.
/// It cannot start software, notify another device or create a login item.
struct TaskRevisit:Equatable,Sendable {
    static let maximum=8
    static let intervals=[5,15,30,60]
    let started:TimeInterval
    let deadline:TimeInterval
    private let feed:UUID?
    var due=false

    init?(route:ActivityRoute,minutes:Int,now:TimeInterval,feed:UUID) {
        guard Self.intervals.contains(minutes),now.isFinite,now>=0 else {return nil}
        switch route {
        case .job:self.feed=feed
        case .step,.file,.application:self.feed=nil
        default:return nil
        }
        started=now
        deadline=now+TimeInterval(minutes*60)
        guard deadline>now,deadline.isFinite else {return nil}
    }
    @MainActor
    func isCurrent(_ route:ActivityRoute,in model:EdgeModel)->Bool {
        switch route {
        case .job(let id):
            guard feed==model.ai.sessionID,!model.ai.unavailable else {return false}
            return model.ai.jobs.contains{$0.id==id && !$0.state.closed}
        case .file(let id):
            return model.work.exports.items.contains{$0.id==id && $0.signal.phase != .expired}
        case .application(let id):
            return model.background.watched.contains{$0.id==id && $0.exited==nil && !$0.instance.isTerminated}
        case .step(let project,let id):
            guard !model.projects.storageUnavailable,let p=model.projects.book.projects.first(where:{$0.id==project && !$0.archived}),
                  let task=p.steps.first(where:{$0.id==id && !$0.done}),let day=task.due,day.valid else {return false}
            let today=PlanDay(model.date)
            return day <= (today.plus(1) ?? today)
        default:return false
        }
    }

    func label(_ ru:Bool)->String {
        if due {return ru ? "Пора проверить":"Check now"}
        let time=Date().addingTimeInterval(max(0,deadline-ProcessInfo.processInfo.systemUptime))
            .formatted(date:.omitted,time:.shortened)
        return (ru ? "Напомнить в ":"Reminder at ")+time
    }
}

struct RevisitActions:View {
    let model:EdgeModel
    let item:ActivityLine
    private var desk:BackgroundDesk {model.background}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var available:Bool {
        guard model.mayFloatActivity,item.phase != .recent else {return false}
        switch item.id {
        case .application,.file,.job,.step:return true
        default:return false
        }
    }
    @ViewBuilder var body:some View {
        if available {
            if let plan=item.reminder {
                Button(plan.due ? l("Снять отметку","Dismiss reminder"):l("Отменить напоминание","Cancel reminder")) {
                    desk.cancel(item.id)
                }
            }
            Menu {
                if let plan=item.reminder {Text(plan.label(model.ru))}
                ForEach(TaskRevisit.intervals,id:\.self) {minutes in
                    Button("\(minutes) "+l("мин","min")) {
                        desk.schedule(item.id,minutes:minutes,model:model)
                    }
                }
                Divider()
                Text(l("До блокировки Mac или выхода","Until lock or quit"))
            } label:{
                Label(desk.reminders.count>=TaskRevisit.maximum && item.reminder==nil ?
                    l("Уже 8 напоминаний","8 reminders set"):
                    l("Напомнить в мини-панели через","Show in mini panel in"),systemImage:"bell")
            }.disabled(desk.reminders.count>=TaskRevisit.maximum && item.reminder==nil)
        }
    }
}

extension ActivityLine {
    var statusIcon:String {
        guard let reminder else {return icon}
        return reminder.due ? "bell.badge.fill":"bell"
    }
    func description(_ ru:Bool)->String {
        guard let reminder else {return note}
        return reminder.label(ru)+" · "+note
    }
}
