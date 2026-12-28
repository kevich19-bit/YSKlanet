import SwiftUI

enum ToolGroup:String,CaseIterable,Identifiable {
    case work,files,media,system,design
    var id:String {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .work:ru ? "Работа над проектом":"Project work"
        case .files:ru ? "Файлы и текст":"Files and text"
        case .media:ru ? "Запись и звук":"Recording and audio"
        case .system:ru ? "Управление Mac":"Mac controls"
        case .design:ru ? "Внешний вид":"Appearance"
        }
    }
}

enum StationLink:String,Identifiable,CaseIterable,Sendable {
    case projects,shelf,note,files,windows,arrange,input,media,watch,audio,player,mirror
    case timer,monitor,devices,display,feed,cleaner,apps,brew,assistant,style,pointer,weather,edges
    case island,gestures,orbit,color,agenda,batch,clipboard,move,transit
    case resume,library,editors,profiles,cover,identity,welcome,signals
    var id:String {rawValue}
    var group:ToolGroup {
        switch self {
        case .projects,.shelf,.note,.timer,.agenda,.assistant,.resume,.library,.editors,.welcome,.signals,.cover:return .work
        case .files,.batch,.clipboard,.move,.transit,.cleaner:return .files
        case .media,.watch,.audio,.player,.mirror,.color:return .media
        case .windows,.arrange,.input,.monitor,.devices,.display,.feed,.apps,.brew,.orbit:return .system
        case .style,.pointer,.weather,.edges,.island,.gestures,.profiles,.identity:return .design
        }
    }
    enum Access {case local, chosen, camera, optionalScreen, accessibility, audio, activation, trustedEditor}
    var access:Access {
        switch self {
        case .shelf,.files,.watch,.player,.cleaner,.apps,.brew,.assistant,.batch,.move,.transit:.chosen
        case .library,.resume,.welcome,.signals:.chosen
        case .profiles:.activation
        case .editors:.trustedEditor
        case .arrange:.accessibility
        case .media:.optionalScreen
        case .mirror:.camera
        case .audio:.audio
        default:.local
        }
    }
    var symbol:String {
        switch self {
        case .resume:"arrow.uturn.right"
        case .library:"books.vertical"
        case .editors:"film"
        case .profiles:"app.badge"
        case .cover:"rectangle.slash"
        case .identity:"textformat"
        case .welcome:"hand.wave"
        case .signals:"waveform.path"
        case .projects:"square.grid.2x2"
        case .transit:"tray.full"
        case .shelf:"tray"
        case .note:"square.and.pencil"
        case .files:WorkTool.files.symbol
        case .windows:WorkTool.windows.symbol
        case .arrange:"rectangle.split.2x1"
        case .input:MacPane.input.icon
        case .media:WorkTool.media.symbol
        case .watch:WorkTool.watch.symbol
        case .audio:WorkTool.audio.symbol
        case .player:WorkTool.player.symbol
        case .mirror:MacPane.mirror.icon
        case .timer:"timer"
        case .monitor:"waveform.path.ecg"
        case .devices:WorkTool.devices.symbol
        case .display:MacPane.display.icon
        case .feed:MacPane.feed.icon
        case .cleaner:MacPane.cleaner.icon
        case .apps:MacPane.apps.icon
        case .brew:MacPane.brew.icon
        case .assistant:"list.bullet.rectangle"
        case .style:"paintbrush"
        case .pointer:"cursorarrow.rays"
        case .weather:"snowflake"
        case .edges:"rectangle.dashed"
        case .island:"capsule"
        case .gestures:"hand.draw"
        case .orbit:"circle.hexagongrid"
        case .color:"eyedropper"
        case .agenda:"calendar"
        case .batch:"doc.on.doc"
        case .clipboard:"clock.arrow.circlepath"
        case .move:"folder.badge.plus"
        }
    }
    func title(_ ru:Bool)->String {
        switch self {
        case .resume:ru ? "Продолжить работу":"Resume work"
        case .library:ru ? "Шаблоны":"Templates"
        case .editors:ru ? "Редакторы":"Editors"
        case .profiles:ru ? "Автопрофили":"App profiles"
        case .cover:ru ? "Скрыть при показе экрана":"Hide for screen sharing"
        case .identity:ru ? "Шрифт и знак":"Type and mark"
        case .welcome:ru ? "Начало работы":"Getting started"
        case .signals:ru ? "Источники задач":"Task sources"
        case .projects:ru ? "Проекты":"Projects"
        case .transit:ru ? "Временная полка":"Temporary shelf"
        case .shelf:ru ? "Полка на островке":"Island shelf"
        case .note:ru ? "Быстрая заметка":"Quick note"
        case .files:ru ? "Файлы и буфер":"Files & clipboard"
        case .windows:ru ? "Переключатель программ":"App switcher"
        case .arrange:ru ? "Окна, мышь и Dock":"Windows, mouse & Dock"
        case .input:ru ? "Клавиатура и трекпад":"Keyboard & trackpad"
        case .media:ru ? "Медиа и текст с экрана":"Media & screen text"
        case .watch:ru ? "Отслеживание экспорта":"Export watch"
        case .audio:ru ? "Устройства звука":"Audio devices"
        case .player:ru ? "Локальный плеер":"Local player"
        case .mirror:ru ? "Зеркало камеры":"Camera mirror"
        case .timer:ru ? "Фокус и таймер":"Focus & timer"
        case .monitor:ru ? "Мониторинг Mac":"Mac stats"
        case .devices:ru ? "Аксессуары и трафик":"Accessories & traffic"
        case .display:ru ? "Экраны и яркость":"Displays & brightness"
        case .feed:ru ? "События YSKlanet":"YSKlanet activity"
        case .cleaner:ru ? "Порядок в папке":"Clean up a folder"
        case .apps:ru ? "Установка и версии":"Install & compare"
        case .brew:"Homebrew"
        case .assistant:ru ? "Центр задач":"Task center"
        case .style:ru ? "Оформление":"Appearance"
        case .pointer:ru ? "Курсор":"Pointer"
        case .weather:ru ? "Частицы":"Particles"
        case .edges:ru ? "Края экрана":"Screen edges"
        case .island:"Dynamic Island"
        case .gestures:ru ? "Жесты островка":"Island gestures"
        case .orbit:ru ? "Меню у курсора":"Orbit menu"
        case .color:ru ? "Пипетка":"Color sampler"
        case .agenda:ru ? "План проектов":"Project schedule"
        case .batch:ru ? "Серия файлов":"Batch files"
        case .clipboard:ru ? "История буфера":"Clipboard history"
        case .move:ru ? "Перенос и имя":"Move & rename"
        }
    }
    func detail(_ ru:Bool)->String {
        switch self {
        case .resume:ru ? "Следующий шаг, заметка и набор материалов":"Next action, note and working set"
        case .library:ru ? "Применить план, изменить или поделиться":"Use, edit or share a plan"
        case .editors:"Final Cut Pro, DaVinci Resolve, Premiere Pro, Figma"
        case .profiles:ru ? "Менять вид при переключении приложений":"Change appearance with the front app"
        case .cover:ru ? "Скрыть только YSKlanet, оставив задачи в работе":"Hide only YSKlanet and keep tasks running"
        case .identity:ru ? "Выбрать шрифт, язык и знак приложения":"Choose a typeface, language and mark"
        case .welcome:ru ? "Создать проект и закрепить первый материал":"Create a project and pin your first item"
        case .signals:ru ? "Codex, Claude Code, генерации, сборки и рендер":"Codex, Claude Code, local generation, builds and renders"
        case .projects:ru ? "Задачи, материалы и сцена проекта":"Tasks, materials and project scene"
        case .transit:ru ? "Собрать и перенести файлы между окнами":"Collect and drag files between windows"
        case .shelf:ru ? "Держать материалы текущего проекта под рукой":"Pin project materials above other windows"
        case .note:ru ? "Открыть текст проекта поверх окон":"Edit the current project note above windows"
        case .files:ru ? "Переименование, перенос и текст без стилей":"Rename, move and copy plain text"
        case .windows:ru ? "Перейти к открытому приложению":"Switch to an open app"
        case .arrange:ru ? "YSKlanet Windows · раскладки, кнопки, фокус, процессы":"YSKlanet Windows · layouts, buttons, focus and processes"
        case .input:ru ? "Повторы, касание тремя пальцами, чистка и Hyper":"Bounces, three-finger tap, cleaning and Hyper"
        case .media:ru ? "Снимок, OCR, видео, кадр или запись окна":"Screenshot, OCR, stills, video and window recording"
        case .watch:ru ? "Размер, прогресс и паузы записи":"File growth, progress and write pauses"
        case .audio:ru ? "Выход, громкость и микрофон":"Output choice, volume and microphone"
        case .player:ru ? "Очередь и субтитры по времени":"Queue and timed captions"
        case .mirror:ru ? "Проверить кадр перед созвоном":"Check framing before a call"
        case .timer:ru ? "Сессия проекта и отложенный сон":"Focus session and keep awake"
        case .monitor:ru ? "Процессор, память, диск и питание":"CPU, memory, disk and power"
        case .devices:ru ? "Заряд, внешние экраны, USB и сеть":"Batteries, displays, USB and network"
        case .display:ru ? "Затемнение, запас яркости и проба EDR":"Dimmer, headroom and an EDR preview"
        case .feed:ru ? "Найти сообщение и скопировать его":"Search and copy recent messages"
        case .cleaner:ru ? "Найти совпадающие копии и крупные файлы":"Find duplicate and large files"
        case .apps:ru ? "Образы, обновления и удаление программ":"Images, app versions and removal"
        case .brew:ru ? "Пакеты из локальной установки":"Browse local packages"
        case .assistant:ru ? "Проверить ход выбранных задач":"Check selected tasks"
        case .style:ru ? "Темы, сцены и расписание":"Themes, scenes and schedules"
        case .pointer:ru ? "След и отклик при перелистывании":"Trails and page feedback"
        case .weather:ru ? "Снег, лепестки и другие эффекты":"Snow, petals and other effects"
        case .edges:ru ? "Подсветка, снег и индикатор прогресса":"Edge light, snow and progress"
        case .island:ru ? "Положение, размер и приватность":"Placement, size and privacy"
        case .gestures:ru ? "Действия трекпада и кнопок мыши":"Trackpad and mouse button actions"
        case .orbit:ru ? "Восемь назначаемых действий":"Eight configurable actions"
        case .color:ru ? "Сохранить оттенок в палитре проекта":"Save a color to the project"
        case .agenda:ru ? "Сроки, неделя и экспорт календаря":"Deadlines, week view and calendar export"
        case .batch:ru ? "Нумерация, имена и перенос до 64 файлов":"Number, rename or move up to 64 files"
        case .clipboard:ru ? "Копии из приложения и ручной импорт":"In-app copies and manual import"
        case .move:ru ? "Переместить или переименовать один файл":"Move or rename one file"
        }
    }
    func disclosure(_ ru:Bool)->String {
        switch access {
        case .activation:ru ? "Только при включении правила. Список активных окон не сохраняется.":"Only when enabled. No window history is saved."
        case .trustedEditor:ru ? "Передача выбранного документа после подтверждения":"Send a selected document after confirmation"
        case .local:ru ? "Без дополнительного запроса":"No extra prompt"
        case .chosen:ru ? "Выбранные файлы и папки":"Chosen files and folders"
        case .camera:ru ? "Камера по кнопке, без микрофона":"Camera on request, no microphone"
        case .optionalScreen:ru ? "Выбор окна для захвата или доступ к файлу":"Choose a capture window or a local file"
        case .accessibility:ru ? "Отдельная программа · Универсальный доступ, для миниатюр запись экрана":"Separate app · Accessibility, screen recording for thumbnails"
        case .audio:ru ? "Настройка устройств всего Mac":"System-wide device settings"
        }
    }
    var tool:WorkTool? {
        switch self {
        case .files:.files
        case .media:.media
        case .watch:.watch
        case .windows:.windows
        case .devices:.devices
        case .audio:.audio
        case .player:.player
        default:nil
        }
    }
    var section:Page? {
        switch self {
        case .projects:.desk
        case .timer:.focus
        case .monitor:.monitor
        case .style:.style
        case .pointer:.pointer
        case .weather:.weather
        case .edges:.edges
        case .island:.island
        case .gestures:.gestures
        default:nil
        }
    }
    var pane:MacPane? {MacPane(rawValue:rawValue)}
}

