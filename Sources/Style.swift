import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let canvas = Color(hex: 0x09172a)
    static let rail = Color(hex: 0x071325)
    static let tile = Color(hex: 0x112540)
    static let muted = Color(hex: 0xa6b8cf)
    static let line = Color(hex: 0xb9d3f6).opacity(0.14)
    static let solar = Color(hex: 0xfba167)
    static let ice = Color(hex: 0x80e5ff)
}

extension Theme {
    var accent: Color {
        switch self {
        case .newyear: Color(hex: 0x8bcaff)
        case .onyx: Color(hex: 0xf1c48b)
        case .titanium: Color(hex: 0xbacee7)
        case .jade: Color(hex: 0x69e5b7)
        case .pearl: Color(hex: 0xf9ddaf)
        case .plasma: Color(hex: 0xb7a3ff)
        case .eclipse: Color(hex: 0xffae76)
        case .tide: Color(hex: 0x71e0ed)
        case .dune: Color(hex: 0xffc17e)
        case .mist: Color(hex: 0x82e3fc)
        case .contour: Color(hex: 0xa8daec)
        case .rosette: Color(hex: 0xc2afff)
        case .facets: Color(hex: 0x8ad5fe)
        case .christmas: Color(hex: 0xffcd83)
        case .aurora: Color(hex: 0x6feed3)
        case .sakura: Color(hex: 0xffa6c8)
        }
    }
    var secondary: Color {
        switch self {
        case .newyear: Color(hex: 0xffcf78)
        case .onyx: Color(hex: 0xffd9ab)
        case .titanium: Color(hex: 0xe1edff)
        case .jade: Color(hex: 0x9adfff)
        case .pearl: Color(hex: 0xf7e3d9)
        case .plasma: Color(hex: 0x68eaff)
        case .eclipse: Color(hex: 0xffdf93)
        case .tide: Color(hex: 0x5df3c4)
        case .dune: Color(hex: 0xff8f85)
        case .mist: Color(hex: 0xa590f9)
        case .contour: Color(hex: 0xd4ccfa)
        case .rosette: Color(hex: 0xffb7ef)
        case .facets: Color(hex: 0x94f3db)
        case .christmas: Color(hex: 0xf77764)
        case .aurora: Color(hex: 0xb9a1ff)
        case .sakura: Color(hex: 0xffd5a5)
        }
    }
    var icon: String {
        switch self {
        case .newyear: "snowflake"
        case .onyx: "circle.bottomhalf.filled"
        case .titanium: "square.3.layers.3d"
        case .jade: "diamond.fill"
        case .pearl: "circle.lefthalf.filled"
        case .plasma: "waveform"
        case .eclipse: "moon.circle.fill"
        case .tide: "water.waves"
        case .dune: "sunset.fill"
        case .mist: "cloud.fill"
        case .contour: "waveform.path"
        case .rosette: "circles.hexagongrid"
        case .facets: "triangle.fill"
        case .christmas: "tree.fill"
        case .aurora: "moon.stars.fill"
        case .sakura: "camera.macro"
        }
    }
}

extension Page {
    var icon: String {
        switch self {
        case .home: "house"
        case .desk: "square.grid.2x2"
        case .workbench: "switch.2"
        case .mac: "laptopcomputer"
        case .ai: "list.bullet.rectangle"
        case .style: "paintbrush"
        case .scenes: "square.grid.2x2"
        case .weather: "snowflake"
        case .edges: "rectangle.dashed"
        case .gestures: "hand.draw"
        case .island: "capsule.fill"
        case .pointer: "cursorarrow.rays"
        case .focus: "timer"
        case .monitor: "waveform.path.ecg"
        case .settings: "gearshape"
        }
    }
}

