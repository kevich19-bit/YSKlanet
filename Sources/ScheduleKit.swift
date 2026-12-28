import Foundation

/// A task refers to a civil day, not to an instant in UTC. Travelling must
/// not move an all-day deadline across midnight.
struct PlanDay:Codable,Hashable,Comparable,Sendable {
    let code:Int
    static func < (lhs:Self,rhs:Self)->Bool {lhs.code<rhs.code}
    var year:Int {code/10_000}
    var month:Int {code/100%100}
    var day:Int {code%100}
    var valid:Bool {
        guard (1900...2200).contains(year),(1...12).contains(month),day>=1 else {return false}
        let leap=year%400==0 || (year%4==0 && year%100 != 0)
        return day<=[31,leap ? 29:28,31,30,31,30,31,31,30,31,30,31][month-1]
    }
    init?(year:Int,month:Int,day:Int) {
        guard (1900...2200).contains(year),(1...12).contains(month),(1...31).contains(day) else {return nil}
        code=year*10_000+month*100+day
        guard valid else {return nil}
    }
    init(_ date:Date,zone:TimeZone = .current) {
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=zone
        let c=calendar.dateComponents([.year,.month,.day],from:date)
        code=min(2200,max(1900,c.year ?? 2000))*10_000+(c.month ?? 1)*100+(c.day ?? 1)
    }
    func date(in zone:TimeZone = .current)->Date? {
        guard valid else {return nil}
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=zone
        return calendar.date(from:DateComponents(year:year,month:month,day:day,hour:12))
    }
    func plus(_ count:Int)->Self? {
        guard (-3650...3650).contains(count),let utc=TimeZone(secondsFromGMT:0),let date=date(in:utc) else {return nil}
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=utc
        guard let next=calendar.date(byAdding:.day,value:count,to:date),
              (1900...2200).contains(calendar.component(.year,from:next)) else {return nil}
        return Self(next,zone:utc)
    }
    func label(ru:Bool,relativeTo today:Self)->String {
        if self==today {return ru ? "Сегодня":"Today"}
        if self==today.plus(1) {return ru ? "Завтра":"Tomorrow"}
        if self==today.plus(-1) {return ru ? "Вчера":"Yesterday"}
        guard let date=date() else {return "—"}
        let fmt=DateFormatter()
        fmt.calendar=Calendar(identifier:.gregorian)
        fmt.locale=Locale(identifier:ru ? "ru_RU":"en_US")
        fmt.setLocalizedDateFormatFromTemplate(year==today.year ? "dMMM":"dMMMyyyy")
        return fmt.string(from:date)
    }
}

struct PlanItem:Identifiable,Sendable,Equatable {
    let project:UUID
    let name:String
    let step:WorkStep
    let date:PlanDay
    var id:String {project.uuidString+"-"+step.id.uuidString}
}

enum AgendaPeriod:String,CaseIterable,Identifiable {case day,week,late,all
    var id:String {rawValue}
    func name(_ ru:Bool)->String {
        switch self {
        case .day:ru ? "День":"Day"
        case .week:ru ? "7 дней":"7 days"
        case .late:ru ? "Просрочено":"Overdue"
        case .all:ru ? "Все сроки":"All dates"
        }
    }
}

extension ProjectBook {
    func plan(_ period:AgendaPeriod,from date:PlanDay,today:PlanDay,project:UUID?=nil,includeDone:Bool=false)->[PlanItem] {
        let until=date.plus(6) ?? date
        var result=[PlanItem]()
        for item in projects where project==nil || item.id==project {
            for step in item.steps {
                guard let day=step.due,day.valid,includeDone || !step.done else {continue}
                switch period {
                case .day:guard day==date else {continue}
                case .week:guard day>=date && day<=until else {continue}
                case .late:guard day<today && !step.done else {continue}
                case .all:break
                }
                result.append(PlanItem(project:item.id,name:item.title,step:step,date:day))
            }
        }
        // Swift's stable sort preserves the person's manual task order on each day.
        return result.sorted{$0.date<$1.date}
    }
    func marks(for grid:MonthGrid)->Set<Int> {
        var dates=Set<Int>()
        for item in list where !item.archived {
            for step in item.steps where !step.done {
                if let day=step.due,day.year==grid.year && day.month==grid.month {
                    dates.insert(day.day)
                }
            }
        }
        return dates
    }
}

enum PlanCalendar {
    private static func title(_ text:String)->String {
        CleanInput.title(text,max:240).replacingOccurrences(of:"\\",with:"\\\\")
            .replacingOccurrences(of:",",with:"\\,").replacingOccurrences(of:";",with:"\\;")
    }
    /// RFC 5545 folds by octets, without splitting UTF-8 scalar encodings.
    static func fold(_ line:String)->String {
        var result="",length=0
        for scalar in line.unicodeScalars {
            let count=scalar.utf8.count
            if length+count>75 {result+="\r\n ";length=1}
            result.unicodeScalars.append(scalar)
            length+=count
        }
        return result
    }
    static func export(_ items:[PlanItem],at time:Date)->Data? {
        guard !items.isEmpty,items.count<=3840,time.timeIntervalSince1970.isFinite else {return nil}
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.timeZone=TimeZone(secondsFromGMT:0)
        formatter.calendar=Calendar(identifier:.gregorian)
        formatter.dateFormat="yyyyMMdd'T'HHmmss'Z'"
        let stamp=formatter.string(from:time)
        var lines=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//YSKlanet//Project dates//EN","CALSCALE:GREGORIAN"]
        var seen=Set<String>()
        for item in items where !item.step.done {
            let summary=title(item.step.title)
            guard !summary.isEmpty,item.date.valid,seen.insert(item.id).inserted else {return nil}
            lines += ["BEGIN:VEVENT","UID:"+item.id+"@ysklanet.local","DTSTAMP:"+stamp,
                      "DTSTART;VALUE=DATE:"+String(item.date.code),"DURATION:P1D",
                      "SUMMARY:"+summary,"TRANSP:TRANSPARENT","END:VEVENT"]
        }
        guard !seen.isEmpty else {return nil}
        lines.append("END:VCALENDAR")
        return Data((lines.map(fold).joined(separator:"\r\n")+"\r\n").utf8)
    }
}
