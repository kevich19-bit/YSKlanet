import Foundation
import CoreFoundation
import Observation

enum PreferenceChoice:String,CaseIterable,Identifiable {
    case ordering, tracking
    var id:String {rawValue}
    var key:String {"studio.ysk.original.v1."+rawValue}
    enum State:Int,Codable,Equatable {case unspecified = -2, denied = -1, off=0, on=1}
    func allowed(_ from:State,_ to:State)->Bool {
        from != .denied && (self == .ordering || from != .unspecified) &&
        from != to && (to == .off || to == .on)
    }
    func read()->State {
        switch self {
        case .ordering:return DockPreference.read()
        case .tracking:return State(rawValue:Int(planetScaling(-1,-1))) ?? .denied
        }
    }
    func write(_ expected:State,_ proposed:State)->Bool {
        switch self {
        case .ordering:return DockPreference.change(expected,proposed)
        case .tracking:
            guard allowed(expected,proposed) else {return false}
            return planetScaling(Int32(expected.rawValue),Int32(proposed.rawValue))==Int32(proposed.rawValue)
        }
    }
}

private enum DockPreference {
    typealias State=PreferenceChoice.State
    private static var key:CFString {"mru-spaces" as CFString}
    private static var domain:CFString {"com.apple.dock" as CFString}
    private static func refresh()->Bool {
        CFPreferencesSynchronize(domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)
    }
    static func read()->State {
        guard refresh(),!CFPreferencesAppValueIsForced(key,domain) else {return .denied}
        guard let value=CFPreferencesCopyValue(key,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost) else {
            return .unspecified
        }
        guard CFGetTypeID(value)==CFBooleanGetTypeID(),let flag=value as? Bool else {return .denied}
        return flag ? .on:.off
    }
    static func change(_ expected:State,_ proposed:State)->Bool {
        guard expected != .denied,expected != proposed,proposed != .denied,read()==expected else {return false}
        let flag:CFBoolean?=proposed == .unspecified ? nil:(proposed == .on ? kCFBooleanTrue:kCFBooleanFalse)
        CFPreferencesSetValue(key,flag,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)
        return refresh() && read()==proposed
    }
}

/// A trial is always reversible. Only the Dock supports an explicit lasting choice.
enum AdjustmentTerm:String,Codable,Identifiable,CaseIterable {
    case trial,short,medium,long,session,keep
    var id:String {rawValue}
    var seconds:Int? {
        switch self {
        case .trial:30
        case .short:300
        case .medium:900
        case .long:1800
        case .session,.keep:nil
        }
    }
    func allowed(_ choice:PreferenceChoice)->Bool {self != .keep || choice == .ordering}
    func title(_ ru:Bool)->String {
        switch self {
        case .trial:ru ? "Проба · 30 с":"Try · 30 s"
        case .short,.medium,.long:String((seconds ?? 0)/60)+(ru ? " мин":" min")
        case .session:ru ? "До выхода":"Until quit"
        case .keep:ru ? "Постоянно":"Keep"
        }
    }
}

struct ReversibleToggle:Equatable,Codable {
    let before:PreferenceChoice.State
    let after:PreferenceChoice.State
    var term:AdjustmentTerm?
    func valid(_ option:PreferenceChoice)->Bool {option.allowed(before,after) && term?.allowed(option) != false}
}

