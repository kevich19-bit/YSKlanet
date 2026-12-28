import SwiftUI
import AppKit
import ScreenCaptureKit

/// Only one app, selected in this session, is eligible for actual thumbnails.
/// Window titles are never used as identifiers. Equal frames are ambiguous.
@MainActor @Observable
final class DockGallery {
    var entries:[WindowIndex.Entry]=[]
    var images:[Int:NSImage]=[:]
    var app:NSRunningApplication?
    var ru=true
    var thumbnails=false
    var unavailable=false
    @ObservationIgnored private var panel:NSPanel?
    @ObservationIgnored private var load:Task<Void,Never>?
    @ObservationIgnored private var ticket:UInt64=0
    @ObservationIgnored private(set) var origin:CGPoint = .zero
    var shown:Bool {panel?.isVisible==true}
    func occupies(_ point:CGPoint)->Bool {panel?.frame.insetBy(dx:-6,dy:-6).contains(point) == true}
    func show(_ app:NSRunningApplication,point:CGPoint,screen:NSScreen,ru:Bool,photos:Bool) {
        clear()
        guard AXIsProcessTrusted(),!app.isTerminated else {return}
        let width=min(536,screen.visibleFrame.width-8)
        let list=WindowIndex.list(app,limit:8)
        self.app=app;self.ru=ru;entries=list
        let rows=max(1,(list.count+3)/4)
        let height=CGFloat(79+113*rows)
        let frame=PeekGeometry.place(anchor:point,size:CGSize(width:width,height:height),
                                     frame:screen.frame,visible:screen.visibleFrame)
        origin=point
        thumbnails=photos && !list.isEmpty && CGPreflightScreenCaptureAccess()
        let panel=NSPanel(contentRect:frame,styleMask:[.nonactivatingPanel,.borderless],
                          backing:.buffered,defer:false)
        panel.isFloatingPanel=true;panel.becomesKeyOnlyIfNeeded=true
        panel.isOpaque=false;panel.backgroundColor = .clear
        panel.hasShadow=true;panel.hidesOnDeactivate=false;panel.isReleasedWhenClosed=false
        panel.animationBehavior = .none;panel.level = .popUpMenu
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.sharingType = .none
        panel.contentView=NSHostingView(rootView:DockGalleryView(data:self).frame(width:frame.width,height:frame.height)
            .preferredColorScheme(.dark))
        panel.setFrame(frame,display:false)
        self.panel=panel
        panel.orderFrontRegardless()
        if thumbnails {
            let epoch=ticket
            load=Task { [weak self] in await self?.fetch(app,epoch) }
        }
    }
    private func valid(_ candidate:NSRunningApplication,_ epoch:UInt64)->Bool {
        ticket==epoch && app==candidate && !candidate.isTerminated && shown && thumbnails &&
        !Task.isCancelled && AXIsProcessTrusted() && CGPreflightScreenCaptureAccess()
    }
    private func fetch(_ candidate:NSRunningApplication,_ epoch:UInt64) async {
        guard valid(candidate,epoch) else {return}
        do {
            let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard valid(candidate,epoch) else {return}
            let windows=content.windows.filter{
                $0.isOnScreen && $0.windowLayer==0 && $0.owningApplication?.processID == candidate.processIdentifier
                && $0.owningApplication?.bundleIdentifier == candidate.bundleIdentifier
            }
            for entry in entries {
                guard valid(candidate,epoch) else {return}
                let candidates=windows.filter{PeekGeometry.similar(entry.frame,$0.frame)}
                guard candidates.count==1,let match=candidates.first,
                      entries.filter({PeekGeometry.similar($0.frame,match.frame)}).count==1,
                      WindowIndex.owner(entry.element)==candidate,
                      let current=try? WindowMover.measure(entry.element),PeekGeometry.similar(entry.frame,current)
                else {continue}
                let config=SCStreamConfiguration()
                let scale=min(1,min(320/entry.frame.width,210/entry.frame.height))
                config.width=Int(max(1,entry.frame.width*scale))
                config.height=Int(max(1,entry.frame.height*scale))
                config.showsCursor=false
                config.capturesAudio=false
                let filter=SCContentFilter(desktopIndependentWindow:match)
                guard let image=try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config),
                      valid(candidate,epoch) else {continue}
                images[entry.id]=NSImage(cgImage:image,size:NSSize(width:image.width,height:image.height))
            }
            if valid(candidate,epoch) {unavailable=images.isEmpty}
        } catch { if valid(candidate,epoch) {unavailable=true} }
    }
    func clear() {
        ticket &+= 1
        load?.cancel();load=nil
        panel?.orderOut(nil);panel?.contentView=nil;panel=nil
        entries=[];images=[:];app=nil;unavailable=false;thumbnails=false
    }
    func activate(_ selected:WindowIndex.Entry?) {
        guard let app,!app.isTerminated else {clear();return}
        clear()
        if let selected { _=WindowIndex.raise(selected) }
        else { if app.isHidden {_=app.unhide()};_=app.activate() }
    }
    func hideApp() {
        guard let app,!app.isTerminated,app.activationPolicy == .regular else {clear();return}
        clear();_=app.hide()
    }
    isolated deinit {clear()}
}

