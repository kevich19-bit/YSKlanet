import SwiftUI
import AppKit

struct DocumentTool:View {
    let model:EdgeModel
    var clips:ClipDesk {model.work.clips}
    var section:Int {clips.section}
    @State private var askClear=false
    @State private var askStrip=false
    var body:some View {
        @Bindable var clips=clips
        Picker(model.l("Инструмент","Tool"),selection:$clips.section){
            Text(model.l("Текст","Text")).tag(0)
            Text(model.l("История","History")).tag(1)
            Text(model.l("Перенос и имя","Move and rename")).tag(2)
            Text(model.l("Серия","Batch")).tag(3)
        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:470)
        if section==0 {
            ToolHeading(name:model.l("Текст без оформления","Plain text"),
                        hint:model.l("Вставьте текст для очистки или напишите свой. Для сохранения укажите новое имя в Finder.",
                                     "Paste plain text or write your own. Choose a new file name when saving."))
            HStack(spacing:9) {
                Button {read()} label:{Label(model.l("Из буфера","Get clipboard text"),systemImage:"doc.on.clipboard")}
                    .buttonStyle(EdgeButton()).disabled(!clips.draft.isEmpty)
                Button(model.l("В заметку","To note")) {model.addToMemo(clips.draft)}.buttonStyle(EdgeButton()).disabled(clips.draft.isEmpty)
                Button(model.l("Копировать текст","Copy plain text")){model.copyText(clips.draft)}.buttonStyle(EdgeButton()).disabled(clips.draft.isEmpty)
                Spacer()
                FlatIcon(symbol:"trash",label:model.l("Очистить черновик","Clear draft")){askClear=true}.disabled(clips.draft.isEmpty)
            }
            TextEditor(text:Binding(get:{clips.draft},set:{ new in
                if new.utf8.count<=ClipDesk.maxBytes && !new.contains("\0") {clips.draft=new}
                else {model.flash(model.l("Предел черновика — 64 КиБ","Draft limit is 64 KiB"))}
            })).font(.planet(14,500)).scrollContentBackground(.hidden).padding(10).frame(height:187)
                .background(model.skin.rail.opacity(0.82),in:RoundedRectangle(cornerRadius:9))
                .overlay{RoundedRectangle(cornerRadius:9).stroke(Color.line)}
                .accessibilityLabel(model.l("Локальный черновик","Local draft"))
            HStack(spacing:14) {
                Menu(model.l("Изменить","Transform")) {
                    ForEach(DraftAction.allCases) {action in
                        Button(action.title(model.ru)) {
                            if let text=action.apply(clips.draft) {clips.replace(text)}
                            else {model.flash(model.l("Нет изменений или превышен лимит текста.","No change or text limit exceeded."))}
                        }
                    }
                }.fixedSize().disabled(clips.draft.isEmpty)
                Menu(model.l("Шаблоны","Templates")) {
                    ForEach(TextStarter.allCases) {template in
                        Button(template.name(model.ru)) {
                            clips.type=template.suffix
                            clips.replace(template.draft(model.project.title,ru:model.ru))
                        }
                    }
                }.fixedSize().disabled(!clips.draft.isEmpty)
                FlatIcon(symbol:"arrow.uturn.backward",label:model.l("Отменить обработку","Undo transformation")){
                    clips.undoDraft()
                }.disabled(clips.priorDraft==nil)
                Spacer(minLength:0)
                Text("\(clips.draft.split(whereSeparator:\.isWhitespace).count) "+model.l("слов","words"))
                    .font(.figures(12)).foregroundStyle(model.skin.muted)
            }
            HStack(spacing:12){
                Text(StudioFile.byteString(Int64(clips.draft.utf8.count))+" / 64 KiB").foregroundStyle(model.skin.muted).monospacedDigit()
                Spacer()
                Picker(model.l("Расширение","Extension"),selection:$clips.type) {
                    ForEach(["txt","md","srt","vtt"],id:\.self){Text("."+$0).tag($0)}
                }.labelsHidden().frame(width:84)
                Button(model.l("Создать файл…","New file…")){
                    model.saveAs(Data(clips.draft.utf8),name:"YSKlanet",ext:clips.type)
                }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(clips.draft.isEmpty)
            }.alert(model.l("Очистить черновик?","Clear draft?"),isPresented:$askClear){
                Button(model.l("Отмена","Cancel"),role:.cancel){}
                Button(model.l("Очистить","Clear"),role:.destructive){clips.replace("")}
            }
            ToolHint(value:model.l("В другом редакторе выделите текст и откройте «Службы» в меню программы. Найдите YSKlanet, чтобы убрать стиль, метки ссылки, повторы или собрать чек-лист. Этот черновик исчезнет при выходе.",
                                  "In another editor, select text and open Services in its application menu. Look for YSKlanet to clear formatting or link tracking, remove duplicate lines or make a checklist. This draft clears on quit."))
        } else if section==1 {
            ToolHeading(name:model.l("История YSKlanet","YSKlanet history"))
            HStack(spacing:8) {
                Button(model.l("Добавить из буфера","Collect clipboard")) {
                    let ok=clips.collect(.general)
                    model.flash(ok ? model.l("Текст добавлен","Text collected"):model.l("Текст недоступен или защищён","Protected or unavailable"))
                }.buttonStyle(EdgeButton()).disabled(!clips.remember)
                Button(model.l("Убрать стиль в буфере…","Strip clipboard formatting…")){
                    askStrip=true
                }.buttonStyle(EdgeButton())
                Spacer()
                Button(model.l("Забыть всё","Forget all")){clips.clearHistory()}.buttonStyle(EdgeButton()).disabled(clips.history.isEmpty)
            }.alert(model.l("Заменить содержимое буфера?","Replace clipboard content?"),isPresented:$askStrip){
                Button(model.l("Отмена","Cancel"),role:.cancel){}
                Button(model.l("Оставить текст","Keep plain text")){
                    let ok=clips.strip(.general)
                    model.flash(ok ? model.l("Можно вставить через ⌘V","Paste with ⌘V"):model.l("Текст недоступен или защищён","Protected or unavailable"))
                }
            } message: {Text(model.l("Останется только обычный текст текущего объекта. Оформление будет удалено.","Only plain text from the current item will remain. Formatting will be lost."))}
            if clips.remember && !clips.history.isEmpty {
                TextField(model.l("Поиск по истории","Filter history"),text:$clips.filter).textFieldStyle(.roundedBorder)
                    .onChange(of:clips.filter){_,s in if s.count>180 {clips.filter=String(s.prefix(180))}}
            }
            Block {
                SettingRow(icon:"clock.arrow.circlepath",title:model.l("Запоминать скопированное здесь","Remember copies made here"),
                           detail:model.l("До 20 текстов на 10 минут. Без сохранения на диск.","Up to 20 items for ten minutes. In memory only.")){
                    Toggle("",isOn:$clips.remember).labelsHidden().toggleStyle(.switch).accessibilityLabel(model.l("История","History"))
                }
            }
            ToolHint(value:model.l("История содержит копии из YSKlanet и текст, добавленный вручную. Буфер читается только по кнопке. Не добавляйте пароли. При сне история очищается.",
                                  "Copies from YSKlanet and manual imports only. Clipboard reads are user initiated. Never add passwords. Sleep clears the list."))
            ForEach(clips.matches) { record in
                HStack(spacing:12){
                    Text(String(record.content.prefix(180))).lineLimit(2).truncationMode(.tail)
                    Spacer(minLength:8)
                    Text(record.when,style:.time).foregroundStyle(model.skin.muted).font(.caption)
                    FlatIcon(symbol:"square.and.pencil",label:model.l("В черновик","Use as draft")){
                        clips.replace(record.content);clips.section=0
                    }.disabled(!clips.draft.isEmpty)
                    FlatIcon(symbol:"doc.on.doc",label:model.l("Скопировать","Copy")){model.copyText(record.content)}
                    FlatIcon(symbol:"xmark",label:model.l("Забыть","Forget")){clips.remove(record.id)}
                }
                Color.line.frame(height:1)
            }
        } else if section==2 {FileMoveTool(model:model)}
        else {BatchTool(model:model)}
    }
    private func read() {
        if !clips.getPlainText(from:.general){
            model.flash(model.l("Нет обычного текста до 64 КиБ либо копирование защищено.","No plain text under 64 KiB or the item is protected."))
        }
    }
}

