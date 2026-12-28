import Foundation
import CoreGraphics

extension CaseIterable where Self: Equatable, AllCases == [Self] {
    func shifted(_ step: Int) -> Self {
        let options = Self.allCases
        let n = options.count
        guard let i = options.firstIndex(of: self), n > 0 else { return self }
        return options[(i + step % n + n) % n]
    }
}

enum CollectionKind: String, CaseIterable {
    case atelier, season, kinetic, studio
    var items: [Theme] { Theme.allCases.filter { $0.family == self } }
}

enum Schedule: String, CaseIterable, Codable { case fixed, season, daylight, hourly }
enum SceneTransition: String, CaseIterable, Codable { case dissolve, slide, reveal, iris, instant }
enum Finish: String, CaseIterable, Codable { case original, noir, warm, cool }
enum Accent: String, CaseIterable, Codable {
    case theme, silver, gold, teal, aqua, blue, iris, rose, coral, lime
    var rgb: Int? {
        switch self {
        case .theme: nil
        case .silver: 0xd4e1f3
        case .gold: 0xf0c483
        case .teal: 0x69edc4
        case .aqua: 0x76dcf5
        case .blue: 0x83aaff
        case .iris: 0xc3a3ff
        case .rose: 0xffafd5
        case .coral: 0xff9983
        case .lime: 0xc2ec77
        }
    }
}

enum ParticleKind: String, CaseIterable, Codable {
    case automatic, snow, glow, leaves, stars, rain, bubbles, ribbons, meteors, dust, hearts
    func actual(_ theme: Theme) -> Self {
        guard self == .automatic else { return self }
        switch theme {
        case .newyear: return .snow
        case .christmas, .onyx: return .glow
        case .sakura: return .leaves
        case .aurora, .eclipse: return .stars
        case .plasma: return .meteors
        case .tide, .jade: return .bubbles
        case .dune, .titanium, .pearl, .contour: return .dust
        case .mist: return .stars
        case .rosette: return .hearts
        case .facets: return .ribbons
        }
    }
}

enum Wind: String, CaseIterable, Codable {
    case down, up, right, left, out, cursor
    // Coordinates use a bottom-left origin, like the unflipped ParticleField.
    func vector(size: CGSize, drift: Double) -> Emission {
        let w = max(size.width, 1), h = max(size.height, 1)
        let margin = 12.0
        let a = drift.limited(-1...1, fallback: 0) * 0.62
        let horizontal = self == .left || self == .right
        let distance = horizontal ? w : h
        let span = (horizontal ? h : w) + distance * (0.25 + abs(tan(a)))
        switch self {
        case .down:
            return Emission(source: .init(x: w/2, y: h + margin), angle: -.pi/2 + a, distance: h, span: span, vertical: false)
        case .up:
            return Emission(source: .init(x: w/2, y: -margin), angle: .pi/2 - a, distance: h, span: span, vertical: false)
        case .right:
            return Emission(source: .init(x: -margin, y: h/2), angle: a, distance: w, span: span, vertical: true)
        case .left:
            return Emission(source: .init(x: w + margin, y: h/2), angle: .pi - a, distance: w, span: span, vertical: true)
        case .out, .cursor:
            return Emission(source: .init(x: w/2, y: h/2), angle: a, distance: hypot(w,h) / 2, span: 0, vertical: false)
        }
    }
}

struct Emission {
    let source: CGPoint
    let angle: Double
    let distance: Double
    let span: Double
    let vertical: Bool
}

enum Halo: String, CaseIterable, Codable { case off, ring, glow, crosshair, focus, satellite }
enum Skin: String, CaseIterable, Codable { case black, graphite, accent, glass, contour }
enum IslandMotion: String, CaseIterable, Codable { case smooth, spring, quick, none }
enum PanelShape: String, CaseIterable, Codable { case soft, sharp, pill }
enum ParticlePlane: String, CaseIterable, Codable { case above, behind }
enum CursorFlight: String, CaseIterable, Codable { case classic, nova, ripple, confetti }