extension EdgeModel {
    var tone: Color { prefs.tint(theme) }
    func name(_ item: Theme) -> String {
        switch item {
        case .newyear: l("Новый год", "New Year")
        case .onyx: l("Оникс", "Onyx")
        case .titanium: l("Титан", "Titanium")
        case .jade: l("Нефрит", "Jade")
        case .pearl: l("Жемчуг", "Pearl")
        case .plasma: l("Спектр", "Spectrum")
        case .eclipse: l("Затмение", "Eclipse")
        case .tide: l("Прилив", "Tide")
        case .dune: l("Дюны", "Dunes")
        case .mist: l("Аура", "Aura")
        case .contour: l("Рельеф", "Relief")
        case .rosette: l("Муар", "Moiré")
        case .facets: l("Грани", "Facets")
        case .christmas: l("Рождество", "Christmas")
        case .aurora: l("Сияние", "Aurora")
        case .sakura: l("Сакура", "Sakura")
        }
    }
    func subtitle(_ item: Theme) -> String {
        switch item {
        case .newyear: l("Снег и золотые искры", "Snow and golden sparks")
        case .onyx: l("Ночной камень и тонкая линия золота", "Night stone with a fine gold edge")
        case .titanium: l("Плавные линии матового металла", "Brushed metal curves")
        case .jade: l("Свет сквозь зелёное стекло", "Light through emerald glass")
        case .pearl: l("Тёплый фарфор и мягкие тени", "Warm porcelain and soft shadows")
        case .plasma: l("Потоки света на тёмном шёлке", "Ribbons of flowing light")
        case .eclipse: l("Медленная орбита в звёздном небе", "A slow orbit through the stars")
        case .tide: l("Бирюзовые волны под лунным светом", "Turquoise waves in moonlight")
        case .dune: l("Песок в лучах заката", "Dunes at sunset")
        case .mist: l("Цветные облака в мягком свете", "Soft glowing clouds")
        case .contour: l("Свет и тень на тонких линиях", "Contours in light and shade")
        case .rosette: l("Переплетение световых колец", "Interlacing rings of light")
        case .facets: l("Геометрия цветного стекла", "Prismatic glass polygons")
        case .christmas: l("Огни и тёплое мерцание", "Lanterns and candlelight")
        case .aurora: l("Полярные звёзды", "Polar starlight")
        case .sakura: l("Лепестки на ветру", "Petals in the breeze")
        }
    }
    func title(_ item: Page) -> String {
        switch item {
        case .home: l("Главная", "Home")
        case .desk: l("Проекты", "Projects")
        case .workbench: l("Инструменты", "Tools")
        case .mac: l("Мой Mac", "My Mac")
        case .ai: l("Центр задач", "Task center")
        case .style: l("Оформление", "Appearance")
        case .scenes: l("Сцены", "Scenes")
        case .weather: l("Частицы", "Particles")
        case .edges: l("Края","Edges")
        case .gestures: l("Трекпад", "Trackpad")
        case .island: "Dynamic Island"
        case .pointer: l("Курсор", "Pointer")
        case .focus: l("Фокус", "Focus")
        case .monitor: l("Показатели Mac", "Mac stats")
        case .settings: l("Настройки", "Settings")
        }
    }
    func pointerTitle(_ item: Pointer) -> String {
        switch item {
        case .off: l("Без следа", "No trail")
        case .comet: l("Комета", "Comet")
        case .sparkles: l("Искры", "Sparks")
        case .ring: l("Круги", "Ripples")
        case .silk: l("Шёлк", "Silk")
        case .frost: l("Иней", "Frost")
        case .prism: l("Призма", "Prism")
        case .orbit: l("Орбита", "Orbit")
        case .laser: l("Лазер", "Laser")
        case .bubbles: l("Пузыри", "Bubbles")
        case .braid:l("Спираль","Braid")
        case .nib:l("Перо","Ink")
        case .signal:l("Сигнал","Signal")
        case .satellites:l("Созвездие","Stars")
        case .ember:l("Угли","Embers")
        }
    }
    var timerTitle: String {
        if timer.phase == .finished { return l("Время вышло", "Time’s up") }
        if timer.phase == .paused { return l("На паузе", "Paused") }
        return timer.mode == .countdown ? l("Таймер", "Timer") : l("Секундомер", "Stopwatch")
    }
    var playTitle: String {
        switch timer.phase {
        case .ready: l("Старт", "Start")
        case .running: l("Пауза", "Pause")
        case .paused: l("Продолжить", "Resume")
        case .finished: l("Повторить", "Repeat")
        }
    }
    func toolName(_ tool: MacTool) -> String {
        switch tool {
        case .calculator: l("Калькулятор", "Calculator")
        case .calendar: l("Календарь", "Calendar")
        case .monitor: l("Мониторинг", "Activity")
        case .settings: l("Настройки", "Settings")
        case .notes: l("Заметки", "Notes")
        case .reminders: l("Напоминания", "Reminders")
        case .freeform: "Freeform"
        case .quicktime: "QuickTime"
        case .preview: l("Просмотр","Preview")
        case .textedit: "TextEdit"
        case .mail: l("Почта","Mail")
        case .clock: l("Часы","Clock")
        case .shortcuts: l("Команды","Shortcuts")
        case .photos: l("Фото","Photos")
        case .safari: "Safari"
        case .chrome: "Chrome"
        case .chatgpt: "ChatGPT"
        case .telegram: "Telegram"
        case .finalCut: "Final Cut Pro"
        case .resolve: "DaVinci Resolve"
        case .premiere: "Adobe Premiere Pro"
        case .figma: "Figma"
        }
    }
}

@MainActor
enum Images {
    private static let cache = NSCache<NSString, NSImage>()
    static func image(_ name: String) -> NSImage {
        if let cached = cache.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(size: .init(width: 4, height: 4))
        }
        cache.setObject(image, forKey: name as NSString)
        return image
    }
}

extension Preferences {
    func tint(_ theme: Theme) -> Color {
        design.accent.rgb.map { Color(hex: $0) } ?? (theme.custom ? design.palette.accent : theme.accent)
    }
}

