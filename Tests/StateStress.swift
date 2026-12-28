import Foundation
import AppKit

struct Repeatable {
    private var state: UInt64 = 1712815
    mutating func index(_ count:Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 29) % UInt64(count))
    }
    mutating func choose<T: CaseIterable>(_ values:T.Type) -> T where T.AllCases == [T] {
        T.allCases[index(T.allCases.count)]
    }
    mutating func unit() -> Double { Double(index(1111))/1110.0 }
}

@main
struct Validation {
    @MainActor static func stressSessions() {
        let local=EdgeModel(defaults:nil)
        let desk=local.background
        let date=PlanDay(local.date)
        let values=(0..<20).map{WorkStep(title:"Check \($0)",due:date.plus($0%3-1))}
        local.projects.edit{$0.steps=values}
        let ids=values.map{ActivityRoute.step(local.project.id,$0.id)}
        var clock=0.0
        var opened=0
        var maxOptions=0
        var maxActive=0
        var rng=Repeatable()
        var kinds=Set<PerimeterStyle>()
        let encoder=JSONEncoder()
        desk.presentReminder={
            precondition(local.mayFloatActivity && !local.suspended && !local.paused)
            opened+=1
        }
        defer {desk.presentReminder=nil}
        for i in 0..<16_000 {
            autoreleasepool {
                clock+=Double(rng.index(87))
                let id=ids[rng.index(ids.count)]
                let idx=rng.index(6)
                switch rng.index(34) {
                case 0...6:
                    desk.schedule(id,minutes:TaskRevisit.intervals[rng.index(4)],model:local,now:clock)
                case 7:
                    desk.cancel(id)
                case 8:
                    local.toggleTask(values[rng.index(values.count)].id)
                case 9:
                    local.mac.choices.setActivity(rng.choose(ActivitySource.self),show:rng.index(2)==0)
                case 10:
                    local.prefs.hideIslandContent.toggle()
                case 11:
                    desk.clear()
                case 12:
                    local.paused.toggle()
                case 13:
                    local.prefs.reduceMotion.toggle()
                case 14:
                    local.prefs.globeFollows.toggle()
                case 15:
                    local.mac.choices.group=rng.choose(BounceGroup.self)
                    local.mac.choices.toggleKey(UInt16(rng.index(128)))
                case 16:
                    local.mac.choices.earlyThermalPause=rng.index(2)==0
                    local.mac.choices.globeScroll=rng.index(2)==0
                    local.mac.choices.showTaskRequests=rng.index(2)==0
                    local.mac.choices.cleanAll=rng.index(2)==0
                case 17:
                    local.pinActivity(id)
                case 18,19:
                    let kind=rng.choose(PerimeterStyle.self)
                    local.previewEdges(kind)
                    kinds.insert(kind)
                case 20:
                    local.prefs.language=rng.choose(Language.self)
                case 21:
                    local.prefs.design.perimeter.placement=rng.choose(PerimeterPlacement.self)
                    local.prefs.design.perimeter.source=rng.choose(ProgressSource.self)
                case 22:
                    local.prefs.design.perimeter.follow.toggle()
                    local.prefs.design.perimeter.pulse.toggle()
                    local.prefs.design.perimeter.behind.toggle()
                case 23:
                    local.prefs.design.perimeter.width=max(0.1,rng.unit())
                    local.prefs.design.perimeter.speed=max(0.1,rng.unit())
                    local.prefs.design.perimeter.intensity=max(0.1,rng.unit())
                case 24:
                    local.bindLook(idx)
                case 25:
                    local.bindLook()
                case 26:
                    local.saveLook(idx)
                    local.rename(idx,as:"Probe \(i)")
                case 27:
                    local.recall(idx)
                case 28:
                    local.undoLook()
                default:local.endTrial(keep:rng.index(2)==0)
                }
                desk.tick(local,now:clock)
                maxActive=max(maxActive,desk.reminders.count)
                let digest=local.activity(peripheral:true)
                if local.prefs.hideIslandContent {
                    precondition(desk.reminders.isEmpty && digest.lines.isEmpty && local.activityBadge().isEmpty)
                } else {
                    precondition(local.activityBadge()==digest.status)
                }
                precondition(Set(digest.lines.map(\.id)).count==digest.lines.count)
                precondition(desk.reminders.count<=TaskRevisit.maximum && local.mac.choices.selectedKeys.count<=8)
                precondition((14...52).contains(Int(local.prefs.design.perimeter.points)))
                if i.isMultiple(of:11) {
                    let controls=try! encoder.encode(local.mac.choices)
                    maxOptions=max(maxOptions,controls.count)
                    precondition(MacChoices.decode(controls)==local.mac.choices)
                    precondition(ProjectBook.decode(try! encoder.encode(local.projects.book))==local.projects.book)
                    precondition(Preferences.decode(try! encoder.encode(local.prefs))==local.prefs)
                    precondition(SavedLook.decode(try! encoder.encode(local.looks))==local.looks)
                }
            }
        }
        precondition(opened>0 && maxActive>1 && kinds.count==PerimeterStyle.allCases.count)
        print("PASS 16000 edge, reminder, project and privacy transitions; \(kinds.count) styles, \(opened) reminder callbacks, peak \(maxActive) pending; UI options \(maxOptions)/8192 bytes")
    }
    @MainActor static func main() {
        let model = EdgeModel(defaults:nil)
        model.projects.edit { p in p.add("Первый шаг") }
        for i in 1...4 {
            model.editProjects { $0.create("Work \(i)",color:.teal,kind:.development) }
            model.bindLook()
        }
        var rng = Repeatable()
        var visited = Set<GestureAction>()
        var applied = Set<Starter>()
        var switches = 0
        var maxPreference = 0
        var maxScene = 0
        var gestures = 0
        var looks = 0
        let encoder = JSONEncoder()
        let start = Date()
        for idx in 0..<24_000 {
            autoreleasepool {
                model.deskSheet = nil
                switch rng.index(25) {
                case 0,1,2,3,4,5,6,7:
                    let input = rng.choose(GestureKind.self)
                    var action = rng.choose(GestureAction.self)
                    if action == .sample { action = .wheel } // No system picker in automated runs.
                    model.prefs.gestures[input] = action
                    model.handle(GestureStep(kind:input,direction:rng.index(2)==0 ? -1 : 1),haptic:false)
                    visited.insert(action)
                    gestures += 1
                case 8:
                    let preset = rng.choose(Starter.self)
                    model.applyStarter(preset)
                    applied.insert(preset)
                case 9:
                    let slot = rng.index(6)
                    model.saveLook(slot)
                    model.rename(slot,as:"Профиль \(idx)")
                    looks += 1
                case 10: model.recall(rng.index(6))
                case 11:
                    model.prefs.schedule = rng.choose(Schedule.self)
                    model.prefs.design.dayStart = rng.index(24)
                    model.prefs.design.nightStart = rng.index(24)
                    model.prefs.design.sanitize()
                case 12:
                    model.choose(rng.choose(Theme.self))
                    switches += 1
                case 13:
                    model.prefs.design.particle = rng.choose(ParticleKind.self)
                    model.prefs.design.wind = rng.choose(Wind.self)
                    model.prefs.design.halo = rng.choose(Halo.self)
                    model.prefs.design.skin = rng.choose(Skin.self)
                    model.prefs.design.shape = rng.choose(PanelShape.self)
                case 14:
                    model.prefs.design.palette.first = rng.unit()
                    model.prefs.design.palette.second = rng.unit()
                    model.prefs.design.palette.third = rng.unit()
                    model.prefs.design.palette.form = rng.unit()
                    model.prefs.design.palette.angle = rng.unit()
                case 15: model.undoLook()
                case 16: model.tryScene()
                case 17: model.endTrial(keep:rng.index(2)==0)
                case 18: model.cycleProject(rng.index(2) == 1 ? 1 : -1)
                case 19:
                    model.prefs.orbitActions[rng.index(8)] = rng.choose(OrbitAction.self)
                    model.prefs.design.turn = rng.choose(TurnEffect.self)
                case 20:
                    if let id = model.project.steps.first?.id { model.toggleTask(id) }
                case 21: model.bindLook()
                case 22:
                    model.projects.edit { p in p.memo = "Sample \(idx)" }
                case 23:
                    model.prefs.hideIslandContent.toggle()
                default: model.changeIslandPage(by:rng.index(529)-264)
                }
                let p = model.prefs
                precondition((0..<8).contains(model.islandPage))
                precondition(model.projects.book.valid)
                precondition(model.prefs.orbitActions.count == 8)
                precondition(model.looks.count == 6)
                precondition(model.theme == p.resolved(on:model.date))
                precondition((0.1...1).contains(p.density))
                precondition((0.1...1).contains(p.design.size))
                precondition(p.design.dayStart != p.design.nightStart)
                precondition(!model.pinned || model.expanded)
                let blob = try! encoder.encode(p)
                maxPreference = max(blob.count,maxPreference)
                precondition(Preferences.decode(blob) == p)
                if idx.isMultiple(of:9) {
                    let book = try! encoder.encode(model.projects.book)
                    precondition(ProjectBook.decode(book) == model.projects.book)
                    let sceneData = try! encoder.encode(model.looks)
                    maxScene = max(sceneData.count,maxScene)
                    precondition(SavedLook.decode(sceneData) == model.looks)
                }
            }
        }
        precondition(visited == Set(GestureAction.allCases.filter { $0 != .sample }))
        precondition(applied.count == Starter.allCases.count)
        print("PASS 24000 deterministic model transitions, in-memory only, with \(gestures) gesture actions and \(looks) scene writes")
        print("Visited \(visited.count) mappings including Off (system sampler excluded), \(applied.count) presets and \(switches) direct theme choices")
        print("Max preference payload \(maxPreference)/4096 bytes, max six-slot payload \(maxScene)/24576 bytes")
        stressSessions()
        print("Elapsed seconds \(Date().timeIntervalSince(start))")
    }
}