private struct FileMoveTool:View {
    let model:EdgeModel
    var files:FileDesk {model.work.files}
    @State private var proposed:FileMove?
    var body:some View {
        @Bindable var files=files
        ToolHeading(name:model.l("Один файл","One file"),
                    hint:model.l("Укажите файл и папку назначения на том же диске. Для переименования выберите его текущую папку. Расширение сохраняется.",
                                 "Choose a file and a folder on the same volume. Select its existing folder to rename it. The extension stays the same."))
        if files.completed {
            ToolEntry(symbol:"checkmark.circle",title:model.l("Файл перемещён","Move completed"),subtitle:files.undo?.source.path,tint:.ice){
                Button(model.l("Вернуть","Undo")){files.revert()}.buttonStyle(EdgeButton(tint:model.skin.accent))
                Button(model.l("Готово","Done")){files.reset()}.buttonStyle(EdgeButton())
            }.background(model.skin.surface,in:RoundedRectangle(cornerRadius:11))
        } else {
            Block {
                ToolEntry(symbol:"doc",title:model.l("Исходный файл","Source"),subtitle:files.source?.url.path) {
                    Button(model.l("Выбрать файл…","Choose file…")){
                        model.selectLocal { files.select($0) }
                    }.buttonStyle(EdgeButton())
                }
                Rule()
                ToolEntry(symbol:"folder",title:model.l("Папка назначения","Destination"),subtitle:files.folder?.url.path) {
                    Button(model.l("Выбрать папку…","Choose folder…")){
                        model.selectLocal(folder:true) {files.selectFolder($0)}
                    }.buttonStyle(EdgeButton()).disabled(files.source==nil)
                }
                Rule()
                HStack(spacing:14){
                    Text(model.l("Новое имя","New name"))
                    TextField(model.l("Имя с расширением","Name and extension"),text:$files.name).textFieldStyle(.roundedBorder)
                        .onChange(of:files.name) {_,v in if v.count>240 {files.name=String(v.prefix(240))}}
                }.padding(16).disabled(files.source==nil)
            }
            HStack {
                Button(model.l("Сбросить","Reset")){files.reset()}.buttonStyle(EdgeButton())
                Spacer()
                Button(model.l("Проверить и переместить…","Review move…")){proposed=files.plan}
                    .buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(files.plan==nil)
            }
        }
        if files.failed {ToolHint(value:model.l("Операция не выполнена. Проверьте тип файла, доступ, изменение оригинала и занятое имя.",
                                              "Operation failed. Check file type, access, changes to the original and the destination name."),warning:true)}
        ToolHint(value:model.l("Только локальные документы и медиа. Существующие файлы не заменяются. Возврат доступен до нажатия «Готово», пока исходное имя свободно и файл не изменился.",
            "Only local documents and media. Existing files are never replaced. Undo lasts until Done if the original name stays available and the file is unchanged."))
            .alert(model.l("Изменить расположение оригинала?","Move the original file?"),isPresented:Binding(
                get:{proposed != nil},set:{if !$0 {proposed=nil}}),presenting:proposed) { move in
                    Button(model.l("Отмена","Cancel"),role:.cancel){}
                    Button(model.l("Переместить","Move")){files.commit(move)}
                } message: {move in Text(move.source.path+"\n↓\n"+move.destination.path)}
    }
}