extension Double {
    func limited(_ range: ClosedRange<Double>, fallback: Double) -> Double {
        isFinite ? min(range.upperBound, max(range.lowerBound, self)) : fallback
    }
}

enum PaletteSet: String, Codable, CaseIterable {
    case deep, sunset, grove, cosmic, graphite, blush

    var custom: Palette {
        switch self {
        case .deep: Palette(first:0.51,second:0.63,third:0.77)
        case .sunset: Palette(first:0.10,second:0.98,third:0.79)
        case .grove: Palette(first:0.44,second:0.32,third:0.55,saturation:0.88)
        case .cosmic: Palette(first:0.81,second:0.55,third:0.68,saturation:0.94)
        case .graphite: Palette(first:0.60,second:0.56,third:0.63,saturation:0.1,light:0.75)
        case .blush: Palette(first:0.96,second:0.08,third:0.89,saturation:0.49)
        }
    }
}

struct Palette: Codable, Equatable {
    var first = 0.51
    var second = 0.63
    var third = 0.77
    var saturation = 0.74
    var light = 0.94
    var form = 0.50
    var angle = 0.08

    mutating func recolor(_ preset: PaletteSet) {
        let oldAngle = angle, oldForm = form
        self = preset.custom
        angle = oldAngle
        form = oldForm
    }

    mutating func shuffle() {
        first = Double.random(in:0...1)
        second = (first+Double.random(in:0.06...0.32)).truncatingRemainder(dividingBy:1)
        third = (second+Double.random(in:0.06...0.37)).truncatingRemainder(dividingBy:1)
    }

    mutating func sanitize() {
        let defaults = Palette()
        for key in [\Self.first, \.second, \.third, \.saturation, \.light, \.form, \.angle] {
            self[keyPath:key] = self[keyPath:key].limited(0...1, fallback:defaults[keyPath:key])
        }
        light = max(0.20, light)
    }
}

enum TurnEffect: String, CaseIterable, Codable {
    case off, orbit, comet, fold, ripples, prism, weave, reel, snowfall, sonar, eclipses
}
enum ClickShape:String,CaseIterable,Codable {case ring,brackets,petals,sonar,cross}
enum PointerSet: String,CaseIterable,Identifiable {
    case editorial,planet,cinema,frost,minimal
    var id:String {rawValue}
    func matches(_ source:Preferences)->Bool {
        var next=source
        apply(&next)
        return PointerSnapshot(next)==PointerSnapshot(source)
    }
    // Motion presets never enable global scroll sampling or click detection.
    func apply(_ prefs:inout Preferences) {
        var d=prefs.design
        d.spotlight=false
        d.adaptive=true
        d.shake=false
        switch self {
        case .editorial:
            prefs.pointer = .nib;d.turn = .reel;d.clickShape = .brackets;d.halo = .off
            d.trailLength=0.28;d.pointerSize=0.39;prefs.intensity=0.64
        case .planet:
            prefs.pointer = .braid;d.turn = .weave;d.clickShape = .sonar;d.halo = .satellite
            d.trailLength=0.48;d.pointerSize=0.49;prefs.intensity=0.64
        case .cinema:
            prefs.pointer = .signal;d.turn = .eclipses;d.clickShape = .cross;d.halo = .focus
            d.trailLength=0.45;d.pointerSize=0.45;prefs.intensity=0.56;d.shake=true
        case .frost:
            prefs.pointer = .frost;d.turn = .snowfall;d.clickShape = .petals;d.halo = .glow
            d.trailLength=0.51;d.pointerSize=0.56;prefs.intensity=0.58
        case .minimal:
            prefs.pointer = .off;d.turn = .sonar;d.clickShape = .ring;d.halo = .off
            d.trailLength=0.15;d.pointerSize=0.36;prefs.intensity=0.18
        }
        prefs.design=d
    }
}
struct PointerSnapshot: Equatable {
    let trail:Pointer
    let shape:ClickShape
    let effect:TurnEffect
    let halo:Halo
    let intensity:Double
    let follow:Bool
    let shake:Bool
    let size:Double
    let length:Double
    let light:Bool
    init(_ p:Preferences) {
        trail=p.pointer;shape=p.design.clickShape;effect=p.design.turn;halo=p.design.halo;intensity=p.intensity
        follow=p.design.adaptive;shake=p.design.shake;size=p.design.pointerSize;length=p.design.trailLength;light=p.design.spotlight
    }
    func restore(_ p:inout Preferences) {
        p.pointer=trail;p.intensity=intensity;p.design.adaptive=follow;p.design.shake=shake;p.design.pointerSize=size
        p.design.trailLength=length;p.design.spotlight=light;p.design.halo=halo;p.design.clickShape=shape;p.design.turn=effect
    }
}

