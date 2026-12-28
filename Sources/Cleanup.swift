import SwiftUI
import AppKit
import Observation

@Observable @MainActor
final class CleanupDesk {
    enum Status {case fresh,scanning,ready,rechecking,failed,trashed,changed}
    private(set) var status=Status.fresh
    private(set) var report:FolderReport?
    private(set) var grant:LocalAccess?
    private(set) var chosen=[UUID:UUID]()
    var selection:RecycleBatch?
    var recursive=false
    private(set) var marks=Set<UUID>()
    private(set) var progress:ReviewProgress?
    private(set) var moved=0
    private(set) var requested=0
    var markedSize:Int64 {report?.files.filter{marks.contains($0.id)}.reduce(Int64(0)){$0+$1.size} ?? 0}
    func canMark(_ file:AuditedFile)->Bool {
        marks.contains(file.id) || (marks.count<RecycleBatch.limit && markedSize+file.size<=FileReview.readLimit/2)
    }
    func mark(_ file:AuditedFile,in group:DuplicateSet) {
        guard !busy,group.items.contains(file),file != keeper(group),canMark(file) else {return}
        if marks.contains(file.id) {marks.remove(file.id)} else {marks.insert(file.id)}
    }
    func unmark() {marks=[]}
    func askMarked() {
        guard !busy,let report,!marks.isEmpty else {return}
        var instructions=[RecyclePlan]()
        for group in report.duplicates {
            guard let keep=keeper(group) else {continue}
            for item in group.items where marks.contains(item.id) {
                guard let plan=RecyclePlan(report:report,group:group.id,keep:keep.id,trash:item.id) else {
                    status = .changed;return
                }
                instructions.append(plan)
            }
        }
        guard instructions.count==marks.count,let list=RecycleBatch(instructions) else {status = .changed;return}
        selection=list
    }
    var pageSize=20
    private(set) var outstanding=false
    var busy:Bool {outstanding || status == .scanning || status == .rechecking}
    @ObservationIgnored private var current:Task<Void,Never>?
    @ObservationIgnored private var epoch:UInt64=0

    func select(_ access:LocalAccess) {
        guard access.kind == .folder,!busy else {access.close();return}
        reset()
        grant=access
        scan()
    }
    func scan(afterTrash:Bool=false) {
        guard let grant,!grant.closed,!busy else {return}
        if !afterTrash {moved=0;requested=0}
        chosen=[:];report=nil;selection=nil;pageSize=20;marks=[]
        let folder=grant.url,deep=recursive
        let ticket=epoch
        status = .scanning
        progress=nil
        current=Task { [weak self] in
            let (events,updates)=AsyncStream<ReviewProgress>.makeStream(bufferingPolicy:.bufferingNewest(1))
            let worker=Task.detached(priority:.utility) {
                defer {updates.finish()}
                return FileReview.scan(folder,recursive:deep) {updates.yield($0)}
            }
            let result=await withTaskCancellationHandler(operation:{
                for await event in events {
                    guard !Task.isCancelled,let self,self.epoch==ticket else {break}
                    self.progress=event
                }
                return await worker.value
            },onCancel:{worker.cancel()})
            guard let self,epoch==ticket,!Task.isCancelled else {return}
            progress=nil
            report=result
            status=result==nil ? .failed : (afterTrash ? .trashed:.ready)
            current=nil
        }
    }
    func keeper(_ group:DuplicateSet)->AuditedFile? {
        group.items.first(where:{$0.id==chosen[group.id]}) ?? group.items.first
    }
    func keep(_ file:AuditedFile,in group:DuplicateSet) {
        guard !busy,group.items.contains(file) else {return}
        marks.remove(file.id);chosen[group.id]=file.id
    }
    func ask(_ file:AuditedFile,in group:DuplicateSet) {
        guard !busy,let report,let safe=keeper(group) else {return}
        guard let plan=RecyclePlan(report:report,group:group.id,keep:safe.id,trash:file.id) else {status = .changed;return}
        selection=RecycleBatch([plan])
    }
    func commit(_ plan:RecycleBatch,model:EdgeModel) {
        guard !busy,let grant,!grant.closed,let report,selection?.id==plan.id,plan.matches(report,keepers:chosen)
        else {return}
        moved=0;requested=plan.steps.count;selection=nil;status = .rechecking;outstanding=true
        let ticket=epoch
        current=Task { [weak self,weak model] in
            let worker=Task.detached(priority:.userInitiated){plan.recycle()}
            let count=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            self?.outstanding=false
            guard let self,epoch==ticket,!Task.isCancelled else {return}
            current=nil
            moved=count
            if count>0 {
                if let model {model.post(.maintenance,model.l("В Корзину перемещено · ","Moved to Trash · ")+String(count))}
                status = .trashed
                scan(afterTrash:true)
            } else {status = .changed}
        }
    }
    func reset() {
        epoch &+= 1
        current?.cancel();current=nil
        selection=nil;report=nil;chosen=[:];marks=[];moved=0;requested=0;progress=nil
        grant?.close();grant=nil
        status = .fresh
    }
}

