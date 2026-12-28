import AppKit
import Observation

@MainActor
enum DisplayMap {
    static func id(_ screen:NSScreen)->UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    static func find(_ id:UInt32)->NSScreen? {NSScreen.screens.first{Self.id($0)==id}}
    static func best(_ rect:CGRect)->NSScreen? {
        let options=NSScreen.screens
        func area(_ screen:NSScreen) -> CGFloat {
            let r=screen.visibleFrame.intersection(rect)
            return r.isNull ? 0:r.width*r.height
        }
        guard let best=options.max(by:{area($0)<area($1)}),area(best)>0 else {return nil}
        return best
    }
    static func flip(_ rect:CGRect) throws -> CGRect {
        guard let screen=NSScreen.screens.first else {throw WindowMover.Failure.lost}
        return WindowLayout.flip(rect,primaryTop:screen.frame.maxY)
    }
}

@Observable @MainActor
final class Arrangement {
    struct Member:Identifiable {
        let id=UUID()
        let item:WindowIndex.Entry
        let saved:WorkspaceFrame
        let display:UInt32
        var valid:Bool { !item.app.isTerminated }
        var label:String { item.app.localizedName ?? "App" }
    }
    struct Collection:Identifiable {
        let id=UUID()
        let name:String
        let members:[Member]
    }
    enum Status {case fresh,duplicate,missing,adjusted,changed,reverted,failed,partial}
    var members:[Member]=[]
    var sets:[Collection]=[]
    var title=""
    var grid=WindowGrid.two
    private(set) var status=Status.fresh
    private(set) var undo:[Member]=[]
    private let mover=WindowMover()

    private func member(_ entry:WindowIndex.Entry) throws -> Member {
        guard AXIsProcessTrusted(),WindowIndex.regular(entry.element,entry.app) else {throw WindowMover.Failure.lost}
        let current=try DisplayMap.flip(WindowMover.measure(entry.element))
        guard let screen=DisplayMap.best(current),let saved=WorkspaceFrame(current,in:screen.visibleFrame) else {
            throw WindowMover.Failure.lost
        }
        return Member(item:entry,saved:saved,display:DisplayMap.id(screen))
    }
    func add(_ entry:WindowIndex.Entry) {
        guard members.count<6 else {return}
        guard !members.contains(where:{CFEqual($0.item.element,entry.element)}) else {status = .duplicate;return}
        do {members.append(try member(entry));status = .fresh}
        catch {status = .missing}
    }
    func save() {
        let label=String(title.trimmingCharacters(in:.whitespacesAndNewlines).prefix(42))
        guard !label.isEmpty,!members.isEmpty,sets.count<8 else {return}
        do {
            let updated=try members.map{try member($0.item)}
            sets.append(Collection(name:label,members:updated))
            members=updated;title="";status = .fresh
        } catch {status = .missing}
    }
    func load(_ saved:Collection) {
        members=saved.members;status = .fresh
    }
    func move(_ from:Int,_ to:Int) {
        guard members.indices.contains(from),members.indices.contains(to) else {return}
        members.swapAt(from,to)
    }
    private func write(_ source:Member,_ target:CGRect) throws -> Bool {
        guard let screen=DisplayMap.find(source.display) else {throw WindowMover.Failure.lost}
        let change=WindowMover.Change(owner:source.item.app,window:source.item.element,
            original:try DisplayMap.flip(source.saved.restored(in:screen.visibleFrame)))
        let requested=try DisplayMap.flip(target)
        try mover.set(change,to:requested)
        return try PeekGeometry.similar(WindowMover.measure(source.item.element),requested)
    }
    func apply(gridOn destination:NSScreen?,gap:CGFloat,isUndo:Bool=false) {
        let list=isUndo ? undo:members
        guard !list.isEmpty,destination==nil || grid.slots.count>=list.count else {status = .missing;return}
        var before=[Member]()
        var goals=[CGRect]()
        do {
            // Validate every member and display before a single frame is changed.
            for (i,saved) in list.enumerated() {
                before.append(try member(saved.item))
                if let destination, NSScreen.screens.contains(destination) {
                    goals.append(grid.slots[i].frame(in:destination.visibleFrame,gap:gap))
                } else {
                    guard destination==nil,let screen=DisplayMap.find(saved.display) else {throw WindowMover.Failure.lost}
                    goals.append(saved.saved.restored(in:screen.visibleFrame))
                }
            }
        } catch {status = .missing;return}
        var changed=[Member]()
        var exact=true
        do {
            for (member,goal) in zip(before,goals) {
                changed.append(member)
                if try !write(member,goal) {exact=false}
            }
            undo=isUndo ? []:before
            status=exact ? (isUndo ? .reverted:.changed):.adjusted
        } catch {
            var failed=[Member]()
            for member in changed.reversed() {
                guard let screen=DisplayMap.find(member.display),
                      (try? write(member,member.saved.restored(in:screen.visibleFrame)))==true
                else {failed.append(member);continue}
            }
            if !failed.isEmpty {undo=failed}
            status=failed.isEmpty ? .failed:.partial
        }
    }
    func clear() { sets=[];members=[];undo=[];title="";status = .fresh }
}
