import AppKit
import ApplicationServices

// Frame writes are limited to standard windows. No window titles or document contents.
@MainActor
final class WindowMover {
    enum Failure:Error { case noPermission, notAvailable, fixed, blocked, lost }
    struct Change {
        let owner:NSRunningApplication
        let window:AXUIElement
        let original:CGRect
    }
    private var last: Change?
    var canUndo:Bool { last != nil }
    var trusted:Bool { AXIsProcessTrusted() }
    func showPermissionPrompt() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    private func read(_ item:AXUIElement,_ key:String) -> CFTypeRef? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(item,key as CFString,&value) == .success else { return nil }
        return value
    }
    func capture(_ selected:NSRunningApplication,specific:AXUIElement?=nil) throws -> Change {
        guard trusted else { throw Failure.noPermission }
        guard !selected.isTerminated, selected.activationPolicy == .regular, selected != .current,
              selected.processIdentifier > 1, !selected.isHidden else { throw Failure.notAvailable }
        let app = AXUIElementCreateApplication(selected.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.35)
        guard let raw = specific ?? read(app,kAXFocusedWindowAttribute) ?? read(app,kAXMainWindowAttribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { throw Failure.notAvailable }
        let window = raw as! AXUIElement
        AXUIElementSetMessagingTimeout(window,0.35)
        var pid:pid_t = 0
        guard AXUIElementGetPid(window,&pid) == .success, pid == selected.processIdentifier,
              read(window,kAXRoleAttribute) as? String == kAXWindowRole,
              (read(window,kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole,
              read(window,"AXFullScreen") as? Bool != true,
              read(window,kAXMinimizedAttribute) as? Bool != true else { throw Failure.fixed }
        var allowed:DarwinBoolean = false
        for key in [kAXPositionAttribute,kAXSizeAttribute] {
            guard AXUIElementIsAttributeSettable(window,key as CFString,&allowed) == .success, allowed.boolValue
            else {throw Failure.fixed}
        }
        let frame = try Self.measure(window)
        return Change(owner:selected,window:window,original:frame)
    }
    static func measure(_ window:AXUIElement) throws -> CGRect {
        let read = WindowIndex.get
        guard let p = read(window,kAXPositionAttribute), let s = read(window,kAXSizeAttribute),
              CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else { throw Failure.notAvailable }
        var point=CGPoint.zero
        var size=CGSize.zero
        guard AXValueGetValue(p as! AXValue,.cgPoint,&point), AXValueGetValue(s as! AXValue,.cgSize,&size),
              size.width>0,size.height>0, size.width<=100_000,size.height<=100_000, size.width.isFinite,size.height.isFinite,
              point.x.isFinite,point.y.isFinite else { throw Failure.notAvailable }
        return CGRect(origin:point,size:size)
    }
    func set(_ target:Change, to rect:CGRect) throws {
        var pid:pid_t=0
        guard trusted,WindowIndex.regular(target.window,target.owner),
              AXUIElementGetPid(target.window,&pid) == .success, pid == target.owner.processIdentifier,
              read(target.window,"AXFullScreen") as? Bool != true else { throw Failure.lost }
        var size=rect.size, point=rect.origin
        guard let p = AXValueCreate(.cgPoint,&point), let s=AXValueCreate(.cgSize,&size) else { throw Failure.blocked }
        _ = AXUIElementSetAttributeValue(target.window,kAXSizeAttribute as CFString,s)
        guard AXUIElementSetAttributeValue(target.window,kAXPositionAttribute as CFString,p) == .success,
              AXUIElementSetAttributeValue(target.window,kAXSizeAttribute as CFString,s) == .success
        else { throw Failure.blocked }
    }
    func move(_ selected:NSRunningApplication, destination:NSScreen, layout:WindowLayout, gap:CGFloat,specific:AXUIElement?=nil) throws -> Bool {
        guard let primary=NSScreen.screens.first, NSScreen.screens.contains(destination) else {throw Failure.lost}
        let before=try capture(selected,specific:specific)
        let desired=WindowLayout.flip(layout.frame(in:destination.visibleFrame,gap:gap),primaryTop:primary.frame.maxY)
        last=before
        do {
            try set(before,to:desired)
            let actual=try Self.measure(before.window)
            return zip([actual.minX,actual.minY,actual.width,actual.height],
                       [desired.minX,desired.minY,desired.width,desired.height]).allSatisfy{ abs($0 - $1) <= 3 }
        } catch {
            try? set(before,to:before.original)
            throw error
        }
    }
    func undo() throws {
        guard let last,let primary=NSScreen.screens.first else {throw Failure.lost}
        let appFrame=WindowLayout.flip(last.original,primaryTop:primary.frame.maxY)
        guard NSScreen.screens.contains(where:{$0.visibleFrame.intersection(appFrame).width > 64 &&
            $0.visibleFrame.intersection(appFrame).height > 40}) else {throw Failure.lost}
        try set(last,to:last.original)
        self.last = nil
    }
}
