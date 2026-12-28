import AppKit

enum SettingsLink:String,CaseIterable {
    case battery="x-apple.systempreferences:com.apple.Battery-Settings.extension"
    case bluetooth="x-apple.systempreferences:com.apple.BluetoothSettings"
    case sound="x-apple.systempreferences:com.apple.Sound-Settings.extension"
    case mouse="x-apple.systempreferences:com.apple.Mouse-Settings.extension"
    case desktop="x-apple.systempreferences:com.apple.Desktop-Settings.extension"
    @MainActor
    func open(onFailure:@escaping @MainActor @Sendable ()->Void) {
        guard let address=URL(string:rawValue) else {onFailure();return}
        let app=URL(fileURLWithPath:"/System/Applications/System Settings.app",isDirectory:true)
        NSWorkspace.shared.open([address],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration()) { _,error in
            if error != nil {Task { @MainActor in onFailure() }}
        }
    }
}
