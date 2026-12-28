import Foundation

/// A critical write must finish before exit. A failed save always deserves a
/// warning, even if the user opted out of ordinary quit reminders.
enum ExitDecision:Equatable {
    case waitForFile, unsavedProject, confirmActivity, ready
    static func plan(writing:Bool,failedSave:Bool,confirm:Bool,active:Bool)->Self {
        if writing {return .waitForFile}
        if failedSave {return .unsavedProject}
        if confirm && active {return .confirmActivity}
        return .ready
    }
    static func askBeforeClose(enabled:Bool,recording:Bool,preview:Bool,camera:Bool)->Bool {
        enabled && (recording || preview || camera)
    }
}

extension EdgeModel {
    var mustFinishWrite:Bool {savingExports>0 || mac.writing || work.batch.writing || work.conversion.active || work.media.state == .exporting}
    /// Category labels only. The dialog must never reveal the contents of any draft.
    var quitNotes:[String] {
        var lines=[String]()
        if !taskDrafts.isEmpty {
            lines.append(l("Несохранённые строки «Новая задача» исчезнут.","Unsubmitted task drafts will be lost."))
        }
        if let sheet=deskSheet {
            switch sheet {
            case .palette,.openPins,.archive,.editors:break
            default:lines.append(l("Открытый диалог закроется. Сохраните изменения перед выходом.",
                                   "An open dialog will close. Save your changes first."))
            }
        }
        if !work.clips.draft.isEmpty || work.clips.priorDraft?.isEmpty==false {
            lines.append(l("Текстовый черновик в «Файлах» будет очищен.","The text draft in Files will be cleared."))
        }
        if !work.clips.history.isEmpty {
            lines.append(l("Временная история копий очистится.","Temporary copy history will be cleared."))
        }
        if work.files.undo != nil || work.batch.undo != nil {
            lines.append(l("Отмена последнего перемещения файлов станет недоступна.","The last file operation can no longer be undone here."))
        }
        if work.transit.active {lines.append(l("Временная полка очистится. Файлы останутся на месте.","The temporary shelf will clear. Original files stay in place."))}
        if !work.music.queue.isEmpty {lines.append(l("Очередь плеера очистится.","The playback queue will clear."))}
        if work.live.busy || mac.mirror.active || work.media.busy {
            lines.append(l("Просмотр, захват или обработка в YSKlanet завершатся.","Preview, capture or processing in YSKlanet will end."))
        }
        if work.media.hasUnexportedWork {
            lines.append(l("Несохранённые материалы в «Медиа» исчезнут.","Unsaved items in Media will be lost."))
        }
        if timer.phase == .running || (!rememberTimer && timer.phase == .paused) {
            lines.append(rememberTimer ? l("После запуска отсчёт останется на паузе.","The timer will reopen paused."):
                                         l("Отсчёт сбросится. Включите «Запоминать отсчёт», чтобы его сохранить.","The timer will reset. Turn on “Save timer on quit” to keep it."))
        }
        if isAwake {lines.append(l("Mac снова сможет заснуть автоматически.","Your Mac can sleep automatically again."))}
        if !background.reminders.isEmpty {lines.append(l("Напоминания мини-панели отменятся.","Task panel reminders will be cancelled."))}
        if work.exports.live || background.watched.contains(where:{$0.exited==nil}) {
            lines.append(l("Наблюдение за файлами и программами завершится. Сами программы продолжат работу.",
                           "File and app monitoring will stop. The other apps will keep running."))
        }
        if !ai.active.isEmpty {
            lines.append(l("YSKlanet перестанет показывать статусы до следующего запуска. Внешние задачи продолжат работу.",
                           "YSKlanet will stop showing updates until it reopens. External jobs keep running."))
        }
        return lines
    }
    var quitExplanation:String {
        guard canUsePersonalUI else {
            return l("При выходе очистятся временные данные скрытого сеанса. Внешние задачи продолжат работу.",
                     "Quitting clears temporary data from the hidden session. External jobs keep running.")
        }
        return quitNotes.joined(separator:"\n\n")
    }
    func mayConfirmExit(_ prior:Set<String>)->Bool {
        !mustFinishWrite && Set(quitNotes).isSubset(of:prior)
    }
    var exitPlan:ExitDecision {
        ExitDecision.plan(writing:mustFinishWrite,failedSave:projects.saveError,confirm:work.confirmQuit,
                          active:work.hasWork || !quitNotes.isEmpty)
    }
    var warnBeforeClose:Bool {
        ExitDecision.askBeforeClose(enabled:work.confirmQuit,recording:work.live.isRecording,
            preview:work.live.running || work.media.state == .capture,camera:mac.mirror.active)
    }
    func prepareExit() {
        creditFocus()
        checkpointTimer()
        projects.flush()
    }

    /// This path may be triggered by an untrusted lock notification. It can
    /// only revoke access. No caller-supplied payload or unlock is processed.
    func endPrivateSession() {
        overview.reset()
        fileSession=UUID()
        pendingCommand=nil
        tidyDrafts(clear:true)
        finderRequest=nil
        background.clear()
        projects.dropDeadlines()
        ai.dismissAlerts()
        ai.clearChanges()
        economy.suspend()
        setExpanded(false)
        prepareExit()
        work.suspend()
        work.keys.disable()
        mac.suspend()
    }
}
