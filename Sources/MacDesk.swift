import SwiftUI
import AppKit
import Observation

enum MacPane:String,CaseIterable,Identifiable,Sendable {
    case catalog, input, cleaner, apps, brew, mirror, display, feed
    var id:String {rawValue}
    var icon:String {
        switch self {
        case .catalog:"square.grid.2x2"
        case .input:"keyboard"
        case .cleaner:"sparkles"
        case .apps:"app.badge"
        case .brew:"shippingbox"
        case .mirror:"video"
        case .display:"display"
        case .feed:"bell"
        }
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .catalog:ru ? "Каталог":"Browse"
        case .input:ru ? "Ввод":"Input"
        case .cleaner:ru ? "Уборка":"Cleanup"
        case .apps:ru ? "Программы":"Apps"
        case .brew:"Brew"
        case .mirror:ru ? "Камера":"Camera"
        case .display:ru ? "Экран":"Display"
        case .feed:ru ? "События":"Activity"
        }
    }
    var keywords:String {
        switch self {
        case .catalog:"модули избранное разрешения функции каталог панель access controls permissions favorites modules"
        case .input:"очистка клавиатуры очистить клавиши трекпад модификатор средняя кнопка дребезг Hyper keyboard debounce cleaning key middle tap"
        case .cleaner:"чистка файлы дубликаты мусор копии размер корзина large files cleanup finder duplicate space trash"
        case .apps:"образ диск установить удалить обновить версия программы подпись перенос disk dmg installer update applications uninstall"
        case .brew:"пакет версия формула cask brew cellar homebrew installed packages менеджер"
        case .mirror:"видео зеркало веб камера предпросмотр вызвать mirror camera preview webcam"
        case .display:"яркость XDR HDR экран мониторы дисплей яркость EDR test display brightness"
        case .feed:"копировать уведомления события история событие островок copy notifications activity feed history"
        }
    }
}

enum StudioSkin:String,CaseIterable,Identifiable,Codable,Sendable {
    case planet,graphite,factory
    var id:String {rawValue}
    func name(_ ru:Bool)->String {
        switch self {
        case .planet: "YSKlanet"
        case .graphite:ru ? "Графит":"Graphite"
        case .factory:"Factory"
        }
    }
    private var swatches:[Int] {
        switch self {
        case .planet:[0x08111D,0x101B29,0x162639,0xF7A269,0xACBDD1,0x162C46]
        case .graphite:[0x161719,0x1C1D1F,0x292A2E,0x76B5FF,0xB9BFC8,0x222326]
        case .factory:[0x0C0D0B,0x131411,0x191B17,0xD5FF3F,0xB8BDB0,0x1A1D16]
        }
    }
    var rail: Color { Color(hex:swatches[0]) }
    var background: Color { Color(hex:swatches[1]) }
    var surface: Color { Color(hex:swatches[2]) }
    var accent: Color { Color(hex:swatches[3]) }
    var muted: Color { Color(hex:swatches[4]) }
    var highlight: Color { Color(hex:swatches[5]) }
    var ink:Color {Color(hex:0x0B1018)}
    var contrastSwatches:[Int] {swatches}
}
private struct StudioSkinKey:EnvironmentKey {static let defaultValue=StudioSkin.planet}
extension EnvironmentValues {
    var studioSkin:StudioSkin {
        get {self[StudioSkinKey.self]}
        set {self[StudioSkinKey.self]=newValue}
    }
}

