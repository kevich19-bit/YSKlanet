import Foundation

extension EdgeChecks {
    static func projectTests(_ check:(Bool,String)->Void) {
        packetTests(check)
        libraryTests(check)
        let enc = JSONEncoder()
        var book = ProjectBook(.ru)
        let first = book.active
        check(book.valid && book.current.title == "Мой проект", "Blank book")
        book.archive(first)
        check(book.active == first && book.current.archived == false,"Preserve last active project")
        book.create("  Монтаж  ",color:.orange,kind:.video)
        let video = book.active
        check(book.current.steps.count == 5 && book.current.title == "Монтаж","Video template")
        var p = book.current
        let firstStep = p.steps[0]
        p.toggle(firstStep.id)
        check(p.completed == 1 && p.next?.title == "Написать сценарий","Continue at next unchecked step")
        p.add("Заменить обложку")
        let added = p.steps.last!
        p.prioritize(added.id)
        check(p.next?.id == added.id && p.steps.count == 6,"Prioritize")
        p.use(.design,.ru)
        check(p.steps.count == 6,"Template never overwrites work")
        check(p.checklist().contains("- [x] Собрать референсы") && p.checklist().contains("- [ ] Заменить обложку"),"Markdown export")
        book.list[1] = p
        book.create("Source",color:.teal,kind:.development,lang:.en)
        check(book.current.next?.title == "Define the scope","English template")
        let dev = book.active
        check(book.neighbour(1) == first && book.neighbour(-1) == video,"Project wrap")
        book.archive(dev)
        check(book.active == first && book.projects.count == 2,"Archive and switch")
        book.restore(dev)
        check(book.active == dev && book.list.count == 3,"Restore older project")
        for delta in [Int.min,Int.max,0,1,-1,18,-27] {
            check(book.projects.contains(where:{ $0.id == book.neighbour(delta) }),"Bounded project delta")
        }
        let stored = try? enc.encode(book)
        check(ProjectBook.decode(stored) == book,"Book round trip")
        var named=book
        var control=Preferences()
        control.design.perimeter=PerimeterOptions.preset(.garland)
        var look=SavedLook(control,active:.christmas)
        look.title="Гирлянда декабря"
        named.list[0].scene=look
        check(ProjectBook.decode(try? enc.encode(named))==named,"Named project scene and edge profile round trip")
        named.list[0].scene?.title="Поздно\u{202e}/"
        check(ProjectBook.decode(try? enc.encode(named))?.list.first?.scene?.title=="Поздно",
              "Sanitize linked scene name just like a saved slot")
        check(ProjectBook.decode(Data("null".utf8)) == nil && ProjectBook.decode(nil) == nil,"Reject broken record")
        check(ProjectBook.decode(Data(repeating:32,count:ProjectBook.maxBytes+1)) == nil,"Reject oversized project store")
        var corrupt = book
        corrupt.list[1].id = first
        check(!corrupt.valid && ProjectBook.decode(try? enc.encode(corrupt)) == nil,"Duplicate identifier")
        corrupt = book
        corrupt.list.removeAll()
        check(!corrupt.valid,"No empty book")
        corrupt = book
        corrupt.list[2].archived = true
        check(!corrupt.valid,"Cannot select archived project")
        corrupt = book
        corrupt.list[0].memo = String(repeating:"я",count:16400)
        check(!corrupt.valid,"Memo UTF8 bound")
        corrupt = book
        corrupt.list[0].colors = [-1]
        check(!corrupt.valid,"Invalid swatch")
        corrupt = book
        corrupt.list[0].colors = [0x00ffff,0x00ffff]
        check(!corrupt.valid,"No duplicate swatches")
        corrupt = book
        corrupt.list[0].steps = [firstStep, firstStep]
        check(!corrupt.valid,"Reject duplicate step IDs")
        for kind in ProjectKind.allCases {
            check(kind.steps(.ru).count == kind.steps(.en).count,"Localized templates")
        }
        for i in 0..<38 { book.create("Project \(i)",color:.ice) }
        check(book.valid && book.list.count == 32,"Bounded number of projects")
        for i in 0..<150 { p.add("Step \(i)") }
        check(p.valid && p.steps.count == 120,"Bounded number of steps")
        check(CleanInput.title("\n A\t\u{202E}B \r") == "AB","Remove line breaks, controls, directional overrides")
        check(CleanInput.title(String(repeating:"a",count:90)).count == 80,"Bound title length")
        let bad = ["http://example.org","file:///tmp/no","javascript:alert(0)","data:text/plain,x","ssh://example.org",
                   "https://user:pass@example.org","https://name@example.org","https://example.org:5555",
                   "https://example.org\\@test.org","https://127.0.0.1","https://[::1]",
                   "https://server.local","https://local","https://example..com","https://-example.org",
                   "https://localhost","https://example.org\n/secret","https://example.org/" + String(repeating:"a",count:3000)]
        for link in bad { check(CleanInput.web(link) == nil,"Reject non-user web target") }
        let tracked = "https://example.org/page?utm_source=abc&id=9&gclid=hi&fbclid=1#notes"
        check(CleanInput.web(tracked, clean:true)?.absoluteString == "https://example.org/page?id=9#notes","Drop tracking parameters only")
        check(CleanInput.web(tracked)?.absoluteString == tracked,"Optional cleanup")
        check(CleanInput.web("https://example.org/?UTM_campaign=x",clean:true)?.absoluteString == "https://example.org/","Case insensitive UTM removal")
        check(CleanInput.web("https://example.org/Пример") != nil,"Unicode path")
        var note = Material(kind:.snippet,title:"Шаблон",content:"{project} / {task} / {date} {time}")
        p.title = "{date}"
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        let rendered = note.expanded(in:p,date:Date(timeIntervalSince1970:0),calendar:cal)
        check(rendered == "{date} / Заменить обложку / 1970-01-01 00:00","Single-pass macros")
        check(note.valid,"Snippet validation")
        note.pinned = true
        check(!note.valid,"No side effects when opening a set")
        note.pinned = false
        note.content = String(repeating:"A",count:8193)
        check(!note.valid,"Snippet byte limit")
        let reference = Material(kind:.file,title:"Preview.txt")
        check(!reference.valid,"No plain path reference")
        check(!Material(kind:.folder,title:"Files",bookmark:Data(repeating:1,count:65537)).valid,"Bookmark limit")
        check(!Material(kind:.app,title:"Open",content:"/Applications/Other.app").valid,"No arbitrary launch path")
        for app in MacTool.allCases {
            check(Material(kind:.app,title:"Sample",content:app.rawValue).valid,"Only known application IDs")
        }
        p.shelf = [Material(kind:.app,title:"Notes",content:"notes"),Material(kind:.app,title:"Clock",content:"clock",pinned:true)]
        check(p.shortcuts == [.clock,.notes,.calculator,.calendar],"Project launch order")
        p.shelf = (0...6).map { Material(kind:.web,title:"\($0)",content:"https://example.org",pinned:true) }
        check(!p.valid,"No more than six simultaneous targets")
        check(Swatch.parse("#ff8b46") == 0xff8b46 && Swatch.hex(0x0012ab) == "#0012AB","HEX conversion")
        check(Swatch.rgb(0x123456) == "rgb(18, 52, 86)","RGB conversion")
        check(Swatch.parse("0x010111") == nil && Swatch.parse("rr0000") == nil,"Strict HEX parser")
        check(abs(Swatch.contrast(0,0xffffff)-21) < 0.0001 && Swatch.contrast(4,4) == 1,"Contrast reference")
        for (ink,paper) in [(0xff8b46,0x09172a),(0x09172a,0xff8b46),(0xa6b8cf,0x112540),(0xffffff,0x112946)] {
            let ratio = Swatch.contrast(ink,paper)
            check(ratio >= 4.5,"Primary text contrast")
            print("  sRGB \(Swatch.hex(ink)) on \(Swatch.hex(paper)) = \(String(format:"%.2f",ratio)):1")
        }
        var gate = ScrollGate()
        check(gate.receive(dx:5,dy:2,now:1,precise:true,began:true,momentum:false,cancelled:false) == nil,"No jitter")
        let left = gate.receive(dx:14,dy:2,now:1.04,precise:true,began:false,momentum:false,cancelled:false)
        check(left?.direction == -1 && left?.vertical == false,"Left flip")
        for i in 1...61 {
            check(gate.receive(dx:31,dy:2,now:1.04+0.01*Double(i),precise:true,began:false,momentum:false,cancelled:false) == nil,"One burst per gesture")
        }
        check(gate.receive(dx:0,dy:42,now:1.8,precise:true,began:true,momentum:true,cancelled:false) == nil,"Ignore inertial events")
        let down = gate.receive(dx:1,dy:-19,now:2.1,precise:true,began:true,momentum:false,cancelled:false)
        check(down?.direction == 1 && down?.vertical == true,"Vertical flip")
        check(gate.receive(dx:0,dy:-1,now:2.2,precise:false,began:true,momentum:false,cancelled:false) == nil,"Rate limit")
        check(gate.receive(dx:-1,dy:0,now:2.7,precise:false,began:false,momentum:false,cancelled:false)?.direction == 1,"Non-precise mouse wheel")
        check(gate.receive(dx:.infinity,dy:.nan,now:3,precise:false,began:true,momentum:false,cancelled:false) == nil,"Reject nonfinite deltas")
        var prefs = Preferences()
        check(!prefs.externalScroll && prefs.design.turn == .orbit,"Local-only feedback by default")
        prefs.orbitActions = []
        check(prefs.orbitActions == OrbitAction.defaults,"Reject partial wheel")
        prefs.orbitActions[1] = .pointer
        prefs.externalScroll = true
        prefs.hideIslandContent = true
        for kind in TurnEffect.allCases {
            prefs.design.turn = kind
            check(Preferences.decode(try? enc.encode(prefs)) == prefs,"New options round trip")
        }
        var profile=Preferences()
        profile.design.spotlight=true;profile.design.radius=0.76
        let saved=PointerSnapshot(profile)
        for style in PointerSet.allCases {
            style.apply(&profile)
            check(style.matches(profile) && !profile.externalScroll && !profile.design.clickPulse,"Pointer preset requires no new monitoring \(style)")
            let coded=try? enc.encode(profile)
            check(Preferences.decode(coded)==profile,"Preset round trip \(style)")
            profile.hideIslandContent=true
            saved.restore(&profile)
            check(profile.hideIslandContent && saved==PointerSnapshot(profile),"Pointer undo preserves unrelated privacy changes \(style)")
        }
        let leap=PlanDay(year:2028,month:2,day:29)!
        check(leap.plus(1)?.code==20280301 && leap.plus(-1)?.code==20280228,"Civil-day math across leap day")
        check(PlanDay(year:2100,month:2,day:29)==nil && PlanDay(year:2025,month:13,day:1)==nil,"Invalid civil dates rejected")
        let west=TimeZone(secondsFromGMT:-8*3600)!
        let east=TimeZone(secondsFromGMT:11*3600)!
        check(PlanDay(leap.date(in:west)!,zone:west)==leap && PlanDay(leap.date(in:east)!,zone:east)==leap,"Date entry uses local noon in both time zones")
        var plan=ProjectBook(.ru)
        plan.list[0].add("Завершить",due:leap)
        plan.list[0].add("Готово",due:leap);plan.list[0].steps[1].done=true
        plan.list[0].add("Вчера",due:leap.plus(-1))
        plan.list[0].add("Позже",due:leap.plus(7))
        plan.list[0].add("Полка")
        plan.create("Проверка",color:.teal,kind:.empty)
        plan.list[1].add("В срок",due:leap.plus(6))
        plan.list[1].memo="Do not include this"
        check(plan.valid && ProjectBook.decode(try? enc.encode(plan))==plan,"Save project deadlines")
        let week=plan.plan(.week,from:leap,today:leap)
        check(week.map(\.step.title)==["Завершить","В срок"],"Week includes six following days and excludes completed tasks")
        check(plan.plan(.day,from:leap,today:leap,includeDone:true).count==2 && plan.plan(.late,from:leap,today:leap).count==1,"Day and overdue filters")
        check(plan.plan(.week,from:leap,today:leap,project:plan.active).count==1,"Project-only filtering")
        check(plan.marks(for:MonthGrid(today:leap.date()!,offset:0))==[28,29],"Only active deadlines are marked in this month")
        let ics=PlanCalendar.export(week,at:Date(timeIntervalSince1970:0))!
        let output=String(decoding:ics,as:UTF8.self)
        check(output.contains("DTSTAMP:19700101T000000Z\r\n") && output.contains("DTSTART;VALUE=DATE:20280229\r\n") && !output.contains("Do not") && !output.contains("Вчера"),"Calendar includes only selected visible tasks")
        let unsafe=WorkStep(title:"Тест; \\ ,\r\nBEGIN:VALARM\n"+String(repeating:"я",count:180))
        let entry=PlanItem(project:plan.active,name:"Secret",step:unsafe,date:leap)
        let data=PlanCalendar.export([entry],at:Date())!
        let safe=String(decoding:data,as:UTF8.self)
        check(safe.components(separatedBy:"\r\n").allSatisfy{$0.utf8.count<=75} && !safe.contains("\r\nBEGIN:VALARM") && !safe.contains("Secret"),"UTF-8 line folds, no extra calendar commands or project names")
        check(safe.contains("\\;") && safe.contains("\\,") && safe.contains("\\\\") && safe.hasSuffix("END:VCALENDAR\r\n"),"Escaped punctuation and CRLF")
        check(PlanCalendar.export([entry,entry],at:Date())==nil && PlanCalendar.export([],at:Date())==nil,"Reject empty and duplicate event sets")
        plan.archive(plan.active)
        check(plan.plan(.week,from:leap,today:leap).count==1,"Exclude archived projects")
        print("  Project book, materials, swatches, schedules and scroll gating verified")
    }
}

