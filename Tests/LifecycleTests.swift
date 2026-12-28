import Foundation
import AppKit

/// Real observers, local notification centers. Never lock the Mac, change power
/// settings, interact with another app or read the system clipboard here.
@main @MainActor
struct LifecycleTests {
    private static let environmentEvents:[Notification.Name]=[
        ProcessInfo.thermalStateDidChangeNotification,.NSProcessInfoPowerStateDidChange,
        NSApplication.didChangeScreenParametersNotification]
    private static let sessionEvents:[Notification.Name]=[
        NSWorkspace.screensDidSleepNotification,NSWorkspace.screensDidWakeNotification,
        NSWorkspace.willSleepNotification,NSWorkspace.didWakeNotification,
        NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.sessionDidBecomeActiveNotification]

    /// Enumerate each valid nesting of three independent away/resume pairs.
    static func orders(_ prefix:[Int]=[],_ steps:[Int]=[0,0,0])->[[Int]] {
        if prefix.count==6 {return [prefix]}
        var result=[[Int]]()
        for i in steps.indices where steps[i]<2 {
            var next=steps
            next[i]+=1
            result+=orders(prefix+[i*2+steps[i]],next)
        }
        return result
    }

    nonisolated static func post(_ bus:NotificationCenter,events:[Notification.Name],times:Int) async -> Bool {
        await withCheckedContinuation { (token:CheckedContinuation<Bool,Never>) in
            DispatchQueue.global(qos:.userInitiated).async {
                let sentOnWorker = !Thread.isMainThread
                for _ in 0..<times {for event in events {bus.post(name:event,object:nil)}}
                // The app enqueues handlers on main. Feed the continuation through
                // the same queue so that this producer's notifications land first.
                DispatchQueue.main.async {token.resume(returning:sentOnWorker)}
            }
        }
    }

    static func main() async {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let model=EdgeModel(defaults:nil)
        model.prefs.island=false
        model.prefs.metrics=false
        model.prefs.reduceMotion=true
        let actual=EdgeController(model:model)
        let workspace=NotificationCenter(),local=NotificationCenter()
        actual.observeWorkspace(workspace)
        actual.observeEnvironment(local)
        let start=ProcessInfo.processInfo.systemUptime
        let events=environmentEvents
        model.suspended=true
        for _ in 0..<16 {
            await withTaskGroup(of:Bool.self) {group in
                for _ in 0..<3 {
                    group.addTask {await post(local,events:events,times:48)}
                }
                for await offUI in group {precondition(offUI)}
            }
        }
        precondition(actual.postedEnvironmentEvents==3*16*3*48)
        print("PASS optimized delivery:",actual.postedEnvironmentEvents,"private environment notifications from three producers")
        model.suspended=false
        let step=WorkStep(title:"Fixture",due:PlanDay(model.date))
        model.projects.edit{$0.steps=[step]}
        let row=ActivityRoute.step(model.project.id,step.id)
        let all=orders()
        precondition(all.count==90 && Set(all).count==90)
        var processed=0,invalidated=0,resumed=0,reminded=0
        for seq in all {
            var away=Set<Int>()
            precondition(!model.suspended)
            for idx in seq {
                let key=idx/2
                if idx.isMultiple(of:2) {away.insert(key)}
                else {away.remove(key)}
                let stamp=model.fileSession
                let token=model.background.epoch
                model.work.clips.remember=true
                model.work.clips.clearHistory()
                model.work.clips.noteCopy("fixture")
                let feed=model.mac.feed
                feed.clear()
                feed.emit(.notice,"Test 123")
                feed.pin(feed.rows[0])
                feed.reveal(feed.rows[0])
                feed.draft.edit("Uncommitted")
                precondition(model.work.clips.history.count==1 && feed.revealing != nil && feed.draft.editing)
                let canSchedule = !model.suspended
                if canSchedule {
                    model.background.schedule(row,minutes:5,model:model)
                    precondition(model.background.reminders[row] != nil)
                    reminded+=1
                }
                let worker=await post(workspace,events:[sessionEvents[idx]],times:1)
                precondition(worker && Thread.isMainThread)
                precondition(model.suspended == !away.isEmpty)
                if !away.isEmpty {
                    precondition(stamp != model.fileSession && token != model.background.epoch)
                    precondition(model.work.clips.history.isEmpty && model.background.reminders.isEmpty)
                    precondition(feed.rows.isEmpty && feed.pinned.isEmpty && feed.revealing==nil)
                    precondition(!feed.draft.editing && feed.draft.text.isEmpty)
                    invalidated+=1
                } else {
                    precondition(stamp==model.fileSession && token==model.background.epoch)
                    resumed+=1
                }
                processed+=1
            }
            precondition(!model.suspended)
            model.work.clips.clearHistory()
            model.mac.feed.clear()
        }
        print("PASS",all.count,"balanced orders,",processed,"transitions,",invalidated,"session resets,",resumed,"full resumes,",reminded,"reminders invalidated")
        let finalEpoch=model.fileSession
        actual.applicationWillTerminate(Notification(name:NSApplication.willTerminateNotification))
        let count=actual.postedEnvironmentEvents
        let lateEnv=await post(local,events:environmentEvents,times:128)
        let lateSession=await post(workspace,events:sessionEvents,times:64)
        precondition(lateEnv && lateSession && !model.suspended && model.fileSession==finalEpoch)
        precondition(actual.postedEnvironmentEvents==count && model.background.reminders.isEmpty)
        print("PASS 768 late events ignored after stop. Elapsed",ProcessInfo.processInfo.systemUptime-start)
        local.removeObserver(actual)
        workspace.removeObserver(actual)
        fflush(nil)
        exit(0)
    }
}
