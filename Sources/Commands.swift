import SwiftUI
import AppKit

// This NSTextField handles only commands sent to its own field editor, including VoiceOver.
private struct SearchInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let move: (Int) -> Void
    let chooseResult: () -> Void
    let cancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }
    func makeNSView(context: Context) -> NSTextField {
        let input = NSTextField()
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.usesSingleLineMode = true
        input.font = .systemFont(ofSize: 17)
        input.textColor = .white
        input.placeholderString = placeholder
        input.setAccessibilityLabel(placeholder)
        input.delegate = context.coordinator
        input.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
        DispatchQueue.main.async { [weak input] in input?.window?.makeFirstResponder(input) }
        return input
    }
    func updateNSView(_ input: NSTextField,context: Context) {
        context.coordinator.owner = self
        if input.stringValue != text { input.stringValue = text }
    }
    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: SearchInput
        init(owner:SearchInput) { self.owner = owner }
        func controlTextDidChange(_ event:Notification) {
            if let field = event.object as? NSTextField { owner.text = field.stringValue }
        }
        func control(_ control:NSControl, textView:NSTextView, doCommandBy selector:Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveDown(_:)): owner.move(1)
            case #selector(NSResponder.moveUp(_:)): owner.move(-1)
            case #selector(NSResponder.insertNewline(_:)): owner.chooseResult()
            case #selector(NSResponder.cancelOperation(_:)): owner.cancel()
            default: return false
            }
            return true
        }
    }
}

struct PaletteHit {
    var name: String
    var detail: String
    var symbol: String
    var run: @MainActor () -> Void
}

