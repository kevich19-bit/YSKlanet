import Foundation
import CoreGraphics

enum Theme: String, CaseIterable, Codable {
    case onyx, titanium, jade, pearl
    case newyear, christmas, aurora, sakura
    case plasma, eclipse, tide, dune
    case mist, contour, rosette, facets

    static func seasonal(month: Int, day: Int) -> Theme {
        switch (month, day) {
        case (12, 20...25), (1, 6...7): return .christmas
        case (12, 26...31), (1, 1...5), (1, 8...10): return .newyear
        case (3...5, _): return .sakura
        default: return .aurora
        }
    }

    var next: Theme { moving(1) }
    func moving(_ step: Int) -> Theme { shifted(step) }
    var family: CollectionKind {
        switch self {
        case .onyx, .titanium, .jade, .pearl: .atelier
        case .newyear, .christmas, .aurora, .sakura: .season
        case .plasma, .eclipse, .tide, .dune: .kinetic
        case .mist, .contour, .rosette, .facets: .studio
        }
    }
    var live: Bool { family == .kinetic }
    var custom: Bool { family == .studio }
    var needsImage: Bool { !live && !custom }
}

enum Language: String, Codable, CaseIterable { case ru, en }
enum Position: String, Codable, CaseIterable { case automatic, notch, floating, right }
enum Scale: String, Codable, CaseIterable {
    case small, medium, large
    var width: Double {
        switch self { case .small: 366; case .medium: 414; case .large: 474 }
    }
}
enum Pointer: String, Codable, CaseIterable {
    case off, comet, sparkles, ring, silk, frost, prism, orbit, laser, bubbles
    case braid, nib, signal, satellites, ember
}
enum ScreenChoice: String, Codable, CaseIterable { case primary, builtIn, external }
enum Widget: String, CaseIterable, Codable { case charge, cpu, memory, logo, eyes }

struct Preferences: Codable, Equatable {
    var language: Language = .ru
    var selected: Theme = .onyx
    var calendar = false
    var desktop = false
    var weather = false
    var density = 0.55
    var island = true
    var position = Position.automatic
    var scale = Scale.medium
    var screen = ScreenChoice.primary
    var hover = true
    var hoverDelay = 0.28
    var pointer = Pointer.off
    var intensity = 0.65
    var flyout = true
    var reduceMotion = false
    var conserveEnergy = true
    var focusMinutes = 25
    var chime = false
    var metrics = true
    var showWindow = true
    var compactWidget: Widget? = nil
    private var otherAppsScroll: Bool?
    private var wheelSlots: [OrbitAction]?
    var orbitActions: [OrbitAction] {
        get { if let wheelSlots, wheelSlots.count == 8 { return wheelSlots }; return OrbitAction.defaults }
        set { wheelSlots = newValue.count == 8 && newValue != OrbitAction.defaults ? newValue : nil }
    }
    private var hiddenProject: Bool?
    var externalScroll: Bool {
        get { otherAppsScroll == true }
        set { otherAppsScroll = newValue ? true : nil }
    }
    var hideIslandContent: Bool {
        get { hiddenProject == true }
        set { hiddenProject = newValue ? true : nil }
    }
    private var fixedGlobe: Bool?
    var globeFollows: Bool {
        get { fixedGlobe != true }
        set { fixedGlobe = newValue ? nil : true }
    }
    private var quietTimer: Bool?
    private var fullScreenEffects: Bool?
    var silenceMotion: Bool {
        get { quietTimer == true }
        set { quietTimer = newValue ? true : nil }
    }
    var acrossFullScreen: Bool {
        get { fullScreenEffects == true }
        set { fullScreenEffects = newValue ? true : nil }
    }

    // Optional storage allows a 1.0 preference blob to decode unchanged.
    private var studioOptions: DesignOptions? = nil
    private var mappings: GestureConfig? = nil
    var design: DesignOptions {
        get { studioOptions ?? DesignOptions() }
        set { studioOptions = newValue == DesignOptions() ? nil : newValue }
    }
    var gestures: GestureConfig {
        get { mappings ?? GestureConfig() }
        set { mappings = newValue == GestureConfig() ? nil : newValue }
    }
    var schedule: Schedule {
        get { calendar ? .season : design.schedule }
        set {
            calendar = newValue == .season
            design.schedule = newValue == .season ? .fixed : newValue
        }
    }