struct Landscape: View {
    let theme: Theme
    var motion = false
    var speed = 0.55
    var palette = Palette()
    var body: some View {
        if theme.custom {
            CustomArt(theme:theme,colors:palette).accessibilityHidden(true)
        } else if theme.live {
            KineticArt(theme: theme, moving: motion, speed: speed).accessibilityHidden(true)
        } else {
            GeometryReader { proxy in
                Image(nsImage: Images.image(theme.rawValue))
                    .resizable().interpolation(.high).scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped().accessibilityHidden(true)
            }
        }
    }
}

struct EdgeButton: ButtonStyle {
    @Environment(\.studioSkin) private var interfaceSkin
    var tint: Color? = nil
    var large = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.planet(large ? 14:12.5,675)).lineLimit(1).minimumScaleFactor(0.90)
            .padding(.horizontal, large ? 17 : 12)
            .frame(height: large ? 37 : 29)
            .foregroundStyle(tint == nil ? .white : interfaceSkin.ink)
            .background {
                let shape=RoundedRectangle(cornerRadius:large ? 6:5)
                if interfaceSkin == .planet && tint==interfaceSkin.accent {
                    shape.fill(interfaceSkin.copper)
                        .overlay(shape.strokeBorder(.white.opacity(0.24),lineWidth:0.65))
                } else {
                    shape.fill(tint ?? Color.white.opacity(0.088))
                        .overlay(shape.strokeBorder(.white.opacity(tint == nil ? 0.075:0.12),lineWidth:0.65))
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.64 : 1) : 0.42)
            .contentShape(Rectangle())
    }
}

struct IconControl: View {
    @Environment(\.studioSkin) private var interfaceSkin
    var symbol: String
    var label: String
    var tint: Color? = nil
    var size: CGFloat = 30
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(tint == nil ? .white : interfaceSkin.ink)
                .frame(width: size, height: size)
                .background(tint ?? .white.opacity(hovered ? 0.24 : 0.12), in: Circle())
                .contentShape(Circle())
        }
        .onHover { hovered = $0 }
        .help(label).accessibilityLabel(label).buttonStyle(.plain)
    }
}

struct Block<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing:0,content:content).frame(maxWidth:.infinity)
            .overlay(alignment:.top){Color.line.frame(height:1).allowsHitTesting(false)}
            .overlay(alignment:.bottom){Color.line.frame(height:1).allowsHitTesting(false)}
    }
}

struct Rule: View {
    var body: some View { Color.line.frame(height:1).padding(.leading,39).padding(.trailing,5) }
}

struct SettingRow<Content: View>: View {
    @Environment(\.studioSkin) private var interfaceSkin
    var icon: String
    var title: String
    var detail: String? = nil
    @ViewBuilder var control: () -> Content
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName:icon).foregroundStyle(interfaceSkin.muted).frame(width:22)
                .font(.system(size:15.5,weight:.medium)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.planet(13.5,600))
                if let detail {
                    Text(detail).font(.planet(12,500)).foregroundStyle(interfaceSkin.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            control().fixedSize()
        }.padding(.horizontal,5).padding(.vertical,12).frame(minHeight:49)
    }
}

struct CheckRow: View {
    var icon: String
    var title: String
    var detail: String? = nil
    @Binding var value: Bool
    var body: some View {
        SettingRow(icon: icon, title: title, detail: detail) {
            Toggle(title, isOn: $value).labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityLabel(title)
        }
    }
}

struct ValueRow: View {
    @Environment(\.studioSkin) private var interfaceSkin
    var icon: String
    var title: String
    @Binding var value: Double
    var suffix = "%"
    var multiplier = 100.0
    var range = 0.1...1.0
    var step = 0.05
    var body: some View {
        SettingRow(icon: icon, title: title) {
            HStack(spacing: 8) {
                Slider(value: $value, in: range, step: step)
                    .controlSize(.small).frame(width: 154).accessibilityLabel(title)
                Text("\(Int((value * multiplier).rounded()))\(suffix)").monospacedDigit()
                    .font(.figures(12,525)).foregroundStyle(interfaceSkin.muted)
                    .frame(width: 66, alignment: .trailing)
            }
        }
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text).font(.planet(14,675)).padding(.top, 1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Hint: View {
    @Environment(\.studioSkin) private var interfaceSkin
    var icon = "info.circle"
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.font(.planet(12,500)).foregroundStyle(interfaceSkin.muted).frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension StudioSkin {
    var copper:LinearGradient {
        let stops=self == .planet ? [Color(hex:0xF6A064),Color(hex:0xFFBD8B),Color(hex:0xF99E5E),Color(hex:0xEC844D)]:[accent,accent]
        return LinearGradient(colors:stops,startPoint:.topLeading,endPoint:.bottomTrailing)
    }
}