enum StarterSet:String,CaseIterable,Identifiable {
    case everyday,production,meeting,writing,computer,delivery
    var id:String {rawValue}
    func name(_ ru:Bool)->String {
        switch self {
        case .delivery:ru ? "Передача":"Delivery"
        case .everyday:ru ? "Каждый день":"Everyday"
        case .production:ru ? "Монтаж":"Production"
        case .meeting:ru ? "Созвон":"Meeting"
        case .writing:ru ? "Текст":"Writing"
        case .computer:ru ? "Система":"System"
        }
    }
    var links:[StationLink] {
        switch self {
        case .delivery:[.transit,.shelf,.watch,.batch,.move,.media,.agenda,.clipboard]
        case .everyday:[.projects,.media,.watch,.timer,.audio,.mirror]
        case .production:[.shelf,.watch,.media,.player,.audio,.color,.arrange,.timer]
        case .meeting:[.mirror,.audio,.display,.note,.timer,.feed]
        case .writing:[.timer,.note,.files,.shelf,.assistant,.input,.projects]
        case .computer:[.monitor,.devices,.cleaner,.apps,.brew,.arrange,.display,.input]
        }
    }
}

extension MacDesk {
    var hasProjectSet:Bool {projects?.project.favoriteTools != nil}
    var favorites:[StationLink] {
        let keys=projects?.project.favoriteTools ?? choices.pinned
        return keys.compactMap(StationLink.init(rawValue:))
    }
    func projectSet(_ enabled:Bool) {
        guard hasProjectSet != enabled,let projects,!projects.storageUnavailable else {return}
        let old=favorites
        let keys=enabled ? old.map(\.rawValue):nil
        if projects.edit(nil,{$0.favoriteTools=keys}),favorites != old {hotkeys.disable()}
    }
    func setFavorites(_ links:[StationLink]) {
        var seen=Set<StationLink>()
        let ids=Array(links.filter{seen.insert($0).inserted}.prefix(8)).map(\.rawValue)
        guard ids != favorites.map(\.rawValue) else {return}
        hotkeys.disable()
        if hasProjectSet {projects?.edit(nil,{$0.favoriteTools=ids})}
        else {choices.pinned=ids}
    }
    func pin(_ link:StationLink) {
        var list=favorites
        if let n=list.firstIndex(of:link) {list.remove(at:n)}
        else if list.count<8 {list.append(link)}
        setFavorites(list)
    }
    func shift(_ link:StationLink,_ by:Int) {
        var list=favorites
        guard let i=list.firstIndex(of:link),list.indices.contains(i+by) else {return}
        list.swapAt(i,i+by)
        setFavorites(list)
    }
}

