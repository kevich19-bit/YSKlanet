import AppKit
import Observation
import SwiftUI

struct WorkRule:Codable,Equatable,Identifiable,Sendable {
    let app:MacTool
    var theme:Theme
    var skin:StudioSkin
    var quiet:Bool
    var id:MacTool {app}
    static func suggested(_ app:MacTool)->Self {
        switch app {
        case .figma,.freeform,.photos:Self(app:app,theme:.tide,skin:.planet,quiet:true)
        case .notes,.textedit,.mail,.safari:Self(app:app,theme:.onyx,skin:.planet,quiet:true)
        case .shortcuts,.monitor,.chatgpt:Self(app:app,theme:.jade,skin:.factory,quiet:true)
        default:Self(app:app,theme:.titanium,skin:.graphite,quiet:true)
        }
    }

    /// The OS activation is a wakeup, never a source of paths for launching apps.
    func matches(_ path:String)->Bool {
        if MacTool.editors.contains(app) {return app.editorPaths.contains(path)}
        if app == .safari {
            return path==app.path || path==URL(fileURLWithPath:app.path).resolvingSymlinksInPath().path
        }
        return app.path==path
    }
}

struct RuleTable:Codable,Equatable,Sendable {
    var enabled=false
    var items:[WorkRule]=[]
    static func decode(_ data:Data?)->Self {
        guard let data,data.count<=8192,let table=try? JSONDecoder().decode(Self.self,from:data),
              table.items.count<=MacTool.allCases.count,Set(table.items.map(\.app)).count==table.items.count,
              !table.enabled || !table.items.isEmpty else {return Self()}
        return table
    }
    func match(_ path:String)->WorkRule? {
        guard enabled,!path.isEmpty else {return nil}
        return items.first{$0.matches(path)}
    }
}

/// Validating large editor bundles can outlive a focus change. A serial actor
/// bounds these checks to one at a time and skips requests already cancelled.
private actor ProfileValidation {
    func check(_ app:MacTool,path:String)->ApplicationTarget? {
        guard !Task.isCancelled else {return nil}
        if MacTool.editors.contains(app) {return app.verifiedEditor(path:path)}
        return app.verifiedApplication()
    }
}