    var needsPointer: Bool {
        pointer != .off || design.halo != .off || design.clickPulse || design.spotlight || design.shake
    }

    var followsGaze: Bool {
        (island && compactWidget == .eyes) || (desktop && design.parallax)
    }
    var samplesPosition: Bool {
        needsPointer || followsGaze || (weather && design.wind == .cursor) || design.perimeter.usesCursor
    }

    mutating func select(_ newTheme: Theme) {
        schedule = .fixed
        selected = newTheme
    }

    func resolved(on date: Date) -> Theme {
        let c = Calendar(identifier: .gregorian)
        switch schedule {
        case .fixed: return selected
        case .season: return .seasonal(month: c.component(.month, from: date), day: c.component(.day, from: date))
        case .daylight:
            let hour = c.component(.hour, from: date)
            return design.isDay(hour: hour) ? design.dayTheme : design.nightTheme
        case .hourly:
            return Theme.allCases[c.component(.hour, from: date) % Theme.allCases.count]
        }
    }

    mutating func sanitize() {
        density = density.isFinite ? min(1, max(0.1, density)) : 0.55
        intensity = intensity.isFinite ? min(1, max(0.1, intensity)) : 0.65
        hoverDelay = hoverDelay.isFinite ? min(1, max(0.1, hoverDelay)) : 0.28
        focusMinutes = min(180, max(1, focusMinutes))
        design.sanitize()
        gestures.sanitize()
    }

    static func decode(_ data: Data?) -> Preferences? {
        guard let data, data.count <= 4096,
              var prefs = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        prefs.sanitize()
        return prefs
    }
}

// ContinuousClock includes sleep and is independent of changes to the wall clock.
struct ClockSource {
    private let origin = ContinuousClock.now
    var now: Double {
        let span = origin.duration(to: .now).components
        return Double(span.seconds) + Double(span.attoseconds) / 1e18
    }
}

struct SessionTimer: Equatable {
    enum Phase { case ready, running, paused, finished }
    enum Mode: CaseIterable { case countdown, stopwatch }
    private(set) var phase: Phase = .ready
    private(set) var mode: Mode = .countdown
    private(set) var length = 1500
    private var started = 0.0
    private var carried = 0.0

    mutating func reset(minutes: Int, mode: Mode = .countdown) {
        self.mode = mode
        phase = .ready
        started = 0
        carried = 0
        length = max(1, min(180, minutes)) * 60
    }

    func elapsed(_ now: Double) -> Double {
        let interval = phase == .running ? max(0, now - started) : 0
        return min(carried + interval, 359_999)
    }

    func progress(_ now: Double) -> Double {
        let spent = elapsed(now)
        return mode == .countdown ? min(1, spent / Double(length)) : spent.truncatingRemainder(dividingBy: 60) / 60
    }

    func seconds(_ now: Double) -> Int {
        let passed = Int(elapsed(now))
        return mode == .countdown ? max(0, length - passed) : passed
    }

    mutating func toggle(_ now: Double) {
        if phase == .running {
            if tick(now) { return }
            carried = elapsed(now)
            phase = .paused
        } else {
            if phase == .finished { carried = 0 }
            phase = .running
            started = now
        }
    }

    @discardableResult
    mutating func tick(_ now: Double) -> Bool {
        guard phase == .running else { return false }
        let limit = mode == .countdown ? Double(length) : 359_999
        guard elapsed(now) >= limit else { return false }
        carried = limit
        phase = .finished
        return true
    }

    // Only the elapsed duration travels across launches. Never persist a
    // monotonic or wall-clock timestamp, project name, or an active assertion.
    struct Checkpoint:Codable,Equatable {
        let version:Int
        let stopwatch:Bool
        let minutes:Int
        let spent:Double
    }
    func checkpoint(at time:Double)->Data? {
        guard time.isFinite,phase == .running || phase == .paused else {return nil}
        let spent=elapsed(time)
        guard spent.isFinite,spent>=0,spent<(mode == .countdown ? Double(length):359_999) else {return nil}
        let record=Checkpoint(version:1,stopwatch:mode == .stopwatch,minutes:length/60,spent:spent)
        return try? JSONEncoder().encode(record)
    }
    @discardableResult
    mutating func recover(_ data:Data?,minutes:Int)->Bool {
        guard let data,data.count<=256,let saved=try? JSONDecoder().decode(Checkpoint.self,from:data),
              saved.version==1,(1...180).contains(saved.minutes),minutes==saved.minutes,
              saved.spent.isFinite,saved.spent>=0,saved.spent<(saved.stopwatch ? 359_999:Double(saved.minutes*60))
        else {return false}
        reset(minutes:saved.minutes,mode:saved.stopwatch ? .stopwatch:.countdown)
        phase = .paused
        carried=saved.spent
        return true
    }