extension EdgeChecks {
    static func libraryTests(_ check:(Bool,String)->Void) {
        var b=ProjectBook(.ru)
        b.list[0].add("Задача",due:PlanDay(year:2028,month:2,day:29))
        b.list[0].add("Проверить",due:PlanDay(year:2028,month:3,day:2))
        let step=b.current.steps[1].id
        b.list[0].toggle(step)
        b.list[0].handoff="Secret handoff"
        b.list[0].memo="Secret memo"
        b.list[0].shelf=[Material(kind:.app,title:"Private app",content:"notes",pinned:true)]
        b.list[0].focusSeconds=75231
        check(b.current.recentStep?.id==step && b.current.next?.id != step,"Last interaction and next task are distinct")
        let current=b.current
        guard let t=PlanTemplate(current,as:"План съёмки"),let data=t.packet.encode(),
              let imported=PlanTemplate.imported(data),let other=t.renamed("Версия 2"),
              let duplicate=t.renamed("Версия 3",asCopy:true) else {check(false,"Plan round trip");return}
        let json=String(decoding:data,as:UTF8.self)
        check(!json.contains("Secret") && !json.contains("Private") && !json.contains("75231") &&
              !json.contains(step.uuidString) && !json.contains("handoff") && !json.contains("lastStep"),
              "Personal context, identities, bookmarks, time and notes stay private")
        check(imported.entry==t.entry && imported.id != t.id && t.id==other.id && t.id != duplicate.id,
              "Identity boundaries on edit, copy and sharing")
        let notes=ProjectPacket([current],form:.notes).encode()
        check(PlanTemplate.imported(notes)==nil && PlanTemplate.imported(data+Data([32]))==nil &&
              PlanTemplate.imported(Data(count:PlanTemplate.maxBytes+1))==nil,"Reject notes, ambiguity and oversized templates")
        let first=PlanDay(year:2030,month:1,day:1)!
        let copy=t.instantiate(name:"Копия",first:first)
        check(copy?.next?.due==first && copy?.steps.last?.due==first.plus(2) && copy?.completed==0 &&
              copy?.memo=="" && copy?.shelf==[] && copy?.focusSeconds==0 && copy?.lastStep==nil &&
              copy?.handoff==nil && copy?.steps.last?.id != step && copy?.id != current.id,
              "Rebase a fresh project without inheriting links, progress or identity")
        check(t.instantiate(name:"Копия",first:PlanDay(year:2200,month:12,day:31))==nil &&
              t.instantiate(name:"  ")==nil,"Invalid deadline or name cannot create project")
        check(b.saveTemplate(t) && !b.saveTemplate(t) && b.saveTemplate(other,replacing:t) && b.saveTemplate(duplicate),
              "Save, edit and copy")
        check(!b.deleteTemplate(t) && !b.saveTemplate(t,replacing:t) && b.deleteTemplate(other) &&
              b.current==current,"Stale editor cannot overwrite or remove new version")
        for i in 1..<PlanTemplate.limit {check(b.saveTemplate(t.renamed("Item \(i)",asCopy:true)!),"Fill library")}
        check(!b.saveTemplate(t) && b.valid && b.library.count==PlanTemplate.limit,"Bound library size")
        check(ProjectBook.decode(try? JSONEncoder().encode(b))==b,"Retain local context and library")
        var older=ProjectBook(.en);older.version=2
        check(ProjectBook.decode(try? JSONEncoder().encode(older))?.version==3,"Migrate an existing v2 book")
        b.list[0].handoff="x\nz"
        check(!b.valid,"No line breaks in a single-line handoff")
        b.list[0].handoff=nil;b.list[0].lastStep=UUID()
        check(!b.valid,"Reject dangling context")
        for language in Language.allCases {
            for kit in StartingPlan.allCases {
                let plan=kit.template(language)
                check(plan?.entry.tasks.isEmpty==false && plan?.packet.valid==true,"Localized starter")
            }
        }
        var invalid=t.entry;invalid.memo="no"
        check(PlanTemplate(entry:invalid)==nil,"Reject private notes inside a local template too")
    }

