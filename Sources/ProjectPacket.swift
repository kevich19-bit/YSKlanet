import Foundation

/// Portable, inert project data. The internal book, security-scoped bookmarks,
/// shelf links, installed apps, recent activity and UI/permission settings are
/// outside this file format. New identities are allocated on every import.
struct ProjectPacket:Codable,Equatable,Sendable {
    enum Form:String,Codable,Sendable {case plan,notes}
    struct TaskEntry:Codable,Equatable,Sendable {
        var title:String
        var done:Bool
        var due:PlanDay?
    }
    struct Entry:Codable,Equatable,Sendable {
        var title:String
        var tag:TagColor
        var palette:[Int]
        var tools:[String]?
        var tasks:[TaskEntry]
        var memo:String
        var seconds:Int
        init(_ value:WorkProject,privateNotes:Bool) {
            title=value.title
            tag=value.color
            palette=value.colors
            tools=value.favoriteTools
            tasks=value.steps.map{TaskEntry(title:$0.title,done:privateNotes && $0.done,due:$0.due)}
            memo=privateNotes ? value.memo:""
            seconds=privateNotes ? value.focusSeconds:0
        }
        var firstDate:PlanDay? {tasks.compactMap(\.due).min()}
        var valid:Bool {
            guard tasks.count<=120, memo.utf8.count<=32768, palette.count<=8, (tools?.count ?? 0)<=8,
                  title.utf8.count<=640,tasks.allSatisfy({$0.title.utf8.count<=1920 && ($0.due?.valid ?? true)}) else {return false}
            return make() != nil
        }
        func make(name:String?=nil,restart:Bool=false,firstDeadline:PlanDay?=nil)->WorkProject? {
            guard tasks.count<=120,firstDeadline?.valid != false else {return nil}
            var project=WorkProject(title:name ?? title,color:tag)
            project.colors=palette
            project.favoriteTools=tools
            if !restart {project.memo=memo;project.focusSeconds=seconds}
            let base=firstDate
            for source in tasks {
                var day=source.due
                if let new=firstDeadline,let base,let old=source.due {
                    guard let moved=ProjectPacket.rebased(old,first:base,to:new) else {return nil}
                    day=moved
                }
                project.steps.append(WorkStep(title:source.title,done:!restart && source.done,due:day))
            }
            return project.valid ? project:nil
        }
    }

    var format="YSKlanet-projects"
    var schema=1
    var form:Form
    var entries:[Entry]

    init(plan:Entry) {
        form = .plan
        entries = [plan]
    }

    init(_ list:[WorkProject],form:Form) {
        self.form=form
        entries=list.map{Entry($0,privateNotes:form == .notes)}
    }

    var valid:Bool {
        guard format=="YSKlanet-projects",schema==1,(1...32).contains(entries.count) else {return false}
        if form == .plan {
            guard entries.count==1,let first=entries.first,first.memo.isEmpty,first.seconds==0,
                  first.tasks.allSatisfy({!$0.done}) else {return false}
        }
        return entries.allSatisfy(\.valid)
    }
    func encode()->Data? {
        guard valid else {return nil}
        let coder=JSONEncoder()
        coder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        guard let data=try? coder.encode(self),data.count<=ProjectBook.maxBytes else {return nil}
        return data
    }
    static func decode(_ data:Data?)->Self? {
        guard let data,!data.isEmpty,data.count<=ProjectBook.maxBytes,
              let value=try? JSONDecoder().decode(Self.self,from:data), value.valid,
              // Only this application's canonical JSON representation is accepted.
              // Reject surplus fields, duplicate keys, alternate schemas and encodings.
              value.encode()==data else {return nil}
        return value
    }
    static func rebased(_ day:PlanDay,first:PlanDay,to next:PlanDay)->PlanDay? {
        guard let utc=TimeZone(secondsFromGMT:0),let d=day.date(in:utc),
              let original=first.date(in:utc),let target=next.date(in:utc) else {return nil}
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=utc
        guard let shift=cal.dateComponents([.day],from:original,to:d).day,
              let updated=cal.date(byAdding:.day,value:shift,to:target),
              (1900...2200).contains(cal.component(.year,from:updated)) else {return nil}
        let result=PlanDay(updated,zone:utc)
        return result.valid ? result:nil
    }
}