    static func format(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return String(format: "%02d:%02d:%02d", s/3600, s/60%60, s%60) }
        return String(format: "%02d:%02d", s/60, s%60)
    }
}

struct DisplayGeometry {
    var bounds: CGRect
    var safeTop: Double
    var menuHeight: Double
    var cameraGap: Double
    var cameraX: Double?

    func layout(position: Position, scale: Scale, expanded: Bool, companion: Bool) -> IslandLayout {
        let floating = position == .floating || position == .right || safeTop <= 0 ||
            (position == .automatic && companion)
        let right = position == .right || (position == .automatic && companion)
        let header = floating ? 34.0 : max(34, safeTop + 3)
        let gap = max(0, min(cameraGap, bounds.width - 168))
        let closedWidth = floating ? 222.0 : max(270, gap + 158)
        let openWidth = max(closedWidth, scale.width)
        let width = min(bounds.width - 12, expanded ? openWidth : closedWidth)
        let height = header + (expanded ? 174 : 0)
        let center = floating ? bounds.midX : (cameraX ?? bounds.midX)
        let x = right ? bounds.maxX - width - 18 : center - width / 2
        let y = bounds.maxY - height - (floating ? max(menuHeight, safeTop, 24) + 9 : 0)
        let left = max(bounds.minX + 6, min(bounds.maxX - width - 6, x))
        return IslandLayout(frame: CGRect(x: left.rounded(), y: y.rounded(), width: width, height: height),
                            header: header, floating: floating)
    }
}

struct IslandLayout: Equatable {
    var frame: CGRect
    var header: CGFloat
    var floating: Bool
}

struct ProcessorTicks: Equatable {
    var user, system, idle, nice: UInt32
    func percent(since older: Self) -> Double? {
        let used = Double(user &- older.user) + Double(system &- older.system) + Double(nice &- older.nice)
        let total = used + Double(idle &- older.idle)
        return total > 0 ? 100 * used / total : nil
    }
}


// A try-on never saves the temporary overlays to preferences, even on early quit.
struct TryOn {
    var original: Preferences
    var deadline: Double

    private var edges:PerimeterOptions?
    init(prefs: Preferences, now: Double, edges:PerimeterOptions?=nil) {
        self.edges=edges
        original = prefs
        deadline = now + 20
    }

    var proposed: Preferences {
        var next = original
        if var edges {edges.enabled=true;next.design.perimeter=edges;return next}
        next.desktop = true
        next.weather = true
        if next.pointer == .off { next.pointer = .sparkles }
        return next
    }

    func restored(_ current: Preferences) -> Preferences {
        var next = current
        if edges != nil {next.design.perimeter=original.design.perimeter;return next}
        next.desktop = original.desktop
        next.weather = original.weather
        next.pointer = original.pointer
        return next
    }

    func remaining(at now: Double) -> Int { Int(max(0, min(20, deadline - now)).rounded(.up)) }
}

struct MonthGrid {
    let start: Date
    let dayNumbers: [Int]
    let today: Int?
    let month: Int
    let year: Int

    init(today now: Date, offset: Int, zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = calendar.date(byAdding: .month, value: min(120, max(-120, offset)), to: now) ?? now
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? date
        start = first
        year = calendar.component(.year, from: first)
        month = calendar.component(.month, from: first)
        today = calendar.isDate(now, equalTo: first, toGranularity: .month) ? calendar.component(.day, from: now) : nil
        let before = (calendar.component(.weekday, from: first) + 5) % 7
        let end = calendar.range(of: .day, in: .month, for: first)?.count ?? 31
        dayNumbers = (0..<42).map {
            let value = $0 - before + 1
            return value > 0 && value <= end ? value : 0
        }
    }
}