struct DesignOptions: Codable, Equatable {
    private var pressed:ClickShape?
    var clickShape:ClickShape {
        get {pressed ?? .ring}
        set {pressed=newValue == .ring ? nil:newValue}
    }
    private var flip: TurnEffect?
    var turn: TurnEffect {
        get { flip ?? .orbit }
        set { flip = newValue == .orbit ? nil : newValue }
    }
    private var perimeterStyle:PerimeterOptions?
    var perimeter:PerimeterOptions {
        get {perimeterStyle ?? PerimeterOptions()}
        set {perimeterStyle = newValue == PerimeterOptions() ? nil:newValue}
    }
    var palette = Palette()
    var schedule: Schedule = .fixed
    var dayTheme: Theme = .pearl
    var nightTheme: Theme = .onyx
    var dayStart = 8
    var nightStart = 20
    var accent: Accent = .theme
    var finish: Finish = .original
    var dim = 0.0
    var transition: SceneTransition = .dissolve
    var transitionTime = 0.65
    var liveSpeed = 0.55
    var particle: ParticleKind = .automatic
    var plane: ParticlePlane = .above
    var wind: Wind = .down
    var drift = 0.08
    var size = 0.58
    var speed = 0.48
    var opacity = 0.80
    var colorParticles = false
    var halo: Halo = .off
    var radius = 0.5
    var pointerSize = 0.55
    var trailLength = 0.50
    var adaptive = true
    var shake = false
    var clickPulse = false
    var spotlight = false
    var spotSize = 0.54
    var shade = 0.48
    var flight: CursorFlight = .classic
    var skin: Skin = .graphite
    var islandMotion: IslandMotion = .smooth
    var shape: PanelShape = .soft
    var progressLine = true
    var parallax = false
    var depth = 0.48

    func isDay(hour: Int) -> Bool {
        if dayStart < nightStart { return hour >= dayStart && hour < nightStart }
        return hour >= dayStart || hour < nightStart
    }

    mutating func sanitize() {
        let defaults = DesignOptions()
        palette.sanitize()
        perimeter.sanitize()
        for key in [\Self.size, \.speed, \.opacity, \.pointerSize, \.trailLength, \.depth, \.liveSpeed, \.radius, \.spotSize] {
            self[keyPath: key] = self[keyPath: key].limited(0.1...1, fallback: defaults[keyPath: key])
        }
        shade = shade.limited(0.15...0.78, fallback: defaults.shade)
        dim = dim.limited(0...0.75, fallback: 0)
        drift = drift.limited(-1...1, fallback: 0)
        transitionTime = transitionTime.limited(0.15...1.6, fallback: 0.65)
        dayStart = min(23, max(0, dayStart))
        nightStart = min(23, max(0, nightStart))
        if dayStart == nightStart { nightStart = (dayStart + 12) % 24 }
    }
}

