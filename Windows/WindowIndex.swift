import AppKit
import ApplicationServices

@MainActor
enum WindowIndex {
    struct Entry: Identifiable {
        let id:Int
        let app:NSRunningApplication
        let element:AXUIElement
        let frame:CGRect
    }
    static func get(_ item:AXUIElement,_ key:String) -> CFTypeRef? {
        var result:CFTypeRef?
        guard AXUIElementCopyAttributeValue(item,key as CFString,&result) == .success else {return nil}
        return result
    }
    static func element(_ item:AXUIElement,_ key:String)->AXUIElement? {
        guard let value=get(item,key),CFGetTypeID(value)==AXUIElementGetTypeID() else {return nil}
        let result=value as! AXUIElement
        AXUIElementSetMessagingTimeout(result,0.12)
        return result
    }
    static func items(_ item:AXUIElement,key:String,limit:Int)->[AXUIElement] {
        var result:CFArray?
        guard AXUIElementCopyAttributeValues(item,key as CFString,0,limit,&result) == .success,
              let values=result as? [AXUIElement] else {return []}
        for v in values {AXUIElementSetMessagingTimeout(v,0.12)}
        return values
    }
    static func owner(_ item:AXUIElement)->NSRunningApplication? {
        var pid:pid_t=0
        guard AXUIElementGetPid(item,&pid) == .success, pid>1,
              let app=NSRunningApplication(processIdentifier:pid),
              !app.isTerminated,app != .current else {return nil}
        return app
    }
    static func regular(_ item:AXUIElement,_ app:NSRunningApplication)->Bool {
        app.activationPolicy == .regular && !app.isTerminated && !app.isHidden && app != .current
        && owner(item)==app && get(item,kAXRoleAttribute) as? String == kAXWindowRole
        && get(item,kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
        && get(item,kAXMinimizedAttribute) as? Bool == false
        && get(item,"AXFullScreen") as? Bool != true
    }
    static func list(_ app:NSRunningApplication,limit:Int=9)->[Entry] {
        guard AXIsProcessTrusted(),!app.isTerminated,app.activationPolicy == .regular,
              app != .current,!app.isHidden else {return []}
        let node=AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(node,0.12)
        let elements=items(node,key:kAXWindowsAttribute,limit:min(32,max(1,limit)))
        let start=ProcessInfo.processInfo.systemUptime
        var entries=[Entry]()
        for item in elements {
            if ProcessInfo.processInfo.systemUptime - start > 0.30 {break}
            guard regular(item,app),let frame=try? WindowMover.measure(item) else {continue}
            entries.append(Entry(id:entries.count,app:app,element:item,frame:frame))
        }
        return entries
    }
    static func hit(_ point:CGPoint)->AXUIElement? {
        guard AXIsProcessTrusted(),let primary=NSScreen.screens.first else {return nil}
        let root=AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(root,0.10)
        var found:AXUIElement?
        guard AXUIElementCopyElementAtPosition(root,Float(point.x),Float(primary.frame.maxY-point.y),&found) == .success,
              let found else {return nil}
        AXUIElementSetMessagingTimeout(found,0.10)
        return found
    }
    static func dockItem(_ item:AXUIElement) -> NSRunningApplication? {
        guard owner(item)?.bundleIdentifier == "com.apple.dock",
              get(item,kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole,
              let url = get(item,kAXURLAttribute) as? URL, url.isFileURL,
              url.pathExtension.lowercased()=="app" else {return nil}
        let matches=NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0 != .current &&
            $0.bundleURL?.standardizedFileURL == url.standardizedFileURL
        }
        return matches.first(where:{$0.isActive}) ?? matches.first
    }
    static func underPointer(_ item:AXUIElement)->Entry? {
        guard let app=owner(item),app.activationPolicy == .regular,
              let window=element(item,kAXWindowAttribute) ?? (get(item,kAXRoleAttribute) as? String == kAXWindowRole ? item : nil),
              regular(window,app),let frame=try? WindowMover.measure(window) else {return nil}
        return Entry(id:0,app:app,element:window,frame:frame)
    }
    @discardableResult
    static func raise(_ entry:Entry) -> Bool {
        guard AXIsProcessTrusted(),regular(entry.element,entry.app),
              AXUIElementPerformAction(entry.element,kAXRaiseAction as CFString) == .success else {return false}
        return entry.app.isActive || entry.app.activate()
    }
    static func cycle(_ app:NSRunningApplication) -> Bool {
        let windows=list(app,limit:24)
        guard windows.count>1 else {return false}
        // Taking the back window avoids oscillating between just two front windows.
        return raise(windows[windows.count-1])
    }
}

/// Some applications expose a native Zoom menu. Only the application's View
/// menu and its direct children are examined, never a document or its title.
@MainActor enum ZoomMenu {
    static func supports(_ app:NSRunningApplication)->Bool {
        guard let id=app.bundleIdentifier else {return false}
        return ZoomCommands.bundles.contains(id)
    }
    static func match(_ command:AXUIElement,in app:NSRunningApplication)->Bool? {
        guard let key=WindowIndex.get(command,kAXMenuItemCmdCharAttribute) as? String,
              let flags=WindowIndex.get(command,kAXMenuItemCmdModifiersAttribute) as? Int,
              let increase=ZoomCommands.shortcut(key,flags:flags),
              WindowIndex.owner(command)==app,
              WindowIndex.get(command,kAXEnabledAttribute) as? Bool == true,
              let label=WindowIndex.get(command,kAXTitleAttribute) as? String,
              ZoomCommands.title(label,increase:increase) else {return nil}
        return increase
    }
    static func commands(in app:NSRunningApplication)->[Bool:AXUIElement] {
        guard AXIsProcessTrusted(),supports(app),app.isActive,!app.isTerminated else {return [:]}
        let proc=AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(proc,0.065)
        guard let menu=WindowIndex.element(proc,kAXMenuBarAttribute) else {return [:]}
        let roots=WindowIndex.items(menu,key:kAXChildrenAttribute,limit:18)
        let start=ProcessInfo.processInfo.systemUptime
        var results=[Bool:AXUIElement]()
        for item in roots {
            if ProcessInfo.processInfo.systemUptime-start>0.20 {break}
            guard let name=WindowIndex.get(item,kAXTitleAttribute) as? String,
                  ZoomCommands.roots.contains(name),
                  let submenu=WindowIndex.items(item,key:kAXChildrenAttribute,limit:1).first else {continue}
            for command in WindowIndex.items(submenu,key:kAXChildrenAttribute,limit:75) {
                if ProcessInfo.processInfo.systemUptime-start>0.20 {break}
                if let direction=match(command,in:app) {results[direction]=command}
                if results.count==2 {return results}
            }
        }
        return results
    }
    static func perform(_ command:AXUIElement,in app:NSRunningApplication,increase:Bool)->Bool {
        guard AXIsProcessTrusted(),supports(app),app.isActive,!app.isTerminated,
              match(command,in:app)==increase,app.isActive else {return false}
        return AXUIElementPerformAction(command,kAXPressAction as CFString) == .success
    }
}

/// A button can only invoke the active app's native Back or Forward command.
/// Match the shortcut before looking at a command label. History entries, URLs
/// and document/window titles are not used; no keyboard events are generated.
@MainActor enum HistoryMenu {
    static func supports(_ bundle:String?)->Bool {
        guard let bundle else {return false}
        return ["com.apple.finder","com.apple.Safari","com.google.Chrome","org.mozilla.firefox",
                "com.microsoft.edgemac","com.brave.Browser"].contains(bundle)
    }
    static func root(_ name:String,finder:Bool)->Bool {
        finder ? ["Go","Переход"].contains(name):["History","История","Журнал","Go","Переход"].contains(name)
    }
    static func key(_ character:String?,code:Int?,modifiers:Int?,back:Bool)->Bool {
        guard modifiers==0 else {return false}
        // kVK_ANSI_LeftBracket and kVK_ANSI_RightBracket.
        if let code {return code==(back ? 33:30)}
        return character==(back ? "[":"]")
    }
    static func valid(_ label:String,back:Bool)->Bool {
        (back ? ["Back","Go Back","Назад"]:["Forward","Go Forward","Вперёд","Вперед"]).contains(label)
    }
    static func perform(_ app:NSRunningApplication,back:Bool)->Bool {
        guard supports(app.bundleIdentifier),app.isActive,!app.isTerminated,app.activationPolicy == .regular,
              app != .current,AXIsProcessTrusted() else {return false}
        let pid=app.processIdentifier
        let process=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(process,0.075)
        guard let menu=WindowIndex.element(process,kAXMenuBarAttribute),WindowIndex.owner(menu)==app else {return false}
        let start=ProcessInfo.processInfo.systemUptime
        for item in WindowIndex.items(menu,key:kAXChildrenAttribute,limit:18) {
            guard ProcessInfo.processInfo.systemUptime-start<0.24 else {return false}
            guard let title=WindowIndex.get(item,kAXTitleAttribute) as? String,
                  root(title,finder:app.bundleIdentifier=="com.apple.finder"),
                  let submenu=WindowIndex.items(item,key:kAXChildrenAttribute,limit:1).first else {continue}
            for command in WindowIndex.items(submenu,key:kAXChildrenAttribute,limit:12) {
                guard ProcessInfo.processInfo.systemUptime-start<0.24 else {return false}
                let code=WindowIndex.get(command,kAXMenuItemCmdVirtualKeyAttribute) as? Int
                let ch=code==nil ? WindowIndex.get(command,kAXMenuItemCmdCharAttribute) as? String:nil
                guard key(ch,code:code,modifiers:WindowIndex.get(command,kAXMenuItemCmdModifiersAttribute) as? Int,back:back),
                      WindowIndex.owner(command)==app,
                      WindowIndex.get(command,kAXRoleAttribute) as? String==kAXMenuItemRole,
                      WindowIndex.get(command,kAXEnabledAttribute) as? Bool==true,
                      let label=WindowIndex.get(command,kAXTitleAttribute) as? String,valid(label,back:back),
                      ProcessInfo.processInfo.systemUptime-start<0.3,
                      app.isActive,!app.isTerminated,NSRunningApplication(processIdentifier:pid)==app,
                      AXIsProcessTrusted() else {continue}
                return AXUIElementPerformAction(command,kAXPressAction as CFString) == .success
            }
        }
        return false
    }
}
