import Foundation

/// A validated, immutable subset of ProjectPacket. The library stores inert text
/// and civil deadlines only. Names, titles and dates can still be confidential.
struct PlanTemplate:Identifiable,Equatable,Codable,Sendable {
    static let limit=24
    static let maxBytes=320*1024
    let id:UUID
    let entry:ProjectPacket.Entry
    let bytes:Int

    var packet:ProjectPacket {ProjectPacket(plan:entry)}
    init?(entry:ProjectPacket.Entry,id:UUID=UUID()) {
        guard let data=ProjectPacket(plan:entry).encode(),data.count<=Self.maxBytes else {return nil}
        self.entry=entry
        self.id=id
        bytes=data.count
    }

    init?(_ project:WorkProject,as name:String) {
        var entry=ProjectPacket.Entry(project,privateNotes:false)
        entry.title=CleanInput.title(name)
        self.init(entry:entry)
    }
    static func imported(_ data:Data?)->Self? {
        guard let data,data.count<=maxBytes,let packet=ProjectPacket.decode(data),packet.form == .plan,
              let entry=packet.entries.first else {return nil}
        return Self(entry:entry)
    }
    func renamed(_ title:String,asCopy:Bool=false)->Self? {
        var copy=entry
        copy.title=CleanInput.title(title)
        return Self(entry:copy,id:asCopy ? UUID():id)
    }
    func instantiate(name:String,first:PlanDay?=nil)->WorkProject? {
        entry.make(name:CleanInput.title(name),restart:true,firstDeadline:first)
    }

    private enum CodingKeys:String,CodingKey {case id,entry}
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        let id=try c.decode(UUID.self,forKey:.id)
        let entry=try c.decode(ProjectPacket.Entry.self,forKey:.entry)
        guard let decoded=Self(entry:entry,id:id) else {
            throw DecodingError.dataCorruptedError(forKey:.entry,in:c,debugDescription:"Invalid template")
        }
        self=decoded
    }
}

extension ProjectBook {
    var library:[PlanTemplate] {templates ?? []}
    /// Require the snapshot shown in the editor on update/delete.
    @discardableResult
    mutating func saveTemplate(_ item:PlanTemplate,replacing original:PlanTemplate?=nil)->Bool {
        var candidate=self
        var list=library
        if let original {
            guard item.id==original.id,let index=list.firstIndex(of:original) else {return false}
            list[index]=item
        } else {
            guard list.count<PlanTemplate.limit,!list.contains(where:{$0.id==item.id}) else {return false}
            list.insert(item,at:0)
        }
        candidate.templates=list
        guard candidate.valid else {return false}
        self=candidate
        return true
    }
    @discardableResult
    mutating func deleteTemplate(_ item:PlanTemplate)->Bool {
        var list=library
        guard let index=list.firstIndex(of:item) else {return false}
        list.remove(at:index)
        templates=list.isEmpty ? nil:list
        return true
    }
}

/// Shipped starters are value data, generated in the current language. They do
/// not add a project or a template to the person's storage until explicitly used.
enum StartingPlan:CaseIterable {
    case cut,design,release,research,meeting,delivery,writing,study

    func template(_ language:Language)->PlanTemplate? {
        let ru=language == .ru
        let title:String, color:TagColor, lines:[String]
        switch self {
        case .cut:
            title=ru ? "Монтаж ролика":"Video edit"
            lines=ProjectKind.video.steps(language);color = .orange
        case .design:
            title=ru ? "Макет интерфейса":"Interface design"
            lines=ProjectKind.design.steps(language);color = .lilac
        case .release:
            title=ru ? "Выпуск приложения":"App release"
            lines=ProjectKind.development.steps(language);color = .ice
        case .research:
            title=ru ? "Исследование":"Research"
            lines=ProjectKind.research.steps(language);color = .teal
        case .meeting:
            title=ru ? "Рабочая встреча":"Team meeting";color = .gold
            lines=ru ? ["Сформулировать вопрос для встречи","Собрать документы в набор","Включить режим демонстрации","Записать решение и ответственного","Назначить срок следующего шага"]:
                       ["Define the question","Pin the documents","Turn on presentation mode","Record the decision and owner","Schedule the follow-up"]
        case .delivery:
            title=ru ? "Сдача проекта":"Client handoff";color = .teal
            lines=ru ? ["Сверить состав файлов с брифом","Проверить финальную версию","Исключить личные материалы","Проверить права на папку","Запросить подтверждение"]:
                       ["Check files against the brief","Review the final version","Remove private material","Review folder permissions","Ask for confirmation"]
        case .writing:
            title=ru ? "Статья":"Article";color = .rose
            lines=ru ? ["Записать главную мысль","Закрепить источники","Сделать черновик","Проверить факты и ссылки","Вычитать и отправить"]:
                       ["Write the main point","Pin the sources","Write a draft","Check facts and links","Proofread and send"]
        case .study:
            title=ru ? "Подготовка к занятию":"Study session";color = .ice
            lines=ru ? ["Выбрать одну тему","Собрать материалы","Сделать упражнение","Записать непонятные места","Назначить повторение"]:
                       ["Pick one topic","Collect the readings","Complete an exercise","Note open questions","Schedule a review"]
        }
        var p=WorkProject(title:title,color:color)
        for task in lines {p.add(task)}
        return PlanTemplate(p,as:title)
    }
}
