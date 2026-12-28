import SwiftUI

extension EdgeModel {
    var readyForSnapshot:Bool {
        running && !mac.cleaning.active && !prefs.hideIslandContent && deskSheet==nil &&
        !work.live.busy && !work.media.busy && !work.conversion.active && !mac.mirror.active
    }
}

struct SessionShortcut:View {
    let model:EdgeModel
    let key:HotPanel
    var unsupported=false
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var name:String {
        switch key.purpose {
        case .quietInput:l("Только отключение входа","Mute default input only")
        case .chooseWindow:l("Выбор окна для снимка","Pick a window to capture")
        case .switcher:l("Панель окон","Window panel")
        }
    }
    private var detail:String {
        if key.unavailable {return l("Сочетание занято или недоступно.","Shortcut unavailable or in use.")}
        if unsupported {return l("Системный вход не поддерживает отключение.","Mute is not available on the default input.")}
        switch key.purpose {
        case .quietInput:
            return l("До блокировки, сна или выхода. Включение только по подтверждению.",
                     "Until lock, sleep or quit. Unmute requires confirmation.")
        case .chooseWindow:
            return l("До блокировки, сна или выхода. Укажите окно в панели macOS.",
                     "Until lock, sleep or quit. Select one window in the macOS picker.")
        case .switcher:return l("До блокировки, сна или выхода.","Until lock, sleep or quit.")
        }
    }
    var body:some View {
        Block {
            SettingRow(icon:"keyboard",title:name+"   "+key.purpose.label,detail:detail){
                Toggle("",isOn:Binding(get:{key.registered},set:{want in
                    if want && !model.suspended && !unsupported {key.enable()} else {key.disable()}
                })).labelsHidden().toggleStyle(.switch).disabled(unsupported && !key.registered)
                    .accessibilityLabel(name+" "+key.purpose.label)
            }
        }
    }
}