extension EdgeModel {
    func enableHyper() {
        let list=mac.favorites
        mac.hotkeys.enable(list.count){ [weak self] index in
            guard let self,canUsePersonalUI,deskSheet==nil,!mac.cleaning.active,
                  list.indices.contains(index),list==mac.favorites else {return}
            follow(list[index])
        }
    }
    func follow(_ link:StationLink) {
        guard deskSheet==nil,canUsePersonalUI,!mac.cleaning.active else {return}
        if let tool=link.tool {openTool(tool);return}
        if let pane=link.pane {openMac(pane);return}
        if let section=link.section {page=section;onOpen?();return}
        switch link {
        case .resume:resumeWork()
        case .library:openLibrary()
        case .editors:openEditors()
        case .profiles:showProfiles()
        case .cover:requestPresentation()
        case .identity:showIdentity()
        case .welcome:showWelcome()
        case .signals:showSources()
        case .arrange:openArrangement()
        case .assistant:openAI()
        case .color:sampleColor()
        case .shelf:
            if paused {togglePause()}
            prefs.island=true;showIslandPage(5);pinned=true;setExpanded(true)
        case .note:onPad?()
        case .orbit:onWheel?()
        case .agenda:openAgenda()
        case .transit:openTransit()
        case .batch:work.clips.section=3;openTool(.files)
        case .move:work.clips.section=2;openTool(.files)
        case .clipboard:work.clips.section=1;openTool(.files)
        default:break
        }
    }
}

