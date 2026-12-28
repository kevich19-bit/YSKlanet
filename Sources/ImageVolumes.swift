import AppKit
import Foundation
import Observation

/// New volume names are suggestions, never proof that a file produced the
/// volume. Powerbox still requires a selection, inspect() still checks the app.
struct MountHint:Equatable,Sendable,Identifiable {
    let path:URL
    let volume:dev_t
    var id:URL {path}
    static func direct(_ url:URL)->Bool {
        let parts=url.pathComponents
        guard url.isFileURL,(url.host ?? "").isEmpty,url.standardizedFileURL.path==url.path,
              parts.count==3,parts[1]=="Volumes",!parts[2].hasPrefix("."),
              SoftwareReview.plain(parts[2],limit:200) else {return false}
        return true
    }
    static func inspect(_ url:URL)->Self? {
        guard direct(url),let metadata=LocalNode.at(url),metadata.folder,
              url.resolvingSymlinksInPath().path==url.path,SoftwareReview.onReadOnlyVolume(url),
              let info=try? url.resourceValues(forKeys:[.isHiddenKey,.volumeURLKey]),
              info.volume?.path==url.path,info.isHidden==false,DiskImageID.identify(url) != nil else {return nil}
        return Self(path:url,volume:metadata.volume)
    }
    var valid:Bool {Self.inspect(path)==self}
}

@MainActor @Observable
final class MountDiscovery {
    private(set) var choices=[MountHint]()
    private(set) var waiting=false
    @ObservationIgnored private var until:ContinuousClock.Instant = .now
    @ObservationIgnored private var monitor:NSObjectProtocol?
    @ObservationIgnored private var task:Task<Void,Never>?
    @ObservationIgnored private var request=UUID()
    func start() {
        clear()
        waiting=true
        until=ContinuousClock.now.advanced(by:.seconds(90))
        let epoch=request
        let center=NSWorkspace.shared.notificationCenter
        monitor=center.addObserver(forName:NSWorkspace.didMountNotification,object:nil,queue:.main) { [weak self] note in
            guard let url=note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else {return}
            MainActor.assumeIsolated {
                guard let self,self.request==epoch,self.waiting,ContinuousClock.now<self.until,
                      self.choices.count<3,let item=MountHint.inspect(url),!self.choices.contains(item) else {return}
                self.choices.append(item)
                if self.choices.count>=3 {self.end()}
            }
        }
        task=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(90))} catch {return}
            guard self?.request==epoch else {return}
            self?.end()
        }
    }
    private func end() {
        if let monitor {NSWorkspace.shared.notificationCenter.removeObserver(monitor)}
        monitor=nil;task?.cancel();task=nil;waiting=false
    }
    func clear() {request=UUID();end();choices=[]}
    isolated deinit {clear()}
}

/// Restrict ejection to the same read-only disk image that supplied the app.
/// Missing disk metadata is not a reason to unmount a physical device.
struct ImageEjection:Equatable,Sendable {
    let root:URL
    let device:dev_t
    let disk:DiskImageID
    static func inspect(_ app:ApplicationRecord)->Self? {
        guard app.mayInstall,let values=try? app.url.resourceValues(forKeys:[.volumeURLKey,.volumeIsEjectableKey]),
              let root=values.volume,MountHint.direct(root),values.volumeIsEjectable==true,
              LocalNode.at(app.url)==app.node,app.url.path.hasPrefix(root.path+"/"),
              let disk=DiskImageID.identify(root) else {return nil}
        return Self(root:root,device:app.node.volume,disk:disk)
    }
    func eject(_ source:ApplicationRecord)->Bool {
        guard Self.inspect(source)==self,!Task.isCancelled else {return false}
        do {try NSWorkspace.shared.unmountAndEjectDevice(at:root);return true}
        catch {return false}
    }
}
