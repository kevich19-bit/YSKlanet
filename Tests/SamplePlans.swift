import Foundation

/// Local content check using exactly the plan importer that ships in the app.
enum SampleError: Error {case invalid(String)}
@main enum SamplePlans {
    static func main() throws {
        let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath,isDirectory:true)
        let catalog=try String(contentsOf:root.appendingPathComponent("Sources/Catalog.swift"),encoding:.utf8)
        let cases=catalog.components(separatedBy:"enum StationLink").last!.components(separatedBy:"var id:").first!
        let keys=Set(cases.split(separator:"\n").filter{$0.trimmingCharacters(in:.whitespaces).hasPrefix("case ")}
          .flatMap{$0.trimmingCharacters(in:.whitespaces).dropFirst(5).split(separator:",").map(String.init)})
        precondition(keys.count==42)
        var verified=0
        for code in ["ru","en"] {
            let folder=root.appendingPathComponent("Examples/"+code,isDirectory:true)
            let files=try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
                .filter{$0.pathExtension=="json"}.sorted{$0.lastPathComponent<$1.lastPathComponent}
            guard files.count==6 else {throw SampleError.invalid(code)}
            var book=ProjectBook(code=="ru" ? .ru:.en)
            for url in files {
                let b=try Data(contentsOf:url)
                guard b.count<=16384,let item=PlanTemplate.imported(b),
                      item.entry.tasks.count==6,Set(item.entry.tasks.map(\.title)).count==6,
                      item.entry.tools?.count==8,Set(item.entry.tools ?? []).isSubset(of:keys),
                      item.packet.encode()==b,book.saveTemplate(item),
                      let first=item.instantiate(name:item.entry.title),let next=item.instantiate(name:item.entry.title),
                      first.id != next.id,Set(first.steps.map(\.id)).isDisjoint(with:Set(next.steps.map(\.id))),
                      first.handoff==nil && first.shelf.isEmpty && first.scene==nil && first.memo.isEmpty,
                      first.completed==0 && first.focusSeconds==0 && first.valid && first.favoriteTools==item.entry.tools,
                      first.steps.allSatisfy({$0.due==nil}),first.colors.count==4 else {throw SampleError.invalid(url.lastPathComponent)}
                var withNote=first
                withNote.memo="Private note"
                withNote.handoff="Private resume message"
                guard PlanTemplate(withNote,as:first.title)?.packet.encode()==b else {throw SampleError.invalid("privacy")}
                verified+=1
            }
            guard book.valid && book.library.count==6 else {throw SampleError.invalid("storage")}
        }
        print("PASS",verified,"bilingual sample imports, fresh task IDs, recognized tools, notes and resume messages excluded")
    }
}