enum OrbitAction: String, Codable, CaseIterable {
    case focus, shelf, nextProject, memo, search, sample, previousProject, desk, style, pointer, gestures, monitor, clips, rose, newProject, tools, mix, media, outputs, switchApps, devices, player, files
    case transit, agenda, clipboard, nextTrack, transport, catalog, mirror, feed, batch, hideContent, cleaner, apps, display, brew
    static let defaults: [OrbitAction] = [.focus,.shelf,.nextProject,.memo,.search,.sample,.previousProject,.desk]
}

enum GestureKind: String, CaseIterable, Codable {
    case horizontal, vertical, pinch, rotate, doubleTap, secondary, middleButton, previousButton, nextButton
    static func mouse(_ number:Int)->Self? {
        switch number {case 2:.middleButton;case 3:.previousButton;case 4:.nextButton;default:nil}
    }
    var isButton:Bool { self == .secondary || self == .middleButton || self == .previousButton || self == .nextButton }
    var single:Bool {isButton || self == .doubleTap}
    var sign:Int {self == .previousButton ? -1:1}
}
enum GestureAction: String, CaseIterable, Codable {
    case pages, projects, shelf, memo, search, focus, wheel, sample, expand, scale, theme, accent, direction, density, trail, size, scene, stored, palette, angle, transition, toggleSnow, spotlight, particles, background, pin, pauseEffects, settings, tools, mix, media, outputs, switchApps, none
    case transit, agenda, clipboard, nextTrack, transport, catalog, mirror, feed, batch, hideContent
    var bidirectional: Bool {
        switch self {
        case .transit, .agenda, .clipboard, .transport, .catalog, .mirror, .feed, .batch, .hideContent: false
        case .search, .shelf, .memo, .focus, .sample, .wheel, .toggleSnow, .spotlight, .particles, .background, .pin, .pauseEffects, .settings, .tools, .mix, .media, .outputs, .switchApps, .none: false
        default: true
        }
    }
}

struct GestureConfig: Codable, Equatable {
    var enabled = true
    var horizontal: GestureAction = .pages
    var vertical: GestureAction = .expand
    var pinch: GestureAction = .scale
    var rotate: GestureAction = .theme
    var doubleTap: GestureAction = .pin
    var secondary: GestureAction = .wheel
    // Nil keeps pre-v4 preferences and scenes decodable.
    var middleButton: GestureAction?
    var previousButton: GestureAction?
    var nextButton: GestureAction?
    var sensitivity = 0.55
    var reverse = false
    var haptic = false

    mutating func sanitize() { sensitivity = sensitivity.limited(0.1...1, fallback: 0.55) }

    subscript(kind: GestureKind) -> GestureAction {
        get {
            switch kind {
            case .horizontal: horizontal
            case .vertical: vertical
            case .pinch: pinch
            case .rotate: rotate
            case .doubleTap: doubleTap
            case .secondary: secondary
            case .middleButton: middleButton ?? .tools
            case .previousButton: previousButton ?? .pages
            case .nextButton: nextButton ?? .pages
            }
        }
        set {
            switch kind {
            case .horizontal: horizontal = newValue
            case .vertical: vertical = newValue
            case .pinch: pinch = newValue
            case .rotate: rotate = newValue
            case .doubleTap: doubleTap = newValue
            case .secondary: secondary = newValue
            case .middleButton: middleButton = newValue
            case .previousButton: previousButton = newValue
            case .nextButton: nextButton = newValue
            }
        }
    }
}

struct GestureStep: Equatable {
    let kind: GestureKind
    let direction: Int
}

// Accumulate smooth trackpad deltas, lock the dominant axis and fire once per gesture.
struct GestureMeter {
    private var x = 0.0
    private var y = 0.0
    private var last: Double = -100
    private var fired = false
    private var source: GestureKind?

    mutating func clear() { self = GestureMeter() }