struct CleanFolderView:View {
    let model:EdgeModel
    private var desk:CleanupDesk {model.mac.cleanup}
    @State private var largest=false
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        @Bindable var desk=desk
        HStack(spacing:10) {
            ToolHeading(name:l("Порядок в папке","Folder cleanup"),hint:desk.grant?.url.lastPathComponent)
            Spacer()
            if desk.grant != nil {
                if !desk.busy {
                    Button {desk.scan()} label:{Image(systemName:"arrow.clockwise")}
                        .buttonStyle(EdgeButton()).help(l("Повторить","Rescan"))
                }
                Button(desk.busy ? l("Стоп","Stop"):l("Закрыть","Close")) {desk.reset()}
                    .buttonStyle(EdgeButton()).disabled(desk.status == .rechecking)
            }
            Button(l("Выбрать папку…","Choose folder…")) {
                model.selectLocal(folder:true) {desk.select($0)}
            }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(desk.busy)
        }
        HStack(spacing:14) {
            Toggle(l("Проверять подпапки","Include subfolders"),isOn:$desk.recursive)
                .toggleStyle(.checkbox).disabled(desk.busy)
                .onChange(of:desk.recursive){_,_ in if desk.grant != nil {desk.scan()}}
            if let report=desk.report {
                Text(l("Папок · ","Folders · ")+String(report.folderCount)).font(.figures(12)).foregroundStyle(model.skin.muted)
            }
        }
        if desk.busy {
            HStack(spacing:11) {
                if let progress=desk.progress {
                    if let p=progress.percent {
                        Text(l("Сравнение","Comparing")).font(.planet(13))
                        ProgressView(value:Double(p),total:100).progressViewStyle(.linear).tint(model.skin.accent)
                    } else {ProgressView().controlSize(.small)}
                    Text(progress.label(model.ru)).font(.figures(12,600))
                } else {
                    ProgressView().controlSize(.small)
                    Text(desk.status == .scanning ? l("Проверяем папку…","Reviewing folder…"):
                        l("Проверяем пары ещё раз…","Rechecking pairs…")).font(.planet(13))
                }
            }
        }
        if let result=desk.report {
            stats(result)
            Picker(l("Показать","Show"),selection:$largest) {
                Text(l("Дубликаты","Duplicates")).tag(false)
                Text(l("По размеру","Largest first")).tag(true)
            }.pickerStyle(.segmented).frame(maxWidth:355).onChange(of:largest){_,_ in desk.pageSize=20}
            if result.partial {
                ToolHint(value:l("Проверена часть файлов. Достигнут лимит или файл изменился во время чтения.",
                    "Partial scan. A limit was reached or a file changed while reading."),warning:true)
            }
            if result.protectedCount>0 {
                ToolHint(value:l("Вне сравнения · ","Not compared · ")+String(result.protectedCount)+l(
                    ". Файлы с метками, комментариями Finder, ресурсами или недоступными атрибутами.",
                    ". These files have tags, Finder comments, resource forks or unavailable attributes."))
            }
            if desk.status == .trashed {
                let progress=String(desk.moved)+"/"+String(desk.requested)
                ToolHint(value:l("В Корзине · ","In Trash · ")+progress+l(". Восстановление через Finder.",". Restore in Finder."),warning:desk.moved<desk.requested)
            }
            if !desk.marks.isEmpty {
                HStack {
                    Text(String(desk.marks.count)+"/8  ·  "+StudioFile.byteString(desk.markedSize)).font(.figures(13,650))
                    Spacer()
                    Button(l("Снять отметки","Uncheck")){desk.unmark()}.buttonStyle(EdgeButton())
                    Button(l("Проверить выбор…","Review…")){desk.askMarked()}
                        .buttonStyle(EdgeButton(tint:model.skin.accent))
                }.disabled(desk.busy || desk.status == .changed)
            }
            if largest {largeList(result)}
            else if result.duplicates.isEmpty {
                ToolHint(value:l("Среди проверенных файлов совпадений нет.","No duplicates among checked files."))
            } else {
                LazyVStack(alignment:.leading,spacing:15) {
                    ForEach(result.duplicates.prefix(desk.pageSize)) {group in
                        groupView(group)
                    }
                }
            }
            if desk.pageSize<(largest ? result.files.count:result.duplicates.count) {
                Button(l("Показать ещё","Show more")) {desk.pageSize+=20}.buttonStyle(EdgeButton())
            }
        } else if !desk.busy {
            Block {
                ToolEntry(symbol:"folder",title:l("Одна локальная папка","One local folder"),
                          subtitle:l("Подпапки можно включить отдельно. Системные папки и пакеты пропускаются.",
                                     "Subfolders are optional. Skips system folders and app packages."),tint:model.skin.accent) {}
                Rule()
                ToolEntry(symbol:"doc.on.doc",title:l("Точные копии","Exact copies"),
                          subtitle:l("Проверяем размер и SHA-256. Сохраняем выбранный экземпляр.",
                                     "Compare size and SHA-256. Mark which copy to keep."),tint:model.skin.accent) {}
                Rule()
                ToolEntry(symbol:"trash",title:l("До восьми копий","Up to eight copies"),
                          subtitle:l("Отметьте лишние файлы общим объёмом до 1 ГиБ. Сверьте список перед отправкой в Корзину.",
                                     "Select up to 1 GiB of duplicates. Review before moving to Trash."),tint:model.skin.accent) {}
            }
        }
        if desk.status == .failed || desk.status == .changed {
            ToolHint(value:l("Нельзя подтвердить состояние папки или файла. Проверьте права и выполните поиск повторно.",
                "Could not verify the folder or file. Check access and scan again."),warning:true)
        }
        ToolHint(value:l("До 3000 объектов, 160 папок и четырёх уровней вложенности. Читаем до 2 ГиБ суммарно для сравнения совпадающих размеров, до 512 МиБ на файл. Только локальные документы и медиа. Жёсткие ссылки, исполняемые и скрытые файлы пропускаются.",
            "Up to 3,000 entries, 160 folders and four levels below the root. Equal-size files are hashed up to 2 GiB total, 512 MiB per file. Local media and documents only. Skips hard links, hidden files and executables."))
            .sheet(item:$desk.selection){plan in
                RecycleReview(model:model,batch:plan)
            }
    }
    private func stats(_ report:FolderReport)->some View {
        HStack(spacing:16) {
            counter(l("Документы","Documents"),String(report.files.count))
            counter(l("Пропущено","Skipped"),String(report.ignored))
            counter(l("Группы","Groups"),String(report.duplicates.count))
            counter(l("Объём копий","Copies"),StudioFile.byteString(report.redundant))
        }.padding(16).background(model.skin.surface,in:RoundedRectangle(cornerRadius:13))
    }
    private func counter(_ name:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(name).font(.planet(12)).foregroundStyle(model.skin.muted)
            Text(value).font(.figures(17,600)).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func largeList(_ report:FolderReport)->some View {
        Block {
            ForEach(Array(report.files.prefix(desk.pageSize).enumerated()),id:\.element.id) {i,file in
                if i>0 {Rule()}
                ToolEntry(symbol:"doc",title:file.relative,subtitle:file.readableSize) {reveal(file)}
                    .help(file.relative)
            }
        }
    }
    private func reveal(_ file:AuditedFile)->some View {
        FlatIcon(symbol:"folder",label:l("Показать в Finder","Reveal in Finder")) {
            if let folder=desk.report?.directory,file.contained(in:folder),file.fresh {NSWorkspace.shared.activateFileViewerSelecting([file.url])}
        }
    }
    private func groupView(_ group:DuplicateSet)->some View {
        VStack(alignment:.leading,spacing:7) {
            Text("\(group.items.count) × "+(group.items.first?.readableSize ?? ""))
                .font(.figures(12)).foregroundStyle(model.skin.muted)
            LazyVStack(spacing:0) {
                ForEach(Array(group.items.enumerated()),id:\.element.id) {i,file in
                    let keep=desk.keeper(group)==file
                    if i>0 {Rule()}
                    ToolEntry(symbol:keep ? "checkmark.shield.fill":"doc",title:file.relative,
                              subtitle:Date(timeIntervalSince1970:Double(file.node.modified)).formatted(date:.abbreviated,time:.shortened),
                              tint:keep ? model.skin.accent:model.skin.muted) {
                        reveal(file)
                        if keep {
                            Text(l("Оставить","Keep")).font(.planet(12,650)).foregroundStyle(model.skin.accent)
                        } else {
                            FlatIcon(symbol:desk.marks.contains(file.id) ? "checkmark.square.fill":"square",
                                     label:l("Отметить копию","Mark duplicate")){desk.mark(file,in:group)}
                                .disabled(!desk.canMark(file))
                                .accessibilityValue(desk.marks.contains(file.id) ? l("Выбрано","Selected"):l("Не выбрано","Not selected"))
                            Button(l("Оставить эту","Keep this")){desk.keep(file,in:group)}.buttonStyle(EdgeButton())
                            FlatIcon(symbol:"trash",label:l("В Корзину…","Move to Trash…")){desk.ask(file,in:group)}
                        }
                    }.help(file.relative)
                }
            }.disabled(desk.busy || desk.status == .changed).background(model.skin.surface,in:RoundedRectangle(cornerRadius:12))
        }
    }
}

