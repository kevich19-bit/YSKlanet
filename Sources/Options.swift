import SwiftUI

protocol NamedChoice: CaseIterable, Hashable where AllCases == [Self] {
    var names: (String, String) { get }
}

extension EdgeModel {
    func label(_ choice: some NamedChoice) -> String { l(choice.names.0, choice.names.1) }
}

struct ChoiceRow<T: NamedChoice>: View {
    let model: EdgeModel
    let icon: String
    let title: String
    var detail: String? = nil
    @Binding var value: T
    var body: some View {
        SettingRow(icon: icon, title: title, detail: detail) {
            Picker(title, selection: $value) {
                ForEach(T.allCases, id: \.self) { item in
                    Text(model.label(item)).tag(item)
                }
            }.labelsHidden().frame(width: 223).accessibilityLabel(title)
        }
    }
}

extension CollectionKind: NamedChoice {
    var names: (String, String) {
        switch self {
        case .atelier: ("Премиум", "Premium")
        case .season: ("Сезоны", "Seasons")
        case .kinetic: ("Живые", "Live")
        case .studio: ("Свои", "Custom")
        }
    }
}

extension PaletteSet: NamedChoice {
    var names: (String,String) {
        switch self {
        case .deep: ("Глубина","Deep")
        case .sunset: ("Закат","Sunset")
        case .grove: ("Роща","Grove")
        case .cosmic: ("Космос","Cosmic")
        case .graphite: ("Графит","Graphite")
        case .blush: ("Пудра","Blush")
        }
    }
}

extension Schedule: NamedChoice {
    var names: (String, String) {
        switch self {
        case .fixed: ("Вручную", "Manual")
        case .season: ("По календарю", "Seasonal")
        case .daylight: ("День и ночь", "Day and night")
        case .hourly: ("Каждый час", "Hourly")
        }
    }
}

extension SceneTransition: NamedChoice {
    var names: (String, String) {
        switch self {
        case .dissolve: ("Наплыв", "Dissolve")
        case .slide: ("Сдвиг", "Slide")
        case .reveal: ("Шторка", "Wipe")
        case .iris: ("Диафрагма", "Iris")
        case .instant: ("Мгновенно", "Instant")
        }
    }
}

extension Finish: NamedChoice {
    var names: (String, String) {
        switch self {
        case .original: ("Оригинал", "Original")
        case .noir: ("Монохром", "Monochrome")
        case .warm: ("Теплее", "Warm")
        case .cool: ("Холоднее", "Cool")
        }
    }
}

extension Accent: NamedChoice {
    var names: (String, String) {
        switch self {
        case .theme: ("Из темы", "From theme")
        case .silver: ("Серебро", "Silver")
        case .gold: ("Золото", "Gold")
        case .teal: ("Мята", "Mint")
        case .aqua: ("Лёд", "Ice")
        case .blue: ("Лазурь", "Azure")
        case .iris: ("Ирис", "Iris")
        case .rose: ("Роза", "Rose")
        case .coral: ("Коралл", "Coral")
        case .lime: ("Лайм", "Lime")
        }
    }
}

extension ParticleKind: NamedChoice {
    var names: (String, String) {
        switch self {
        case .automatic: ("По теме", "Match theme")
        case .snow: ("Снежинки", "Snow")
        case .glow: ("Огоньки", "Fireflies")
        case .leaves: ("Лепестки", "Petals")
        case .stars: ("Звёзды", "Stars")
        case .rain: ("Дождь", "Rain")
        case .bubbles: ("Пузыри", "Bubbles")
        case .ribbons: ("Конфетти", "Confetti")
        case .meteors: ("Метеоры", "Meteors")
        case .dust: ("Пыльца", "Pollen")
        case .hearts: ("Сердца", "Hearts")
        }
    }
}

extension Wind: NamedChoice {
    var names: (String, String) {
        switch self {
        case .down: ("Сверху вниз", "Down")
        case .up: ("Снизу вверх", "Up")
        case .right: ("Вправо", "Right")
        case .left: ("Влево", "Left")
        case .out: ("Из центра", "Outward")
        case .cursor: ("От курсора", "From pointer")
        }
    }
}

extension Halo: NamedChoice {
    var names: (String, String) {
        switch self {
        case .off: ("Без ореола", "Off")
        case .ring: ("Кольцо", "Ring")
        case .glow: ("Сияние", "Glow")
        case .crosshair: ("Прицел", "Crosshair")
        case .focus: ("Рамка", "Frame")
        case .satellite: ("Спутники", "Satellites")
        }
    }
}

extension Skin: NamedChoice {
    var names: (String, String) {
        switch self {
        case .black: ("Чёрный", "Black")
        case .graphite: ("Графит", "Graphite")
        case .accent: ("Цвет темы", "Tinted")
        case .glass: ("Стекло", "Glass")
        case .contour: ("Контур", "Outline")
        }
    }
}

extension IslandMotion: NamedChoice {
    var names: (String, String) {
        switch self {
        case .smooth: ("Плавно", "Smooth")
        case .spring: ("Пружина", "Spring")
        case .quick: ("Быстро", "Quick")
        case .none: ("Мгновенно", "Instant")
        }
    }
}

extension PanelShape: NamedChoice {
    var names: (String, String) {
        switch self {
        case .soft: ("Мягкие углы", "Soft corners")
        case .sharp: ("Прямые углы", "Sharp corners")
        case .pill: ("Капсула", "Pill")
        }
    }
}