    mutating func read(_ kind: GestureKind, dx: Double, dy: Double, at time: Double,
                       begin: Bool = false, finish: Bool = false, momentum: Bool = false,
                       continuous: Bool = true, config: GestureConfig) -> GestureStep? {
        guard config.enabled, !momentum, dx.isFinite, dy.isFinite, time.isFinite else { return nil }
        if begin || kind != source || (!continuous && time - last > 0.22) || time - last > 0.85 {
            clear()
        }
        defer { if finish { clear() } }
        last = time
        source = kind
        guard !fired else { return nil }
        x += dx
        y += dy
        var control = kind
        let threshold = 1.65 - config.sensitivity.limited(0.1...1, fallback: 0.55)
        let value: Double
        switch kind {
        case .horizontal, .vertical:
            let useX = abs(x) > abs(y)
            control = useX ? .horizontal : .vertical
            value = (useX ? -x : -y) / (continuous ? 19 : 0.5)
        case .pinch: value = y / 0.095
        case .rotate: value = -y / 11
        case .doubleTap, .secondary, .middleButton, .previousButton, .nextButton: value = 2 * Double(kind.sign)
        }
        guard abs(value) >= threshold else { return nil }
        fired = true
        let sign = value > 0 ? 1 : -1
        return GestureStep(kind: control, direction: config.reverse && !kind.single ? -sign : sign)
    }
}

enum Starter: String, CaseIterable {
    case office, rise, keynote, neon, quiet, bloom
    func apply(to prefs: inout Preferences) {
        var d = DesignOptions()
        prefs.island = true
        prefs.desktop = true
        prefs.weather = false
        prefs.pointer = .off
        prefs.flyout = false
        prefs.density = 0.55
        prefs.intensity = 0.65
        switch self {
        case .office:
            prefs.select(.titanium)
            d.accent = .silver
            d.shape = .sharp
            d.skin = .graphite
            d.dim = 0.08
            d.islandMotion = .quick
        case .rise:
            prefs.select(.newyear)
            prefs.weather = true
            prefs.pointer = .frost
            prefs.flyout = true
            prefs.density = 0.75
            d.wind = .up
            d.particle = .snow
            d.speed = 0.36
            d.size = 0.68
            d.skin = .contour
            d.transition = .iris
            d.flight = .nova
        case .keynote:
            prefs.select(.onyx)
            prefs.pointer = .laser
            d.halo = .ring
            d.clickPulse = true
            d.accent = .gold
            d.skin = .black
            d.transition = .reveal
            d.shake = true
        case .neon:
            prefs.select(.plasma)
            prefs.pointer = .prism
            prefs.flyout = true
            d.halo = .satellite
            d.skin = .accent
            d.shape = .pill
            d.flight = .confetti
            d.islandMotion = .spring
            d.parallax = true
            d.transition = .slide
        case .quiet:
            prefs.select(.tide)
            prefs.weather = true
            d.particle = .bubbles
            d.wind = .up
            d.speed = 0.22
            d.plane = .behind
            d.skin = .glass
            d.liveSpeed = 0.24
            d.dim = 0.05
            prefs.density = 0.35
        case .bloom:
            prefs.select(.sakura)
            prefs.weather = true
            prefs.pointer = .silk
            d.skin = .accent
            d.wind = .left
            d.particle = .leaves
            d.transition = .iris
            d.drift = -0.5
            d.flight = .ripple
        }
        prefs.design = d
    }
}

// Saved looks contain only visual parameters. They never restore locale, display,
// accessibility preferences, global gesture mappings or the current timer.
struct SavedLook: Equatable, Codable {
    let theme: Theme
    var title: String?
    var design: DesignOptions
    let desktop: Bool
    let weather: Bool
    let pointer: Pointer
    var density: Double
    var intensity: Double
    let flyout: Bool
    let scale: Scale
    let widget: Widget?