extension EdgeModel {
    func runPendingCommand() {
        guard let command=pendingCommand else {return}
        pendingCommand=nil
        guard fileSession==command.epoch,canUsePersonalUI,deskSheet==nil else {return}
        command.perform()
    }
    func results(_ query:String) -> [PaletteHit] {
        guard canUsePersonalUI else {return []}
        let words = query.prefix(160).split(whereSeparator:\.isWhitespace).map(String.init)
        var hits = [PaletteHit]()
        func add(_ name:String,_ info:String,_ symbol:String, aliases:String = "",_ perform:@escaping @MainActor () -> Void) {
            let all = name + " " + info + " " + aliases
            if hits.count < 90 && words.allSatisfy({ all.localizedStandardContains($0) }) {
                hits.append(PaletteHit(name:name,detail:info,symbol:symbol,run:perform))
            }
        }
        let action = l("Команда","Command")
        add(l("Продолжить работу","Resume work"),"⌘R","arrow.uturn.right",aliases:"вернуться продолжение следующий шаг continue resume context"){self.resumeWork()}
        add(l("Шрифт и знак","Type and mark"),action,"textformat",aliases:"кириллица шрифт логотип знак сфера матрица язык русский English font typeface matrix logo language"){self.showIdentity()}
        add(l("Switch to English","Перейти на русский"),"Русский / English","globe",aliases:"language switch язык English Russian"){self.prefs.language = self.ru ? .en:.ru}
        add(l("Автопрофили","App profiles"),action,"app.badge",aliases:"переключение приложений автоматически автопрофили профиль монтаж автоматизация work profiles switch automatic"){self.showProfiles()}
        add(l("Скрыть при показе экрана","Hide for screen sharing"),"⇧⌘D","rectangle.slash",
            aliases:"конфиденциальность режим демонстрация презентация показать экран share presentation privacy zoom"){self.requestPresentation()}
        add(l("Источники задач","Task sources"),action,"waveform.path",aliases:"статусы процессы Codex Claude Code FFmpeg render generation build"){self.showSources()}
        add(l("Редакторы","Editors"),action,"film",aliases:"монтаж Final Cut Pro FCP DaVinci Resolve Adobe Premiere Pro Figma"){self.openEditors()}
        add(l("Начало работы","Getting started"),action,"hand.wave",aliases:"знакомство обучение первые шаги tour welcome onboarding"){self.showWelcome()}
        add(l("Библиотека шаблонов","Template library"),"⌘T","books.vertical",
            aliases:"сценарии поделиться импорт экспорт план templates plans library share json"){self.openLibrary()}
        add(l("Новый проект","New project"),"⌘N","plus") { self.openDesk(.newProject) }
        add(title(.ai),"⌘I",Page.ai.icon,aliases:"сводка фоновые задачи AI-центр AI Center YSK Cloud USK Cloud background agents"){self.revealSummary()}
        add(l("Мини-панель задач","Task panel"),"⌘G","rectangle.on.rectangle",aliases:"фоновые задачи сводка background task panel") {
            if self.mayFloatActivity {self.background.showPanel?()} else {self.revealSummary()}
        }
        add(l("Повторить проект или сохранить в файл","Duplicate or save project to file"),action,"square.on.square",
            aliases:"выпуск сроки сдвинуть шаблон заметки резервная копия импорт экспорт восстановить файлы reuse transfer template backup json restore"){self.openProjectTransfer()}
        add(l("Временная полка","Temporary shelf"),action,"tray.full",aliases:"собрать файлы drop transfer drag yoink dropover ⌘Y"){self.openTransit()}
        add(l("План проектов","Project schedule"),action,"calendar",aliases:"календарь даты сроки дедлайны сегодня неделя deadline due calendar schedule agenda ics") {self.openAgenda()}
        add(l("Быстрая заметка","Quick note"),"⌘J","macwindow.on.rectangle") { self.onPad?() }
        add(l("Круговое меню","Orbit menu"),"⌘L","circle.hexagongrid") { self.onWheel?() }
        add(l("Взять цвет с экрана","Sample a color"),action,"eyedropper",aliases:"пипетка палитра color") { self.sampleColor() }
        add(l("Открыть полку","Open shelf"),action,"tray") {
            self.prefs.island = true
            if self.paused { self.togglePause() }
            self.showIslandPage(5)
            self.setExpanded(true)
            self.pinned = true
        }
        add(playTitle + " · " + text,l("Фокус","Focus"),"timer",aliases:"timer таймер") { self.startTimer() }
        if !project.pins.isEmpty {
            add(l("Открыть набор", "Open set"),project.title,"pin") { self.openDesk(.openPins) }
        }
        if project.shelf.count < 48 {
            add(l("Добавить файл или папку","Add file or folder"),action,"folder.badge.plus") { self.openDesk(); self.chooseFiles() }
            add(l("Добавить ссылку","Add link"),action,"link") { self.openDesk(.link) }
            add(l("Добавить фрагмент","Add snippet"),action,"text.quote",aliases:"сниппет") { self.openDesk(.snippet) }
        }
        add(l("Снег снизу вверх","Rising snow"),action,"snowflake") { self.risingSnow(toggle:true) }
        if !words.isEmpty {
            for style in PerimeterStyle.allCases where style != .progress {
                let names = switch style {
                case .frost: "зима снег снежинки новый год новогодний Рождество frost winter snowflakes christmas"
                case .garland: "зима новый год новогодний гирлянда огоньки Рождество lights garland christmas"
                case .copper: "перелив блик металл медь metallic copper"
                case .aurora: "перелив северное сияние aurora glow"
                case .meteors: "звезды звёзды метеоры stars meteors"
                case .progress: ""
                }
                let description=animating && tryOn==nil ? l("Примерить 20 с","Try for 20s"):title(.edges)
                let label=style.label(ru)+l(" по краям"," along the edges")
                add(label,description,style.symbol,aliases:names+" края по бокам экрана edges perimeter") {
                    self.previewEdges(style)
                }
            }
        }
        add(paused ? l("Вернуть эффекты","Show effects") : l("Скрыть эффекты","Hide effects"),action,"eye.slash") { self.togglePause() }
        add(l("Скопировать план","Copy checklist"),"Markdown","doc.on.doc") { self.copyText(self.project.checklist()) }
        for pane in MacPane.allCases {
            add(pane.name(ru),title(.mac),pane.icon,aliases:pane.keywords) {self.openMac(pane)}
        }
        add(l("Охлаждение Mac","Mac cooling"),title(.monitor),"fan",aliases:"вентилятор обороты нагрев thermal rpm fan effects") {
            self.page = .monitor;self.onOpen?()
        }
        add(l("Мышь и Dock","Mouse and Dock"),"YSKlanet Windows","computermouse",aliases:"процессы порты раскладка окна микшер звук mixer processes ports wheel zoom") {self.openArrangement()}
        for tool in WorkTool.allCases {
            add(tool.name(ru),title(.workbench),tool.symbol,aliases:tool.keywords) { self.openTool(tool) }
        }
        add(l("Серия файлов","Batch files"),title(.workbench),"doc.on.doc",aliases:"номер заменить названия файлы batch rename prefix") {
            self.work.clips.section=3;self.openTool(.files)
        }
        add(l("История копирования","Clipboard history"),title(.workbench),"doc.on.clipboard",aliases:"буфер обычный текст вставка clipboard paste plain") {
            self.work.clips.section=1;self.openTool(.files)
        }
        add(l("Инструменты на островке","Island tools"),"Dynamic Island","switch.2") {self.workIsland()}
        for p in projects.book.projects {
            add(p.title,l("Проект","Project"),"folder") { self.selectProject(p.id); self.page = .desk }
        }
        for p in projects.book.projects where hits.count < 90 {
            if !words.isEmpty && !p.memo.isEmpty && words.allSatisfy({ p.memo.localizedStandardContains($0) }) {
                add(l("Заметка","Note"),p.title,"note.text",aliases:p.memo) {
                    self.selectProject(p.id); self.page = .desk
                }
            }
            for file in p.shelf where hits.count < 90 {
                let info = file.kind == .web ? (CleanInput.web(file.content)?.host ?? "") + " · " + p.title : p.title
                add(file.title,info,file.kind.symbol,aliases:file.content) {
                    self.selectProject(p.id)
                    self.page = .desk
                    self.useMaterial(file)
                }
            }
            for task in p.steps where hits.count < 90 {
                add(task.title,p.title,task.done ? "checkmark.circle" : "circle") {
                    self.selectProject(p.id); self.page = .desk; self.highlight(task.id)
                }
            }
        }
        for page in Page.allCases where page != .ai {
            add(title(page),l("Раздел","Page"),page.icon) { self.page = page }
        }
        for theme in Theme.allCases {
            add(name(theme),l("Тема","Theme"),theme.icon) { self.choose(theme); self.page = .style }
        }
        for app in MacTool.allCases where app.installed {
            add(toolName(app),"macOS",app.symbol) { self.launch(app) }
        }
        return hits
    }
}

