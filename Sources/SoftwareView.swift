import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ApplicationLabView:View {
    let model:EdgeModel
    private var desk:SoftwareDesk {model.mac.software}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    @State private var comparison=false
    var body:some View {
        Picker(l("Программы","Software"),selection:$comparison) {
            Text(l("Образ и приложение","Disk image & app")).tag(false)
            Text(l("Проверить обновления","Check local updates")).tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:448)
            .disabled(desk.busy || desk.pending != nil || model.mac.updates.active)
            .onAppear{if model.mac.updates.total>0 {comparison=true}}
        if comparison {LocalUpdatePanel(model:model)}
        else {single}
    }
    @ViewBuilder private var single:some View {
        @Bindable var desk=desk
        HStack(spacing:10) {
            ToolHeading(name:l("Программы на Mac","Apps on this Mac"))
            Spacer()
            if !desk.busy && (desk.base != nil || desk.status != .idle) {
                Button(l("Сбросить","Reset")){desk.reset()}.buttonStyle(EdgeButton())
            }
            Button(l("Выбрать .app…","Choose .app…")){choose(false)}
                .buttonStyle(EdgeButton(tint:model.skin.accent,large:true)).disabled(desk.busy)
        }
        Block {
            ToolEntry(symbol:"externaldrive",title:l("Подключить образ DMG","Mount disk image"),
                subtitle:l("Выбор образа и подтверждение перед открытием в macOS.",
                           "Choose an image and confirm before macOS opens it."),tint:model.skin.accent) {
                Button(l("Выбрать DMG…","Choose DMG…")) {
                    model.selectPackage([.diskImage],title:l("Выбрать образ","Select image")){desk.imageSelected($0)}
                }.buttonStyle(EdgeButton()).disabled(desk.busy || desk.receipt != nil)
            }
        }
        if desk.discovery.waiting || !desk.discovery.choices.isEmpty {
            Block {
                SettingRow(icon:"externaldrive.badge.checkmark",title:l("Недавно подключено","Recently mounted"),
                           detail:l("Том мог подключиться отдельно. Сверьте его имя перед выбором .app.",
                                    "A volume could be unrelated. Confirm its name before selecting an app.")) {
                    Button(l("Закрыть","Dismiss")){desk.discovery.clear()}.buttonStyle(EdgeButton())
                }
                ForEach(desk.discovery.choices) {hint in
                    Rule()
                    SettingRow(icon:"externaldrive",title:hint.path.lastPathComponent) {
                        Button(l("Выбрать .app…","Choose .app…")) {
                            guard hint.valid else {desk.discovery.clear();return}
                            model.selectPackage([.applicationBundle],title:l("Проверить","Inspect"),directory:hint.path) {
                                desk.inspect($0)
                            }
                        }.buttonStyle(EdgeButton()).disabled(desk.busy)
                    }
                }
            }
        }
        if desk.status != .idle {
            HStack(spacing:12) {
                if desk.busy {ProgressView().controlSize(.small)}
                ToolHint(value:note,warning:[.invalid,.failed,.blocked,.review,.exists,.exchangeFailed,.exchangeReview,.ejectFailed].contains(desk.status))
                if let path=desk.installed {
                    Button(l("В Finder","Reveal")) {NSWorkspace.shared.activateFileViewerSelecting([path])}.buttonStyle(EdgeButton())
                }
            }
        }
        if let image=desk.ejectable,desk.status == .placed || desk.status == .ejectFailed {
            Block {
                SettingRow(icon:"eject",title:image.root.lastPathComponent,
                          detail:l("Образ только для чтения. Файл DMG останется на месте.",
                                   "Read-only image. The DMG file will be kept.")) {
                    Button(l("Извлечь…","Eject…")){desk.askToEject()}.buttonStyle(EdgeButton())
                }
            }
        }
        if desk.status == .placed && desk.ejectable==nil || desk.status == .ejectFailed {
            ToolHint(value:l("Для извлечения образа нажмите ⏏ рядом с ним в Finder. Исходный файл DMG сохранён.",
                             "Use ⏏ next to the volume in Finder. The original DMG file is kept."))
        }
        if let archive=desk.archive {
            Block {
                SettingRow(icon:"archivebox",title:l("Сохранённая копия","Preserved copy"),
                           detail:archive.path) {
                    Button(l("Показать","Reveal")) {
                        NSWorkspace.shared.activateFileViewerSelecting([archive])
                    }.buttonStyle(EdgeButton())
                    if let saved=desk.receipt {
                        Button(l("Вернуть ","Restore ")+saved.saved.version+"…") {desk.askToRestore()}
                            .buttonStyle(EdgeButton()).disabled(desk.busy)
                    }
                }
            }
        }
        if let app=desk.base {
            appCard(app,compared:false)
            if let other=desk.candidate {
                appCard(other,compared:true)
                HStack(spacing:12) {
                    Image(systemName:"arrow.left.arrow.right").foregroundStyle(model.skin.accent)
                    Text(difference(app.comparison(with:other))).font(.planet(14,650)).fixedSize(horizontal:false,vertical:true)
                }
                if AppUpgrade.offered(app,other) {
                    Block {
                        SettingRow(icon:"arrow.triangle.2.circlepath",title:l("Обновить с резервной копией","Update with a saved copy"),
                              detail:l("Закройте приложение. Подтвердите личную папку «Программы» с исходной версией.",
                                       "Quit the app. Confirm your Applications folder with the installed version.")) {
                            Button(l("Обновить…","Update…")) {
                                model.selectLocal(folder:true,directory:app.url.deletingLastPathComponent()){desk.chooseUpgrade($0)}
                            }.buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(desk.busy)
                        }
                    }
                } else if app.comparison(with:other) == .newer {
                    ToolHint(value:l("Для установки нужны две нотарифицированные копии одного имени. Первая в личной папке «Программы», вторая на образе только для чтения.",
                                     "To update, choose two notarized copies with the same filename. First, the one in your Applications folder, then a newer one on a read-only image."))
                }
            }
            if app.mayInstall {
                Block {
                    SettingRow(icon:"tray.and.arrow.down",title:l("Копия с образа","Copy from mounted image"),
                        detail:l("Только папка Applications. Без замены и запуска.","Applications folder only. No replacement or launch.")) {
                        Button(l("Установить…","Install…")) {
                            model.selectLocal(folder:true) {desk.destination($0)}
                        }.buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(desk.busy)
                    }
                }
            } else if app.mayRemove && desk.receipt==nil {
                Block {
                    SettingRow(icon:"trash",title:l("Убрать приложение","Remove application"),
                        detail:l("В Корзину отправится только пакет. Настройки останутся.",
                                 "Only the bundle goes to Trash. Settings stay in place.")) {
                        Button(l("Удалить…","Remove…")) {desk.askToTrash()}
                            .buttonStyle(EdgeButton()).disabled(desk.busy)
                    }
                }
            } else if desk.receipt==nil {
                ToolHint(value:l("Для этой программы доступны просмотр и сравнение. Для установки выберите нотарифицированное приложение на подключённом локальном томе только для чтения.",
                    "Inspection and comparison only. To install, choose a notarized app on a read-only local mounted volume."))
            }
        } else if !desk.busy && desk.removed==nil {
            steps
        }
        if let source=desk.base ?? desk.removed,source.mayRemove,desk.receipt==nil,FootprintKind.safeIdentifier(source.identifier) {
            FootprintView(model:model,app:source).id(source.identifier)
        }
        ToolHint(value:l("Проверка локальная. YSKlanet не отправляет список приложений, не отключает карантин, не открывает установленную копию и не запрашивает пароль администратора. Убедитесь, что доверяете источнику файла.",
                         "Local checks only. YSKlanet never uploads the app list, clears quarantine, opens an installed copy or asks for an administrator password. Use a source you trust."))
        .alert(item:$desk.pending){request in
            let action=request.action
            let title:String,detail:String,button:String
            switch action {
            case .mount(let url,_):
                title=l("Открыть образ в macOS?","Open this image in macOS?")
                button=l("Подключить","Mount")
                detail=url.lastPathComponent+"\n"+l("Содержимое образа не проверено. Подключайте только знакомые файлы.",
                                                     "Image contents have not been verified. Only mount trusted files.")
            case .install(let app,let path):
                title=l("Скопировать проверенную программу?","Copy the verified app?")
                button=l("Скопировать","Copy")
                detail=[app.title+" "+app.version,app.identifier,app.team ?? "",path.root.path].joined(separator:"\n")
            case .upgrade(let plan):
                title=l("Обновить и сохранить прежнюю версию?","Update and preserve the previous version?")
                button=l("Обновить","Update")
                detail=[plan.current.title+" · "+plan.current.version+" → "+plan.offer.version,
                        plan.current.identifier,plan.current.team ?? "",plan.current.url.path,
                        l("Прежняя версия останется в папке YSKlanet Backup рядом. Автозапуска нет.",
                          "The old version stays in a YSKlanet Backup folder beside the installation. No auto-launch.")].joined(separator:"\n")
            case .rollback(let report):
                title=l("Вернуть сохранённую версию?","Restore the saved version?")
                button=l("Вернуть","Restore")
                detail=[report.installed.title+" · "+report.installed.version+" → "+report.saved.version,
                        report.saved.identifier,report.saved.url.path,
                        l("Более новая версия займёт место резервной копии. Данные не откатываются.",
                          "The newer version takes the place of the backup. App data is not reverted.")].joined(separator:"\n")
            case .eject(let app,let image):
                title=l("Извлечь образ?","Eject this disk image?")
                button=l("Извлечь","Eject")
                detail=[image.root.path,app.title,l("Закройте открытые с этого тома файлы.","Close files opened from this volume.")].joined(separator:"\n")
            case .cache(let app,let item):
                title=l("Убрать кэш в Корзину?","Move the cache to Trash?")
                button=l("В Корзину","Move to Trash")
                detail=[app.title,app.identifier,item.folder.root.path,StudioFile.byteString(item.size),
                        l("Действие затронет всю выбранную папку кэша. Проверьте её содержимое.",
                          "This moves the entire selected cache folder. Review its contents first.")].joined(separator:"\n")
            case .trash(let app):
                title=l("Переместить программу в Корзину?","Move the app to Trash?")
                button=l("В Корзину","Move to Trash")
                detail=[app.title+" "+app.version,app.identifier,app.url.path,
                         l("Документы и настройки сохранятся.","Documents and settings are kept.")].joined(separator:"\n")
            }
            let run={desk.commit(request)}
            let primary:Alert.Button
            if case .trash=action {primary = .destructive(Text(button),action:run)}
            else if case .cache=action {primary = .destructive(Text(button),action:run)}
            else {primary = .default(Text(button),action:run)}
            return Alert(title:Text(title),message:Text(detail),primaryButton:primary,
                         secondaryButton:.cancel(Text(l("Отмена","Cancel"))){desk.cancel(request)})
        }
    }
    private func choose(_ second:Bool) {
        model.selectPackage([.applicationBundle],title:l("Проверить","Inspect")){desk.inspect($0,second:second)}
    }
    private func appCard(_ app:ApplicationRecord,compared:Bool)->some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:12) {
                Image(systemName:"app.dashed").font(.system(size:20)).foregroundStyle(model.skin.accent)
                Text(app.title).font(.planet(17,725)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(app.version+"  ·  "+app.build).font(.figures(13,600)).lineLimit(1).minimumScaleFactor(0.8)
                FlatIcon(symbol:"folder",label:l("Показать","Reveal")) {NSWorkspace.shared.activateFileViewerSelecting([app.url])}
            }
            Text(app.identifier+(app.team.map{"    ·    "+$0} ?? "")).font(.figures(12)).lineLimit(2)
                .foregroundStyle(model.skin.muted).textSelection(.enabled)
            HStack(spacing:11) {
                Label(app.trust.name(model.ru),systemImage:app.trust.trustedPublisher || app.trust == .apple ?
                      "checkmark.shield":"questionmark.diamond")
                    .font(.planet(12.5,600)).fixedSize(horizontal:false,vertical:true)
                Spacer()
                if !compared {
                    Button(l("Сравнить с .app…","Compare .app…")){choose(true)}
                        .buttonStyle(EdgeButton()).disabled(desk.busy || desk.receipt != nil)
                }
            }
        }.padding(16).background(model.skin.surface,in:RoundedRectangle(cornerRadius:13))
    }
    private var steps:some View {
        Block {
            ToolEntry(symbol:"checkmark.shield",title:l("Сверить подпись","Inspect signature"),
                subtitle:l("Выберите .app для проверки версии, идентификатора и команды разработчика.",
                           "Choose an app to inspect its version, identifier and developer team."),tint:model.skin.accent) {}
            Rule()
            ToolEntry(symbol:"arrow.triangle.2.circlepath",title:l("Сравнить обновление","Compare an update"),
                subtitle:l("Выберите установленную программу, затем скачанную копию. Сравнение без интернета.",
                           "Choose the installed app, then a downloaded copy. Compare offline."),tint:model.skin.accent) {}
            Rule()
            ToolEntry(symbol:"tray.and.arrow.down",title:l("Установить с образа","Install from disk image"),
                subtitle:l("Подключите DMG, выберите на нём .app и укажите папку Applications.",
                           "Mount the image, select its app, then choose an Applications folder."),tint:model.skin.accent) {}
            Rule()
            ToolEntry(symbol:"trash",title:l("Убрать из Applications","Remove from Applications"),
                subtitle:l("Закройте приложение. Выберите принадлежащую вам стороннюю программу.",
                           "Quit the app, then select a third-party app owned by your account."),tint:model.skin.accent) {}
        }
    }
    private var note:String {
        switch desk.status {
        case .idle:""
        case .reading:l("Проверяем подпись, версии и вложенные компоненты…","Checking code, versions and nested components…")
        case .mounting:l("Передаём образ системной программе…","Passing the image to macOS…")
        case .mounted:l("Запрос передан. После подключения выберите .app на томе в Finder.",
                        "Request sent. Once mounted, choose its app in Finder.")
        case .invalid:l("Не удалось прочитать пакет или образ. Проверьте формат и доступ.","Could not read the app or image. Check file and access.")
        case .copying:l("Копируем и повторно проверяем подпись…","Copying and verifying the signature again…")
        case .placed:l("Проверенная копия установлена. Запустите её в Finder.","Verified copy installed. Open it from Finder.")
        case .exists:l("В папке уже есть объект с этим именем.","The destination already contains this name.")
        case .blocked:l("Операция остановлена. Проверьте подпись, том и папку. Закройте приложение перед удалением.",
                        "Operation blocked. Check the signature, volume and folder. Quit before removing.")
        case .failed:l("Операция не завершена. Проверьте папку, права и свободное место.","Could not complete. Check the folder, permissions and disk space.")
        case .review:l("Файл размещён, но итоговая проверка не пройдена. Не запускайте его.",
                       "The copy was placed but did not pass the final check. Do not run it.")
        case .removing:l("Проверяем и перемещаем программу в Корзину…","Verifying and moving the app to Trash…")
        case .removed:l("Программа в Корзине. Для восстановления используйте Finder.","The app is in Trash. Use Finder to restore it.")
        case .updated:l("Обновлено. Пока открыта эта проверка, можно вернуть сохранённую версию.",
                        "Updated. Restore the saved version during this review.")
        case .restored:l("Прежняя версия возвращена. Новая сохранена рядом.","Previous version restored. Newer copy preserved.")
        case .exchangeFailed:l("Замена не выполнена. Закройте приложение и проверьте доступ. В папке подготовки могут остаться файлы.",
                               "No exchange. Quit the app and check access. The staging folder may contain files.")
        case .exchangeReview:l("После обмена результат не подтверждён. До проверки обеих копий не запускайте программу.",
                               "Post-exchange verification failed. Check both copies before opening either.")
        case .ejecting:l("Извлекаем проверенный образ…","Ejecting the verified disk image…")
        case .ejected:l("Образ извлечён. Файл сохранён.","Image ejected. DMG retained.")
        case .ejectFailed:l("Не удалось извлечь. Закройте открытые файлы и проверьте том в Finder.","Ejection failed. Close files and check the volume in Finder.")
        }
    }
    private func difference(_ result:ApplicationRecord.Difference)->String {
        switch result {
        case .unrelated:l("У программ разные идентификаторы.","Different application identifiers.")
        case .unverified:l("Не удалось подтвердить общего издателя и канал поставки.","Could not match the publisher and distribution channel.")
        case .notComparable:l("У версий нестандартный формат. Сравните их вручную.","Non-numeric versions. Compare manually.")
        case .same:l("Номер версии и сборки совпадают.","Version and build numbers match.")
        case .newer:l("Вторая копия новее. Идентификатор и команда совпадают.","The second app is newer. Identifier and team match.")
        case .older:l("Вторая копия старее.","The second app is older.")
        }
    }
}