/// No polling, process list, window titles, document names or usage history.
/// Observation is registered only during an enabled, active Mac session.
@Observable @MainActor
final class WorkProfiles:NSObject {
    static let key="YSKlanet.profiles.v7"
    @ObservationIgnored private let defaults:UserDefaults?
    @ObservationIgnored var changed:(()->Void)?
    @ObservationIgnored private let validation=ProfileValidation()
    @ObservationIgnored private var ready=false
    @ObservationIgnored private var pending:Task<Void,Never>?
    @ObservationIgnored private var generation=UUID()
    private(set) var listening=false
    private(set) var table:RuleTable
    private(set) var active:WorkRule?
    init(defaults:UserDefaults?) {
        self.defaults=defaults
        self.table=RuleTable.decode(defaults?.data(forKey:Self.key))
        super.init()
    }
    func enable(_ value:Bool) {
        guard table.enabled != value,!value || !table.items.isEmpty else {return}
        table.enabled=value;save()
    }
    func put(_ rule:WorkRule) {
        if let i=table.items.firstIndex(where:{$0.app==rule.app}) {table.items[i]=rule}
        else {table.items.append(rule)}
        save()
    }
    func remove(_ app:MacTool) {
        table.items.removeAll{$0.app==app}
        if table.items.isEmpty {table.enabled=false}
        save()
    }
    func clear() {
        table=RuleTable()
        defaults?.removeObject(forKey:Self.key)
        observe()
    }
    private func save() {
        if let data=try? JSONEncoder().encode(table) {defaults?.set(data,forKey:Self.key)}
        observe()
    }
    func setReady(_ value:Bool) {
        guard value != ready else {return}
        ready=value;observe()
    }
    private func observe() {
        let needed=table.enabled && ready && !table.items.isEmpty
        let workspace=NSWorkspace.shared.notificationCenter
        if needed && !listening {
            workspace.addObserver(self,selector:#selector(activated),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        } else if !needed && listening {
            workspace.removeObserver(self,name:NSWorkspace.didActivateApplicationNotification,object:nil)
        }
        listening=needed
        update()
    }
    @objc private nonisolated func activated(_ event:Notification) {
        Task { @MainActor [weak self] in self?.update() }
    }
    func clearCurrent() {
        pending?.cancel();pending=nil
        generation=UUID()
        apply(nil)
    }
    private func apply(_ value:WorkRule?) {
        guard active != value else {return}
        active=value
        changed?()
    }
    private func update() {
        clearCurrent()
        guard listening,let app=NSWorkspace.shared.frontmostApplication,!app.isTerminated,
              let path=app.bundleURL?.path,let rule=table.match(path) else {return}
        let request=generation
        pending=Task { @MainActor [weak self] in
            try? await Task.sleep(for:.milliseconds(160))
            guard !Task.isCancelled,!app.isTerminated,NSWorkspace.shared.frontmostApplication==app else {return}
            let verified=await self?.validation.check(rule.app,path:path)
            guard let self,!Task.isCancelled,self.listening,request==self.generation,let verified,verified.valid,
                  NSWorkspace.shared.frontmostApplication==app,!app.isTerminated,app.bundleURL?.path==path,
                  self.table.match(path)==rule else {return}
            self.apply(rule)
        }
    }
    #if EDGE_TESTS
    func simulate(_ path:String) {apply(table.match(path))}
    #endif
}

extension EdgeModel {
    var workProfile:WorkRule? {
        guard canUsePersonalUI,!paused,tryOn==nil,!mac.cleaning.active else {return nil}
        return profiles.active
    }
    func showProfiles() {
        guard deskSheet==nil,canUsePersonalUI else {return}
        page = .scenes
        onOpen?()
        deskSheet = .profiles
    }
}

struct ProfileDesk:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var rule=WorkRule.suggested(.finalCut)
    private var profiles:WorkProfiles {model.profiles}
    private var skin:StudioSkin {model.skin}
    private var rules:[WorkRule] {profiles.table.items}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var configured:Bool {rules.contains(where:{$0.app==rule.app})}
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:16) {
                Text(l("Автопрофили","App profiles")).font(.planet(22,725))
                Spacer()
                Toggle(l("Автоматически","Automatic"),isOn:Binding(
                    get:{profiles.table.enabled},set:{profiles.enable($0)})).toggleStyle(.switch).disabled(rules.isEmpty)
                FlatIcon(symbol:"xmark",label:l("Закрыть","Close")){dismiss()}.keyboardShortcut(.cancelAction)
            }.padding(.horizontal,22).frame(height:62)
            Divider()
            HStack(spacing:0) {
                ScrollView {
                    VStack(alignment:.leading,spacing:2) {
                        heading(l("Редакторы","Editors"))
                        ForEach(MacTool.editors,id:\.self){row($0)}
                        heading(l("Программы","Apps"))
                        ForEach(MacTool.allCases.filter{!MacTool.editors.contains($0)},id:\.self){row($0)}
                    }.padding(.horizontal,12)
                }.frame(width:210).background(skin.rail)
                Divider()
                editor
            }
            Divider()
            Text(l("Профиль действует, пока выбранная программа на переднем плане. История приложений не записывается. Постоянные настройки и доступы не меняются.",
                   "A profile lasts while its app is in front. App history is never recorded. Saved preferences and permissions stay unchanged."))
                .font(.planet(12.5)).foregroundStyle(skin.muted).padding(.horizontal,22).frame(height:64)
        }.frame(width:680,height:496).background(skin.background)
            .onAppear {if let first=rules.first {rule=first}}
    }
    private func heading(_ value:String)->some View {
        Text(value).font(.planet(12,650)).foregroundStyle(skin.muted).padding(.top,13).padding(.bottom,5).padding(.leading,8)
    }
    private func row(_ app:MacTool)->some View {
        let saved=rules.first(where:{$0.app==app})
        let selected=rule.app==app
        return Button {
            rule=saved ?? WorkRule.suggested(app)
        } label:{
            HStack(spacing:7) {
                Image(systemName:app.symbol).frame(width:15)
                Text(model.toolName(app)).lineLimit(1).font(.planet(13,selected ? 650:500))
                Spacer(minLength:2)
                if saved != nil {Image(systemName:"checkmark").font(.caption).foregroundStyle(skin.accent)}
            }.padding(.horizontal,8).frame(height:31).foregroundStyle(selected ? .white:skin.muted)
                .background(selected ? Color.white.opacity(0.08):.clear).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityValue(saved==nil ? "":l("Сохранён","Saved"))
    }
    private var editor:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text(model.toolName(rule.app)).font(.planet(18,725)).lineLimit(1)
                Spacer(minLength:3)
                Text(rule.app.installed ? l("Программа найдена","App found"):l("Не установлено","Not installed"))
                    .font(.planet(12)).foregroundStyle(skin.muted)
            }
            HStack(spacing:0) {
                SceneArt(theme:rule.theme,design:model.prefs.design,motion:false)
                    .frame(width:130,height:76).clipped().accessibilityHidden(true)
                VStack(alignment:.leading,spacing:5) {
                    Text(rule.skin.name(model.ru)).foregroundStyle(rule.skin.accent).font(.planet(14.5,675))
                    Text(model.name(rule.theme)).font(.planet(12.5)).foregroundStyle(rule.skin.muted)
                }.padding(.horizontal,16).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:76).background(rule.skin.background)
            Picker(l("Палитра","Palette"),selection:$rule.skin){
                ForEach(StudioSkin.allCases){skin in Text(skin.name(model.ru)).tag(skin)}
            }.pickerStyle(.segmented)
            Picker(l("Тема рабочего стола","Desktop theme"),selection:$rule.theme){
                ForEach(Theme.allCases,id:\.self){theme in Text(model.name(theme)).tag(theme)}
            }.pickerStyle(.menu)
            Toggle(l("Приостановить анимацию и эффекты","Pause motion and effects"),isOn:$rule.quiet)
                .toggleStyle(.checkbox)
            Text(profiles.table.enabled ?
                 l("Тема видна при включённом фоне. Проверка подписи идёт на Mac.","Theme requires the desktop layer. Signature checks run locally."):
                 l("Сохраните профиль и включите «Автоматически» вверху.","Save a profile, then turn on Automatic above."))
                .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:1)
            HStack {
                if configured {Button(l("Удалить","Remove")){
                    profiles.remove(rule.app);rule=WorkRule.suggested(rule.app)
                }.buttonStyle(EdgeButton())}
                Spacer()
                let saved=rules.contains(rule)
                Button(saved ? l("Сохранено","Saved"):l("Сохранить профиль","Save profile")){profiles.put(rule)}
                    .buttonStyle(EdgeButton(tint:saved ? nil:skin.accent)).disabled(saved)
            }
        }.padding(21).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