struct MacChoices:Codable,Equatable,Sendable {
    var skin=StudioSkin.planet
    var threeTap=false
    var debounce=0
    var compact=true
    var pinned=["projects","media","watch","timer","audio","mirror"]
    var tab="overview"
    var personalFeed=true
    var cleanSeconds=30
    var localPreview=true
    var readouts:[String]?
    var hiddenActivities:[String]?
    var showTaskRequests:Bool?
    var globeScroll:Bool?
    var earlyThermalPause:Bool?
    var bounceZone:String?
    var bounceKeys:[UInt16]?
    var selectedKeys:[UInt16] {bounceKeys ?? []}
    mutating func toggleKey(_ code:UInt16) {
        guard KeyboardPositions.allowed.contains(code) else {return}
        var keys=selectedKeys
        if let n=keys.firstIndex(of:code) {keys.remove(at:n)}
        else if keys.count<KeyboardPositions.maximum {keys.append(code)}
        bounceKeys=keys.isEmpty ? nil:keys.sorted()
    }
    var cleanAll:Bool?
    var cleanQuiet:Bool?
    var group:BounceGroup {
        get {BounceGroup(rawValue:bounceZone ?? "") ?? .printable}
        set {bounceZone=newValue.rawValue}
    }
    static let key="YSKlanet.controls.v5"
    static func decode(_ data:Data?)->Self {
        guard let data,data.count<=8192,var value=try? JSONDecoder().decode(Self.self,from:data) else {return Self()}
        if let key=value.bounceZone,BounceGroup(rawValue:key)==nil {value.bounceZone=nil}
        if let list=value.bounceKeys {
            let keys=KeyboardPositions.checked(list)
            value.bounceKeys=keys.isEmpty ? nil:keys
        }
        if ![0,25,40,55,70].contains(value.debounce) {value.debounce=0}
        if ![15,30,45,60].contains(value.cleanSeconds) {value.cleanSeconds=30}
        var seen=Set<String>()
        value.pinned=Array(value.pinned.filter{ $0.utf8.count<=32 && StationLink(rawValue:$0) != nil && seen.insert($0).inserted }.prefix(8))
        if let hidden=value.hiddenActivities {
            let set=Set(hidden.compactMap(ActivitySource.init(rawValue:)))
            value.hiddenActivities = set.isEmpty || set.count>=ActivitySource.allCases.count ? nil:set.map(\.rawValue).sorted()
        }
        if let values=value.readouts {value.readouts=StatusReadout.select(values).map(\.rawValue)}
        if QuickPage(rawValue:value.tab)==nil {value.tab="overview"}
        return value
    }
}

@Observable @MainActor
final class MacDesk {
    var page=MacPane.catalog {
        didSet { if page != .mirror { mirror.stop() } }
    }
    @ObservationIgnored private let defaults:UserDefaults?
    var choices:MacChoices {
        didSet {
            if oldValue != choices,let data=try? JSONEncoder().encode(choices) {defaults?.set(data,forKey:MacChoices.key)}
            if !choices.personalFeed {feed.clear()}
        }
    }
    @ObservationIgnored weak var projects:ProjectStore?
    var quickVisible=false
    var search=""
    let mirror=MirrorSession()
    let cleaning=CleanSession()
    let cleanup=CleanupDesk()
    let software=SoftwareDesk()
    let updates=UpdateSession()
    let brew=BrewDesk()
    let hotkeys=HyperLinks()
    var rejectedRepeats=0
    var sideTap=OptionShortcut.none
    var sideKey=SideKey.option
    var sideFavorites=false
    let feed=PulseFeed()
    var skin:StudioSkin {choices.skin}
    init(defaults:UserDefaults?) {
        self.defaults=defaults
        choices=MacChoices.decode(defaults?.data(forKey:MacChoices.key))
    }
    func tick(_ model:EdgeModel) {
        let now=ProcessInfo.processInfo.systemUptime
        if !model.running {mirror.stop();cleaning.stop()}
        if mirror.active && (page != .mirror || !model.settingsVisible || model.page != .mac) {mirror.stop()}
        mirror.tick(now)
        feed.expire(now)
    }
    func suspend() {
        mirror.stop();cleaning.stop();hotkeys.disable();sideTap = .none;sideKey = .option;sideFavorites=false;rejectedRepeats=0;feed.clear();cleanup.reset();software.reset();updates.reset();brew.reset()
    }
    var writing:Bool {cleanup.outstanding || software.writing}
    func restoreDefaults() {
        suspend()
        choices=MacChoices()
        search=""
        page = .catalog
    }
    func stop() {suspend()}
}

extension EdgeModel {
    var skin:StudioSkin {workProfile?.skin ?? mac.skin}
    func openMac(_ pane:MacPane) {
        guard canUsePersonalUI,deskSheet==nil else {return}
        if !pinned {setExpanded(false)}
        page = .mac
        mac.page=pane
        onOpen?()
    }
}