    static func packetTests(_ check:(Bool,String)->Void) {
        var p=WorkProject(title:"Монтаж")
        p.add("Сделать монтаж",due:PlanDay(year:2024,month:3,day:1))
        p.add("Собрать материалы",due:PlanDay(year:2024,month:2,day:28))
        p.add("Отправить когда будет готово")
        p.steps[1].done=true
        p.memo="PRIVATE_NOTES"
        p.focusSeconds=257
        p.colors=[0xAAAA00,0xF9A255]
        p.favoriteTools=["transit","batch"]
        p.shelf=[Material(kind:.web,title:"Сайт",content:"https://example.com/hidden-path"),
                 Material(kind:.file,title:"Private path",bookmark:Data([20,78,99])),
                 Material(kind:.snippet,title:"Client",content:"PRIVATE_SNIPPET")]
        let packet=ProjectPacket([p],form:.plan)
        guard let data=packet.encode(),let result=ProjectPacket.decode(data),let entry=result.entries.first else {
            check(false,"Packet round trip")
            return
        }
        let text=String(decoding:data,as:UTF8.self)
        for word in ["bookmark","hidden-path", "shelf","PRIVATE","Private path",p.id.uuidString,p.steps[1].id.uuidString] {
            check(!text.contains(word),"Private fields excluded from project plan")
        }
        check(result==packet && entry.tasks.count==3 && entry.tasks.allSatisfy{!$0.done},"Plan strips progress")
        let first=PlanDay(year:2026,month:12,day:31)
        guard let project=entry.make(name:"Следующий выпуск",firstDeadline:first) else {
            check(false,"Rebase deadlines")
            return
        }
        check(project.id != p.id && project.steps[0].id != p.steps[0].id && project.title=="Следующий выпуск","Import creates a separate project")
        check(project.steps[1].due==first && project.steps[0].due==PlanDay(year:2027,month:1,day:2) && project.steps[2].due==nil,
              "Preserve day spacing through leap day and year boundary")
        check(project.shelf.isEmpty && project.focusSeconds==0 && project.memo.isEmpty && p.favoriteTools==project.favoriteTools &&
              p.colors==project.colors,"Template keeps colors and tools only")
        check(entry.make(firstDeadline:PlanDay(year:2200,month:12,day:31))==nil,"Rebasing cannot overflow civil-day bounds")
        var wrong=packet
        wrong.entries[0].memo="no"
        check(wrong.encode()==nil,"Plan cannot be used to leak notes")
        wrong=packet
        wrong.schema=2
        check(wrong.encode()==nil,"Reject unknown project transfer schema")
        wrong=packet
        wrong.entries[0].tools=Array(repeating:"batch",count:9)
        check(wrong.encode()==nil,"Reject oversized tool list")
        wrong=packet
        wrong.entries[0].tasks=Array(repeating:entry.tasks[0],count:121)
        check(wrong.encode()==nil,"Reject oversized imported checklist")
        let faked=String(text.dropLast())+",\"shelf\":[\"ignored\"]}"
        check(ProjectPacket.decode(Data(faked.utf8))==nil,"Reject extra fields before admission")
        check(ProjectPacket.decode(data.dropLast())==nil && ProjectPacket.decode(nil)==nil,"Reject truncated or missing files")
        check(ProjectPacket.decode(Data(count:ProjectBook.maxBytes+1))==nil,"Bound input before decoding")
        let snapshot=ProjectPacket([p,p],form:.notes)
        guard let data=snapshot.encode(),let result=ProjectPacket.decode(data),let recovered=result.entries.first?.make() else {
            check(false,"Notes backup round trip")
            return
        }
        check(recovered.memo==p.memo && recovered.steps[1].done && recovered.focusSeconds==257 && recovered.shelf.isEmpty,
              "Notes backup restores text, progress and time without grants")
        check(result.entries[0].make(restart:true)?.memo=="","Restart without private notes")
        check(!ProjectPacket(Array(repeating:p,count:33),form:.notes).valid,"Import at most 32 separate projects")
        check(ProjectPacket.decode(try? JSONEncoder().encode(ProjectBook()))==nil,"Internal storage is not a transport format")
    }
}