struct CommandPalette: View {
    let model: EdgeModel
    @State private var input = ""
    @State private var cursor = 0
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let matches = model.results(input)
        VStack(spacing:0) {
            HStack(spacing: 12) {
                Image(systemName:"magnifyingglass").font(.title3).foregroundStyle(model.skin.accent)
                SearchInput(text:$input,placeholder:model.l("Проект, задача, файл или команда", "Project, task, file or command")) { delta in
                    guard !matches.isEmpty else { return }
                    cursor = (cursor + delta + matches.count) % matches.count
                } chooseResult: {
                    if matches.indices.contains(cursor) { select(matches[cursor]) }
                } cancel: { dismiss() }
                Button("Esc") { dismiss() }.buttonStyle(EdgeButton())
            }.padding(17)
            Color.line.frame(height:1)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:1) {
                        if matches.isEmpty {
                            ContentUnavailableView.search(text:input)
                        }
                        ForEach(matches.indices,id:\.self) { i in
                            let match = matches[i]
                            Button { select(match) } label: {
                                HStack(spacing: 11) {
                                    Image(systemName:match.symbol).frame(width:22).foregroundStyle(i == cursor ? model.skin.accent : model.skin.muted)
                                    Text(match.name).lineLimit(1).font(.planet(14,500))
                                    Spacer(minLength:6)
                                    Text(match.detail).lineLimit(1).font(.planet(12,500)).foregroundStyle(model.skin.muted)
                                    if i == cursor { Image(systemName:"return").foregroundStyle(model.skin.accent) }
                                }.padding(.horizontal, 12).frame(height:37)
                                    .background(i == cursor ? Color(hex:0x1b3756) : .clear,in: RoundedRectangle(cornerRadius:7))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i).accessibilityAddTraits(i == cursor ? .isSelected : [])
                        }
                    }.padding(9)
                }.onChange(of:cursor) { _, i in reader.scrollTo(i) }
                    .onChange(of:input) { _,_ in cursor = 0; reader.scrollTo(0,anchor:.top) }
            }
        }.frame(width:555,height:406)
    }
    private func select(_ item: PaletteHit) {
        guard model.pendingCommand==nil,model.canUsePersonalUI else {return}
        model.pendingCommand=(model.fileSession,item.run)
        dismiss()
    }
}