extension ParticlePlane: NamedChoice {
    var names: (String, String) {
        switch self {
        case .above: ("Поверх окон", "Above windows")
        case .behind: ("На рабочем столе", "Behind windows")
        }
    }
}

extension CursorFlight: NamedChoice {
    var names: (String, String) {
        switch self {
        case .classic: ("Стрелка", "Arrow")
        case .nova: ("Сверхновая", "Nova")
        case .ripple: ("Волна", "Ripple")
        case .confetti: ("Конфетти", "Confetti")
        }
    }
}

extension GestureKind: NamedChoice {
    var names: (String, String) {
        switch self {
        case .horizontal: ("По горизонтали", "Horizontal scroll")
        case .vertical: ("По вертикали", "Vertical scroll")
        case .pinch: ("Развести или свести", "Pinch or spread")
        case .rotate: ("Поворот", "Rotate")
        case .doubleTap: ("Двойное касание", "Smart zoom")
        case .secondary: ("Правый клик", "Secondary click")
        case .middleButton: ("Нажатие колёсика", "Middle click")
        case .previousButton: ("Боковая кнопка «Назад»", "Back button")
        case .nextButton: ("Боковая кнопка «Вперёд»", "Forward button")
        }
    }
}

extension TurnEffect: NamedChoice {
    var names: (String, String) {
        switch self {
        case .off: ("Без эффекта", "None")
        case .orbit: ("Орбита", "Orbit")
        case .comet: ("Комета", "Comet")
        case .fold: ("Загиб страницы", "Page curl")
        case .ripples: ("Волны", "Ripples")
        case .prism: ("Призма", "Prism")
        case .weave: ("Муар","Moiré")
        case .reel: ("Кинолента","Film strip")
        case .snowfall: ("Метель","Flurry")
        case .sonar: ("Импульс","Pulse")
        case .eclipses: ("Затмение","Eclipse")
        }
    }
}

extension PointerSet: NamedChoice {
    var names:(String,String) {
        switch self {
        case .editorial:("Монтаж","Edit")
        case .planet:("YSKlanet","YSKlanet")
        case .cinema:("Показ","Present")
        case .frost:("Зима","Winter")
        case .minimal:("Строгий","Minimal")
        }
    }
}
extension ClickShape:NamedChoice {
    var names:(String,String) {
        switch self {
        case .ring:("Кольцо","Ring")
        case .brackets:("Скобки","Brackets")
        case .petals:("Лепестки","Petals")
        case .sonar:("Круги","Ripples")
        case .cross:("Прицел","Target")
        }
    }
}

extension GestureAction: NamedChoice {
    var names: (String, String) {
        switch self {
        case .transit: ("Временная полка","Temporary shelf")
        case .agenda: ("План проектов","Schedule")
        case .clipboard: ("История буфера","Clipboard history")
        case .nextTrack: ("Листать треки","Change track")
        case .transport: ("Плеер · пуск и пауза","Play or pause audio")
        case .catalog: ("Каталог","Tool browser")
        case .mirror: ("Зеркало","Mirror")
        case .feed: ("События","Activity")
        case .batch: ("Серия файлов","Batch files")
        case .hideContent: ("Скрыть данные","Hide content")
        case .wheel: ("Круговое меню", "Orbit menu")
        case .sample: ("Пипетка проекта","Project eyedropper")
        case .projects: ("Листать проекты", "Switch projects")
        case .shelf: ("Полка проекта", "Project shelf")
        case .memo: ("Быстрая заметка", "Quick note")
        case .search: ("Поиск и команды", "Search and commands")
        case .focus: ("Старт или пауза", "Play or pause")
        case .pages: ("Страницы островка", "Island pages")
        case .expand: ("Открыть или свернуть", "Expand or collapse")
        case .scale: ("Ширина островка", "Island width")
        case .theme: ("Тема оформления", "Theme")
        case .accent: ("Цвет акцента", "Accent color")
        case .direction: ("Направление частиц", "Particle direction")
        case .density: ("Плотность частиц", "Particle density")
        case .trail: ("След курсора", "Pointer trail")
        case .size: ("Размер частиц", "Particle size")
        case .scene: ("Готовая сцена", "Preset")
        case .palette: ("Палитра своего фона", "Custom palette")
        case .angle: ("Поворот своего фона", "Custom angle")
        case .transition: ("Переход темы", "Theme transition")
        case .stored: ("Моя сцена", "Saved look")
        case .spotlight: ("Прожектор", "Spotlight")
        case .particles: ("Показ частиц", "Toggle particles")
        case .background: ("Фон рабочего стола", "Toggle background")
        case .toggleSnow: ("Снег вверх · вкл/выкл", "Toggle rising snow")
        case .pin: ("Закрепить или отпустить", "Pin or unpin")
        case .pauseEffects: ("Приостановить или вернуть", "Pause or restore")
        case .settings: ("Настройки островка", "Island settings")
        case .tools: ("Инструменты на островке","Island tools")
        case .mix: ("Выбор аудиовыхода","Audio output")
        case .media: ("Медиа и текст","Media and OCR")
        case .outputs: ("Наблюдение за экспортом","Export watch")
        case .switchApps: ("Переключение приложений","Switch apps")
        case .none: ("Без действия", "No action")
        }
    }
}

extension Starter: NamedChoice {
    var names: (String, String) {
        switch self {
        case .office: ("Деловой", "Executive")
        case .rise: ("Снег вверх", "Rising snow")
        case .keynote: ("Презентация", "Presentation")
        case .neon: ("Неон", "Neon")
        case .quiet: ("Штиль", "Still water")
        case .bloom: ("Цветение", "Blossom")
        }
    }
}