private struct RecycleReview:View {
    let model:EdgeModel
    let batch:RecycleBatch
    private var desk:CleanupDesk {model.mac.cleanup}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Text(l("Сверьте копии","Review duplicates")).font(.planet(20,725))
            if let folder=batch.steps.first?.folder {
                Text(folder.root.path).font(.planet(12.5)).foregroundStyle(model.skin.muted)
                    .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    ForEach(batch.steps) {pair in
                        VStack(alignment:.leading,spacing:6) {
                            Label(l("Останется","Keep")+" · "+pair.retained.relative,systemImage:"checkmark.shield")
                                .font(.planet(13,575)).foregroundStyle(model.skin.muted)
                            Label(l("В Корзину","Trash")+" · "+pair.copy.relative,systemImage:"trash")
                                .font(.planet(13.5,675)).foregroundStyle(model.skin.accent)
                            Text(pair.copy.readableSize).font(.figures(12))
                        }.fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                        Rule()
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(maxHeight:312)
            ToolHint(value:l("Сравним содержимое ещё раз. Даты и другие атрибуты могут различаться. При изменении файла остановимся. Перемещённые копии останутся в Корзине.",
                             "Data is rechecked. Dates and other attributes may differ. If a file changes, processing stops. Completed moves stay in Trash."))
            HStack {
                Text(String(batch.steps.count)+" · "+StudioFile.byteString(batch.bytes)).font(.figures(13,650))
                Spacer()
                Button(l("Отмена","Cancel")){desk.selection=nil}.keyboardShortcut(.cancelAction)
                Button(l("В Корзину","Move to Trash"),role:.destructive){desk.commit(batch,model:model)}
                    .disabled(desk.busy)
            }
        }.frame(width:486).padding(24).background(model.skin.surface).preferredColorScheme(.dark)
    }
}
