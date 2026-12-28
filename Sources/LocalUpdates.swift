import AppKit
import Observation
import UniformTypeIdentifiers

/// A one-time comparison of selected releases. No polling, network, automatic
/// installation, download links or comparison of unrelated products.
struct UpdateRow:Identifiable,Equatable,Sendable {
    enum Verdict:String,CaseIterable,Sendable {
        case newer,same,older,ambiguous,missing,untrusted,unknown,installed,invalid
        func label(_ ru:Bool)->String {
            switch self {
            case .newer:ru ? "Есть новее":"Newer copy"
            case .same:ru ? "Совпадает":"Same version"
            case .older:ru ? "Старее":"Older copy"
            case .ambiguous:ru ? "Несколько копий":"Multiple matches"
            case .missing:ru ? "Нет совпадения":"No match"
            case .untrusted:ru ? "Проверьте подписи":"Verify publisher"
            case .unknown:ru ? "Несравнимо":"Not comparable"
            case .installed:ru ? "Уже в Программах":"Already installed"
            case .invalid:ru ? "Не удалось прочитать":"Could not read"
            }
        }
        var caution:Bool {
            switch self {case .invalid,.ambiguous,.untrusted,.unknown:true;default:false}
        }
    }
    let id=UUID()
    let title:String
    let bundle:String
    let team:String
    let current:String
    let offered:String
    let verdict:Verdict

    static func installedLocation(_ url:URL,user:String=NSUserName())->Bool {
        guard url.isFileURL,(url.host ?? "").isEmpty,url.query==nil,url.fragment==nil,
              url.path==url.standardizedFileURL.path,
              StudioFile.component(url.lastPathComponent,allowed:["app"]) else {return false}
        let parts=url.deletingLastPathComponent().pathComponents
        return parts==["/","Applications"] || parts==["/","Users",user,"Applications"]
    }
    static func assess(_ next:ApplicationRecord?,matches:[ApplicationRecord])->Self {
        guard let next else {
            return Self(title:"—",bundle:"—",team:"—",current:"—",offered:"—",verdict:.invalid)
        }
        let options=matches.filter{$0.identifier==next.identifier && $0.url != next.url}
        let selected=options.count==1 ? options.first:nil
        let verdict:Verdict
        if !next.otherDeveloper || next.seal==nil {verdict = .untrusted}
        else if installedLocation(next.url) {verdict = .installed}
        else if options.count>1 {verdict = .ambiguous}
        else if let selected {
            if selected.seal==nil {verdict = .untrusted}
            else {
                switch selected.comparison(with:next) {
                case .newer:verdict = .newer
                case .older:verdict = .older
                case .same:verdict = .same
                case .notComparable:verdict = .unknown
                case .unverified,.unrelated:verdict = .untrusted
                }
            }
        } else {verdict = .missing}
        func version(_ record:ApplicationRecord)->String {
            record.build==record.version ? record.version:record.version+" ("+record.build+")"
        }
        return Self(title:next.title,bundle:next.identifier,team:next.team ?? "—",
                    current:selected.map(version) ?? "—",offered:version(next),verdict:verdict)
    }
    /// The caller invokes this on a utility task. Never load a selected executable.
    static func inspect(_ url:URL)->Self {
        let next=SoftwareReview.inspect(url)
        guard let next,next.otherDeveloper,next.seal != nil,!installedLocation(next.url),!Task.isCancelled
        else {return assess(next,matches:[])}
        let registered=NSWorkspace.shared.urlsForApplications(withBundleIdentifier:next.identifier)
        let targets=Set(registered.filter{installedLocation($0)}.map{$0.standardizedFileURL})
        var found=[ApplicationRecord]()
        for target in targets.prefix(12) {
            guard !Task.isCancelled else {break}
            guard let item=SoftwareReview.inspect(target),installedLocation(item.url),
                  item.identifier==next.identifier,item.url.path==target.path,
                  !item.node.sameObject(next.node) else {continue}
            found.append(item)
        }
        if targets.count>12 {
            return Self(title:next.title,bundle:next.identifier,team:next.team ?? "—",current:"—",
                        offered:next.version,verdict:.ambiguous)
        }
        return assess(next,matches:found)
    }

    /// Keep a plain text report free of user paths, app filenames and links.
    static func report(_ rows:[Self],ru:Bool)->Data? {
        guard (1...UpdateSession.cap).contains(rows.count) else {return nil}
        var text=ru ? "Локальные копии · YSKlanet\n\n":"Local copies · YSKlanet\n\n"
        func numeric(_ label:String)->String {
            label.utf8.count<=164 && label.utf8.allSatisfy{(48...57).contains($0) || [32,40,41,46].contains($0)} ? label:"—"
        }
        for row in rows {
            text+=[row.bundle,row.team,numeric(row.current)+" → "+numeric(row.offered),row.verdict.label(ru)].joined(separator:" · ")+"\n"
        }
        return Data(text.utf8)
    }
}

@Observable @MainActor
final class UpdateSession {
    nonisolated static let cap=16
    private(set) var rows=[UpdateRow]()
    private(set) var total=0
    private(set) var rejected=false
    private(set) var active=false
    @ObservationIgnored private var current=UUID()
    @ObservationIgnored private var task:Task<Void,Never>?
    @ObservationIgnored private var access=[SessionSelection]()
    func begin(_ urls:[URL]) {
        guard !active else {return}
        reset()
        guard (1...Self.cap).contains(urls.count),Set(urls.map(\.standardizedFileURL)).count==urls.count,
              urls.allSatisfy({$0.isFileURL && ($0.host ?? "").isEmpty && !$0.path.hasPrefix("/Network/") &&
                  StudioFile.component($0.lastPathComponent,allowed:["app"])}) else {rejected=true;return}
        total=urls.count;active=true
        let epoch=current
        access=urls.map{SessionSelection($0)}
        task=Task { [weak self] in
            for url in urls {
                guard !Task.isCancelled,self?.current==epoch else {return}
                let worker=Task.detached(priority:.utility){UpdateRow.inspect(url)}
                let row=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,let self,current==epoch else {return}
                rows.append(row)
            }
            guard let self,current==epoch else {return}
            releaseSelections();active=false;task=nil
        }
    }
    private func releaseSelections() {
        for grant in access {grant.close()}
        access.removeAll()
    }
    func reset() {
        current=UUID();task?.cancel();task=nil
        releaseSelections();rows=[];total=0;rejected=false;active=false
    }
}

extension EdgeModel {
    func selectUpdates() {
        guard !suspended,!mac.updates.active,!mac.software.busy else {return}
        let epoch=fileSession
        let panel=filePicker()
        panel.allowedContentTypes=[.applicationBundle]
        panel.canChooseDirectories=false;panel.treatsFilePackagesAsDirectories=false
        panel.message=l("Выберите до 16 новых копий .app вне папки «Программы». Будут проверены только выбранные программы и их локальные совпадения.",
                        "Select up to 16 new .app copies outside Applications. Only selected apps and their local matches are checked.")
        panel.prompt=l("Сравнить","Compare")
        panel.begin { [weak self] answer in
            guard let self,!suspended,fileSession==epoch,answer == .OK,!mac.software.busy else {return}
            mac.updates.begin(panel.urls)
        }
    }
}
