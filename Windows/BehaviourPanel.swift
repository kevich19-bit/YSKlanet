import SwiftUI

struct BehaviourPanel:View {
    let desk:ConsoleModel
    var body:some View {
        AdjustmentCard(desk:desk,pref:desk.ordering)
        AdjustmentCard(desk:desk,pref:desk.tracking)
        SleepAudioCard(desk:desk)
        DeskFootnote(value:desk.l("При недоступности параметра откройте «Системные настройки» → «Рабочий стол и Dock» → Mission Control или «Мышь» → «Дополнительно».",
                                "If a setting is unavailable, open System Settings → Desktop & Dock → Mission Control or Mouse → Advanced."))
    }
}

private struct AdjustmentCard:View {
    typealias StateValue=PreferenceChoice.State
    let desk:ConsoleModel
    let pref:SystemToggle
    private var mouse:Bool {pref.option == .tracking}
    @State private var term=AdjustmentTerm.trial
    @State private var notice=false
    @State private var request:ReversibleToggle?
    @State private var reverting=false
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    private var title:String {mouse ? l("Ускорение мыши","Mouse acceleration"):l("Порядок Spaces","Spaces order")}
    private var detail:String {
        if mouse {
            return l("Только для мыши. При остановке, сне или выходе приложение попытается вернуть прежний режим.",
                     "Mouse only. Stop, sleep or quit to request restoration of the original mode.")
        }
        return l("Сортировка рабочих столов по недавнему использованию. Dock может применить изменение при следующем входе. «Постоянно» сохранит его после выхода.",
                 "Sort desktops by recent use. Dock may apply this at next login. Choose Keep to make the change last.")
    }
    private func state(_ value:StateValue)->String {
        switch value {
        case .denied:l("Недоступно","Unavailable")
        case .unspecified:l("Как в macOS","System default")
        case .off:mouse ? l("С ускорением","Accelerated"):l("Фиксированный","Fixed order")
        case .on:mouse ? l("Линейный ход","Linear tracking"):l("По активности","Most recent")
        }
    }
    private var caption:String {
        if pref.session {return l("До выхода или сна","Until quit or sleep")}
        if pref.active {return l("Возврат через ","Restores in ")+desk.remaining(pref.until)}
        if pref.canRestore {return l("Было · ","Before · ")+(pref.undo.map {state($0.before)} ?? "—")}
        return ""
    }
    var body:some View {
        DeskSection(title:title) {
            DeskRow(title:pref.current.map(state) ?? l("Не проверено","Not checked"),
                    subtitle:caption) {
                if let before=pref.current,before != .denied {
                    if pref.canRestore {
                        Button(l("Вернуть…","Restore…")){reverting=true;request=pref.undo}
                            .buttonStyle(DeskAction(main:true))
                    } else if pref.undo==nil {
                        let after:StateValue=mouse ? (before == .on ? .off:.on):(before == .off ? .on:.off)
                        Picker(l("Срок","Duration"),selection:$term) {
                            ForEach(AdjustmentTerm.allCases.filter{$0.allowed(pref.option)}) {m in
                                Text(m.title(desk.ru)).tag(m)
                            }
                        }.labelsHidden().frame(width:119)
                        Button(state(after)+"…") {
                            reverting=false;request=ReversibleToggle(before:before,after:after)
                        }.buttonStyle(DeskAction(main:true))
                    }
                }
                Button(pref.current==nil ? l("Проверить","Check"):l("Обновить","Refresh")) {pref.refresh()}
                    .buttonStyle(DeskAction())
            }
            if pref.trial && pref.outcome == .changed {
                HStack {
                    Text(l("Оставить этот режим","Keep this setting")).font(.planet(12.5,625))
                    Spacer()
                    Button(AdjustmentTerm.medium.title(desk.ru)){pref.acceptTrial(.medium)}.buttonStyle(DeskAction())
                    Button(AdjustmentTerm.session.title(desk.ru)){pref.acceptTrial(.session)}.buttonStyle(DeskAction(main:true))
                }.padding(.bottom,10)
            }
            DeskDivider()
            HStack(alignment:.center,spacing:10) {
                DeskFootnote(value:detail)
                Button(mouse ? l("Мышь…","Mouse…"):l("Dock…","Dock…")) {
                    notice=false
                    (mouse ? SettingsLink.mouse:SettingsLink.desktop).open {notice=true}
                }.buttonStyle(DeskAction())
            }.padding(.vertical,13)
            if notice {
                DeskFootnote(value:l("Не удалось открыть «Системные настройки».","Couldn’t open System Settings."),warn:true).padding(.bottom,8)
            }
            if let message {
                DeskFootnote(value:message,warn:pref.outcome != .restored).padding(.bottom,12)
            }
        }
        .alert(title,isPresented:Binding(get:{request != nil},set:{if !$0 {request=nil}}),presenting:request) {plan in
            Button(l("Отмена","Cancel"),role:.cancel){}
            Button(reverting ? l("Вернуть","Restore"):l("Применить","Apply")) {
                if reverting {
                    if plan==pref.undo {pref.restore()}
                } else {pref.adjust(from:plan.before,to:plan.after,term:term)}
            }
        } message:{plan in
            let change=reverting ? state(plan.after)+" → "+state(plan.before):state(plan.before)+" → "+state(plan.after)
            let scope=reverting ? "":" · "+term.title(desk.ru)
            Text(change+scope+"\n\n"+detail)
        }
        .onAppear {
            #if !CONTROL_TESTS
            if pref.undo != nil {pref.refresh()}
            #endif
        }
    }
    private var message:String? {
        switch pref.outcome {
        case .external:l("Параметр изменился в macOS. Ничего не переписано.","This setting changed in macOS. The new value was preserved.")
        case .failed:l("Изменение не подтверждено. Проверьте параметр вручную.","Not confirmed. Check this setting manually.")
        case .unavailable:l("macOS не разрешила доступ или параметр управляется администратором.","Access is unavailable or managed by an administrator.")
        case .restored:l("Прежнее значение подтверждено.","The previous value was verified.")
        case .idle,.changed:
            if pref.awaitingRecovery {
                l("Осталась запись предыдущего сеанса. Проверьте параметр и верните прежнее значение.","An earlier session didn’t finish. Check the setting and restore the previous value.")
            } else {nil}
        }
    }
}