    init(_ p: Preferences, active: Theme) {
        theme = active
        design = p.design
        design.schedule = .fixed
        desktop = p.desktop
        weather = p.weather
        pointer = p.pointer
        density = p.density
        intensity = p.intensity
        flyout = p.flyout
        scale = p.scale
        widget = p.compactWidget
    }

    func apply(_ prefs: inout Preferences) {
        prefs.design = design
        prefs.select(theme)
        prefs.desktop = desktop
        prefs.weather = weather
        prefs.pointer = pointer
        prefs.density = density
        prefs.intensity = intensity
        prefs.flyout = flyout
        prefs.scale = scale
        prefs.compactWidget = widget
        prefs.sanitize()
    }

    static func safeTitle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:" -_()."))
        let scalars = raw.precomposedStringWithCanonicalMapping.unicodeScalars.filter { allowed.contains($0) }
        let name = String(String(scalars).prefix(24)).trimmingCharacters(in:.whitespaces)
        guard !name.isEmpty, name.utf8.count <= 96 else { return nil }
        return name
    }

    static let count = 6
    static var empty: [SavedLook?] { Array(repeating: nil, count: count) }
    static func decode(_ data: Data?) -> [SavedLook?] {
        guard let data, data.count <= 24_576,
              let looks = try? JSONDecoder().decode([SavedLook?].self, from: data),
              looks.count == count else { return empty }
        return looks.map { item in
            guard let item else { return nil }
            var p = Preferences()
            item.apply(&p)
            var clean = SavedLook(p, active: item.theme)
            clean.title = safeTitle(item.title)
            return clean
        }
    }
}

// A small, bounded state machine. No collection of recorded pointer coordinates.
struct ShakeMeter {
    private var previousTurn = -100.0
    private var firedAt = -100.0
    private var direction = 0
    private var distance = 0.0
    private var turns = 0

    mutating func detect(dx: Double, at time: Double) -> Bool {
        guard time.isFinite, dx.isFinite, abs(dx) <= 275, time - firedAt >= 0.9 else { return false }
        if time - previousTurn > 0.32 { turns = 0; distance = 0; direction = 0 }
        guard abs(dx) > 1.5 else { return false }
        let sign = dx > 0 ? 1 : -1
        if sign != direction {
            if distance >= 23 { turns += 1 }
            direction = sign
            distance = 0
        }
        distance += abs(dx)
        previousTurn = time
        if turns >= 3 && distance >= 12 {
            turns = 0
            distance = 0
            firedAt = time
            return true
        }
        return false
    }
}

enum ParticlePreview {
    static func point(index:Int,time:Double,in size:CGSize,wind:Wind,drift:Double,speed:Double,
                      anchor:CGPoint? = nil) -> CGPoint {
        let v = wind.vector(size:size,drift:drift)
        let t = Double(index+1)
        let phase = (t*0.61803398875).truncatingRemainder(dividingBy:1)
        let lane = (abs(sin(t*73.71))*71.43).truncatingRemainder(dividingBy:1)
        let dimension = v.distance + 24
        let radial = wind == .out || wind == .cursor
        let rate = (15 + 112*speed*speed + Double(index%3)*9) / min(390,dimension)
        let fraction = (phase + time*rate).truncatingRemainder(dividingBy:1)
        let angle = radial ? lane*Double.pi*2 : v.angle
        let source = wind == .cursor ? anchor ?? v.source : v.source
        let origin = CGPoint(x:source.x,y:wind == .cursor ? source.y : size.height-source.y)
        let length = fraction*dimension / (radial ? 1 : max(0.7,abs(v.vertical ? cos(angle) : sin(angle))))
        let offset = v.span * (lane-0.5)
        return CGPoint(x:origin.x+cos(angle)*length+(v.vertical ? 0 : offset),
                       y:origin.y-sin(angle)*length+(v.vertical ? offset : 0))
    }
}