extension StationLink {
    private var keywords:String {
        let local:String
        switch self {
        case .identity:local="матрица символ типографика шрифты английский кириллица typography fonts matrix English"
        case .cover:local="демонстрация приватность презентация share screen privacy"
        case .signals:local="поставщики статус рендер процессы FFmpeg AI status providers"
        case .transit:local="dropover yoink drag drop перетащить окно"
        case .files:local="текст история очистить utm трекинг серия пакет название batch edit tracking"
        case .arrange:local="dock переключатель микшер громкость программа процесс фокус мышь scroll wheel mixer process"
        case .style:local="шрифты палитра интерфейс graphite factory skin fonts"
        case .monitor:local="cpu gpu ram монитор память нагрузка network heat нагрев вентиляторы обороты охлаждение fan rpm cooling thermal"
        case .timer:local="таймер отсчёт секундомер не засыпать кофе keep awake"
        case .pointer:local="мышь стрелка след искра mouse cursor trail"
        case .weather:local="снег вверх дождь лепестки snow"
        case .edges:local="контур периметр края курсор гирлянда снежинки медь frost christmas border cursor garland"
        case .assistant:local="фоновые задачи сводка AI-центр AI Center YSK Cloud USK Cloud центр задач background tasks agents"
        default:local=""
        }
        let extras=(tool?.keywords ?? "")+" "+(pane?.keywords ?? "")
        return [rawValue,title(true),title(false),detail(true),detail(false),disclosure(true),disclosure(false),extras,local].joined(separator:" ")
    }
    static func matches(_ query:String,among links:[StationLink]=StationLink.allCases)->[StationLink] {
        let terms=query.prefix(90).split(whereSeparator:\.isWhitespace).map(String.init)
        guard !terms.isEmpty else {return links}
        return links.filter {item in
            let text=item.keywords
            return terms.allSatisfy{text.localizedStandardContains($0)}
        }
    }
}
