import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Observation

/// An ephemeral Powerbox selection. Do not retain, restore, or accept these
/// bundles via an external URL handler.
@MainActor final class SessionSelection {
    let url:URL
    private var active=false
    init(_ url:URL) {self.url=url;active=url.startAccessingSecurityScopedResource()}
    func close() {
        if active {url.stopAccessingSecurityScopedResource();active=false}
    }
    isolated deinit {close()}
}

extension EdgeModel {
    func selectPackage(_ types:[UTType],title:String,directory:URL?=nil,then:@escaping @MainActor (SessionSelection)->Void) {
        guard !suspended else {return}
        let epoch=fileSession
        let picker=filePicker()
        picker.prompt=title
        if let directory {picker.directoryURL=directory}
        picker.allowsMultipleSelection=false
        picker.canChooseDirectories=false
        picker.allowedContentTypes=types
        picker.treatsFilePackagesAsDirectories=false
        picker.begin { [weak self] result in
            guard let self,!suspended,fileSession==epoch,result == .OK,let url=picker.url,url.isFileURL,
                  (url.host ?? "").isEmpty,!url.path.hasPrefix("/Network/") else {return}
            then(SessionSelection(url))
        }
    }
}

@Observable @MainActor
final class SoftwareDesk {
    enum Action:Equatable {
        case mount(URL,LocalNode)
        case install(ApplicationRecord,FolderIdentity)
        case trash(ApplicationRecord)
        case eject(ApplicationRecord,ImageEjection)
        case upgrade(AppUpgrade)
        case rollback(AppUpgrade.Receipt)
        case cache(ApplicationRecord,Footprint)
    }
    struct Request:Identifiable,Equatable {
        let id=UUID()
        let action:Action
    }
    enum Status {
        case idle,reading,mounting,mounted,invalid,copying,placed,exists,blocked,failed,review,removing,removed,ejecting,ejected,ejectFailed,updated,restored,exchangeFailed,exchangeReview
    }
    private(set) var base:ApplicationRecord?
    private(set) var candidate:ApplicationRecord?
    private(set) var status=Status.idle
    private(set) var installed:URL?
    let discovery=MountDiscovery()
    private(set) var ejectable:ImageEjection?
    private(set) var receipt:AppUpgrade.Receipt?
    private(set) var removed:ApplicationRecord?
    let footprint=FootprintDesk()
    private(set) var archive:URL?
    // SwiftUI may clear the alert binding before its button callback. Keep
    // one issued request independent of that binding until used or revoked.
    var pending:Request?
    @ObservationIgnored private var issued:Request?
    func ask(_ action:Action) {
        guard !busy else {return}
        let request=Request(action:action)
        issued=request
        pending=request
    }
    @ObservationIgnored private var image:SessionSelection?
    @ObservationIgnored private var sample:SessionSelection?
    @ObservationIgnored private var compared:SessionSelection?
    @ObservationIgnored private var target:LocalAccess?
    @ObservationIgnored private var task:Task<Void,Never>?
    @ObservationIgnored private var ticket:UInt64=0
    private(set) var outstanding=false
    var busy:Bool {
        switch status {case .reading,.mounting,.copying,.removing,.ejecting:true;default:outstanding || footprint.busy}
    }
    var writing:Bool {outstanding || footprint.outstanding}
    func inspect(_ grant:SessionSelection,second:Bool=false) {
        guard !busy,!second || base != nil else {grant.close();return}
        if second {
            guard receipt==nil else {grant.close();return}
            compared?.close();compared=grant;candidate=nil
        }
        else {reset();sample=grant}
        let next=grant.url
        let epoch=ticket
        status = .reading
        task=Task { [weak self] in
            let worker=Task.detached(priority:.utility){SoftwareReview.inspect(next)}
            let result=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard let self,!Task.isCancelled,epoch==ticket else {return}
            if second {candidate=result}
            else {base=result}
            status=result==nil ? .invalid:.idle
            task=nil
        }
    }
    func imageSelected(_ file:SessionSelection) {
        guard !busy,receipt==nil,let node=SoftwareReview.diskImage(file.url) else {file.close();status = .invalid;return}
        discovery.clear()
        image?.close();image=file
        ask(.mount(file.url,node))
    }
    func destination(_ folder:LocalAccess) {
        guard !busy,let base,base.mayInstall,let targetFolder=FolderIdentity(folder.url),
              SoftwareReview.appDirectory(targetFolder.root) else {folder.close();status = .blocked;return}
        target?.close();target=folder
        ask(.install(base,targetFolder))
    }
    func chooseUpgrade(_ folder:LocalAccess) {
        guard !busy,let base,let candidate,receipt==nil,AppUpgrade.offered(base,candidate),
              let parent=FolderIdentity(folder.url),AppUpgrade.home(parent.root),
              parent.directChild(base.url),parent.node.owner==getuid() else {
            folder.close();status = .blocked;return
        }
        target?.close();target=folder
        ask(.upgrade(AppUpgrade(current:base,offer:candidate,folder:parent)))
    }
    func askToRestore() {
        guard !busy,let receipt,base==receipt.installed else {return}
        ask(.rollback(receipt))
    }
    func askToEject() {
        guard !busy,let base,let ejectable,status == .placed || status == .ejectFailed else {return}
        ask(.eject(base,ejectable))
    }
    func askToTrash() {
        guard let base,base.mayRemove,!busy else {return}
        ask(.trash(base))
    }
    func cancel(_ request:Request) {
        guard request==issued else {return}
        abortPlan()
    }
    private func abortPlan() {
        issued=nil
        pending=nil
        image?.close();image=nil
        if receipt==nil {target?.close();target=nil}
    }
    private func exchange(_ operation:@escaping @Sendable ()->AppUpgrade.Result) {
        let epoch=ticket
        status = .copying;outstanding=true
        task=Task { [weak self] in
            let work=Task.detached(priority:.userInitiated,operation:operation)
            let result=await withTaskCancellationHandler(operation:{await work.value},onCancel:{work.cancel()})
            self?.outstanding=false
            guard let self,epoch==ticket,!Task.isCancelled else {return}
            task=nil
            switch result {
            case .blocked(let path):archive=path;status = .exchangeFailed
            case .review(let path):
                archive=path;receipt=nil;base=nil;candidate=nil;status = .exchangeReview
            case .done(let outcome):
                let restoring=receipt != nil
                installed=outcome.installed.url;archive=outcome.saved.url
                receipt=restoring ? nil:outcome
                base=outcome.installed;candidate=nil
                compared?.close();compared=nil
                status=restoring ? .restored:.updated
            }
        }
    }
    func commit(_ request:Request) {
        guard !busy,request==issued else {return}
        issued=nil
        pending=nil
        let epoch=ticket
        switch request.action {
        case .mount(let url,let node):
            guard let selection=image,selection.url==url,SoftwareReview.diskImage(url)==node else {
                abortPlan();status = .blocked;return
            }
            status = .mounting
            task=Task { [weak self] in
                let trusted=await Task.detached(priority:.userInitiated){SoftwareReview.mounterTrusted()}.value
                guard let self,epoch==ticket,!Task.isCancelled else {return}
                defer {
                    selection.close()
                    if epoch==ticket,image===selection {image=nil;task=nil}
                }
                guard trusted,SoftwareReview.diskImage(url)==node else {status = .blocked;return}
                do {
                    discovery.start()
                    let app=try await NSWorkspace.shared.open([url],withApplicationAt:SoftwareReview.mounter,
                                                             configuration:NSWorkspace.OpenConfiguration())
                    guard epoch==ticket else {return}
                    status=app.bundleIdentifier=="com.apple.DiskImageMounter" ? .mounted:.failed
                    if status == .failed {discovery.clear()}
                } catch {if epoch==ticket {discovery.clear();status = .failed}}
            }
        case .install(let record,let destination):
            guard record==base,target?.closed==false,let grant=target,
                  FolderIdentity(grant.url)==destination else {status = .blocked;return}
            status = .copying;outstanding=true
            task=Task { [weak self] in
                let worker=Task.detached(priority:.userInitiated){SoftwareReview.install(record,to:destination)}
                let result=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
                self?.outstanding=false
                guard let self,epoch==ticket,!Task.isCancelled else {return}
                switch result {
                case .placed(let url):
                    installed=url;status = .placed
                    ejectable=ImageEjection.inspect(record)
                case .review(let url):installed=url;status = .review
                case .exists:status = .exists
                case .denied:status = .blocked
                case .failed:status = .failed
                }
                if installed==nil {target?.close();target=nil}
                task=nil
            }
        case .upgrade(let plan):
            guard receipt==nil,base==plan.current,candidate==plan.offer,let target,!target.closed,
                  FolderIdentity(target.url)?.node.sameObject(plan.folder.node)==true,compared != nil,
                  sample != nil else {status = .blocked;return}
            exchange {plan.perform()}
        case .rollback(let saved):
            guard saved==receipt,base==saved.installed,let target,!target.closed,
                  FolderIdentity(target.url)?.node.sameObject(saved.folder.node)==true
                  else {status = .blocked;return}
            exchange {AppUpgrade.rollback(saved)}
        case .eject(let record,let image):
            guard record==base,ejectable==image,installed != nil,status == .placed || status == .ejectFailed else {status = .blocked;return}
            status = .ejecting;outstanding=true
            task=Task { [weak self] in
                let worker=Task.detached(priority:.utility){image.eject(record)}
                let ok=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
                self?.outstanding=false
                guard let self,epoch==ticket,!Task.isCancelled else {return}
                task=nil
                if ok {
                    let result=installed
                    reset();installed=result;status = .ejected
                } else {status = .ejectFailed}
            }
        case .cache(let record,let plan):
            guard removed==record,status == .removed,plan==footprint.result else {status = .blocked;return}
            footprint.recycle(plan,removed:record)
        case .trash(let record):
            guard base==record,record.mayRemove,sample != nil,
                  NSRunningApplication.runningApplications(withBundleIdentifier:record.identifier).isEmpty
            else {status = .blocked;return}
            status = .removing;outstanding=true
            task=Task { [weak self] in
                let worker=Task.detached(priority:.userInitiated){SoftwareReview.remove(record)}
                let ok=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
                self?.outstanding=false
                guard let self,epoch==ticket,!Task.isCancelled else {return}
                if ok {reset(keepingReview:true);removed=record;status = .removed} else {status = .failed}
                task=nil
            }
        }
    }
    func reset(keepingReview:Bool=false) {
        if !keepingReview {footprint.reset()}
        removed=nil
        ticket &+= 1
        task?.cancel();task=nil
        receipt=nil;archive=nil
        abortPlan()
        discovery.clear();ejectable=nil
        sample?.close();sample=nil;compared?.close();compared=nil
        base=nil;candidate=nil;installed=nil;status = .idle
    }
}