struct DockGalleryView:View {
    let data:DockGallery
    private func t(_ ru:String,_ en:String)->String {data.ru ? ru:en}
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:9) {
                if let icon=data.app?.icon {Image(nsImage:icon).resizable().frame(width:23,height:23)}
                Text(data.app?.localizedName ?? "App").font(.planet(15,700)).lineLimit(1)
                Spacer()
                Button(t("Показать","Show")) {data.activate(nil)}
                Button(t("Скрыть","Hide")) {data.hideApp()}.disabled(data.app?.isHidden==true)
                Button {data.clear()} label:{Image(systemName:"xmark.circle.fill")}
                    .buttonStyle(.plain).help(t("Закрыть","Close"))
            }
            if data.entries.isEmpty {
                Text(t("Открытых обычных окон нет","No visible standard windows"))
                    .foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:min(data.entries.count,4)),
                          spacing:8) {
                    ForEach(data.entries) {entry in
                        Button {data.activate(entry)} label:{
                            VStack(spacing:5) {
                                Group {
                                    if let image=data.images[entry.id] {
                                        Image(nsImage:image).resizable().scaledToFit()
                                    } else {
                                        RoundedRectangle(cornerRadius:4)
                                            .fill(Color.white.opacity(0.11))
                                            .overlay(alignment:.top) {
                                                Rectangle().fill(.white.opacity(0.16)).frame(height:7)
                                            }
                                            .aspectRatio(entry.frame.width/entry.frame.height,contentMode:.fit)
                                            .padding(9)
                                            .overlay {Text("\(entry.id+1)").font(.figures(17,600)).foregroundStyle(.secondary)}
                                    }
                                }.frame(maxWidth:.infinity).frame(height:78)
                                Text("\(Int(min(99999,entry.frame.width))) × \(Int(min(99999,entry.frame.height)))")
                                    .font(.figures(11)).lineLimit(1)
                            }.frame(height:105).frame(maxWidth:.infinity)
                                .background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(t("Окно ","Window ")+"\(entry.id+1)")
                    }
                }
            }
            Spacer(minLength:0)
            Text(data.thumbnails && !data.unavailable ?
                t("Миниатюры выбранной программы · схемы для совпадающих рамок",
                  "Selected app only · outlines for matching frames") :
                t("Схемы открытых окон · выберите окно для перехода","Window outlines · choose a window to switch"))
                .font(.planet(11)).foregroundStyle(.secondary).lineLimit(1)
        }.padding(12)
        .background(Color(red:0.065,green:0.105,blue:0.165),in:RoundedRectangle(cornerRadius:17))
        .overlay(RoundedRectangle(cornerRadius:17).stroke(.white.opacity(0.16)))
    }
}