@MainActor @Observable
final class SystemToggle {
    typealias State=PreferenceChoice.State
    enum Outcome {case idle, changed, restored, external, unavailable, failed}
    let option:PreferenceChoice
    private let store:UserDefaults?
    @ObservationIgnored private let read:()->State
    @ObservationIgnored private let write:(State,State)->Bool
    private(set) var current:State?
    private(set) var undo:ReversibleToggle?
    private(set) var outcome=Outcome.idle
    private(set) var until:Double=0
    private(set) var session=false
    var active:Bool {until>0 || session}
    var trial:Bool {until>0 && undo?.term == .trial}
    var awaitingRecovery:Bool {undo != nil && !active && (undo?.term ?? (option == .tracking ? .medium:.keep)) != .keep}
    var canRestore:Bool {undo != nil && undo?.after==current}
    private var lastProbe=0.0
    init(_ key:PreferenceChoice,defaults:UserDefaults?=UserDefaults.standard,
         probe:(()->State)?=nil,save:((State,State)->Bool)?=nil) {
        option=key;store=defaults
        read=probe ?? {key.read()}
        write=save ?? {key.write($0,$1)}
        if let data=defaults?.data(forKey:key.key),data.count<=256,
           let marker=try? JSONDecoder().decode(ReversibleToggle.self,from:data),marker.valid(key) {
            undo=marker
        }
    }
    func refresh() {
        let value=read()
        current=value
        if value == .denied {outcome = .unavailable;return}
        if let undo,value != undo.after {
            // The user, policy or OS changed this setting separately. Never enforce a stale value.
            clear()
            outcome = .external
        } else if outcome == .unavailable {outcome = .idle}
    }
    private func persist(_ marker:ReversibleToggle)->Bool {
        guard marker.valid(option),let data=try? JSONEncoder().encode(marker),data.count<=256,let store else {return false}
        let previous=store.data(forKey:option.key)
        store.set(data,forKey:option.key)
        guard store.synchronize(),store.data(forKey:option.key)==data else {
            store.set(previous,forKey:option.key);return false
        }
        undo=marker
        return true
    }
    func adjust(from:State,to:State,term requested:AdjustmentTerm?=nil,now:Double=ProcessInfo.processInfo.systemUptime) {
        let term=requested ?? (option == .tracking ? .medium:.keep)
        guard undo==nil,option.allowed(from,to),current==from,now.isFinite,now>=0,now<1e12,term.allowed(option) else {return}
        guard read()==from else {refresh();outcome = .external;return}
        let marker=ReversibleToggle(before:from,after:to,term:term)
        guard persist(marker) else {outcome = .failed;return}
        let sent=write(from,to)
        let actual=read()
        current=actual
        guard sent,actual==to else {
            // A driver can apply a write even when it fails to acknowledge it. Never lose
            // the timer that would restore a temporary choice in that case.
            if actual == .denied || actual == to {setDeadline(term,now:now)}
            else {clear()}
            outcome = .failed
            return
        }
        setDeadline(term,now:now)
        outcome = .changed
    }
    private func setDeadline(_ term:AdjustmentTerm,now:Double) {
        lastProbe=now
        session=term == .session
        until=term.seconds.map {now+Double($0)} ?? 0
    }
    func acceptTrial(_ term:AdjustmentTerm,now:Double=ProcessInfo.processInfo.systemUptime) {
        guard trial,outcome == .changed,term.allowed(option),term != .trial,var plan=undo,
              now.isFinite,now>=lastProbe,now<1e12 else {return}
        guard now<until else {restore();return}
        refresh()
        guard canRestore else {return}
        plan.term=term
        guard persist(plan) else {outcome = .failed;return}
        setDeadline(term,now:now)
        outcome = .changed
    }
    func restore() {
        until=0;session=false
        guard let marker=undo,marker.valid(option) else {return}
        let prior=read()
        current=prior
        guard prior != .denied else {outcome = .unavailable;return}
        guard prior==marker.after else {clear();outcome = .external;return}
        let worked=write(marker.after,marker.before)
        let actual=read()
        current=actual
        if actual==marker.before {clear();outcome = .restored}
        else {
            if actual != .denied && actual != marker.after {clear()}
            outcome = worked ? .external:.failed
        }
    }
    private func clear() {
        until=0;session=false;undo=nil
        store?.removeObject(forKey:option.key)
    }
    func tick(_ now:Double) {
        guard active else {return}
        if !now.isFinite || now<lastProbe || (until>0 && now>=until) {restore();return}
        if now>=lastProbe+3 {lastProbe=now;refresh()}
    }
    func stop() {if active {restore()}}
}
