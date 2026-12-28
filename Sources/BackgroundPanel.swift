import SwiftUI
import AppKit

/// A session-scoped, nonactivating inspector. It never grants access to other apps or stays
/// open after a privacy transition. Its delegate is separate from the main recording window.
@MainActor
final class BackgroundPanel:NSObject,NSWindowDelegate {
    private var window:NSPanel?
    private weak var active:EdgeModel?
    private var tuckedAway=false
    private var previous:NSRect?
    private var lastScreen:NSRect?
    private(set) var compact=false
    private var regularHeight:CGFloat=362

    static func place(_ saved:CGRect?,in area:CGRect)->CGRect {
        let w=min(area.width,max(328,min(540,saved?.width ?? 362)))
        let h=min(area.height,max(176,min(762,saved?.height ?? 362)))
        let x=min(area.maxX-w,max(area.minX,saved?.minX ?? area.maxX-w-18))
        let y=min(area.maxY-h,max(area.minY,saved?.minY ?? area.maxY-h-20))
        return CGRect(x:x.rounded(),y:y.rounded(),width:w,height:h)
    }
    func show(_ model:EdgeModel) {
        guard model.mayFloatActivity,let screen=model.work.mainWindow?.screen ?? NSScreen.chosen(model.prefs.screen) ?? NSScreen.main else {return}
        if let window {tuckedAway=false;window.orderFrontRegardless();return}
        active=model
        let box=screen.visibleFrame
        let bounds=Self.place(previous,in:box)
        let panel=NSPanel(contentRect:bounds,styleMask:[.titled,.fullSizeContentView,.nonactivatingPanel,.closable,.resizable,.utilityWindow],
                          backing:.buffered,defer:false)
        panel.title=model.l("Фоновые задачи","Background tasks")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent=true
        panel.titlebarSeparatorStyle = .none
        panel.isReleasedWhenClosed=false
        panel.isRestorable=false
        panel.hidesOnDeactivate=false
        panel.isFloatingPanel=true
        panel.becomesKeyOnlyIfNeeded=true
        panel.level = .floating
        panel.isMovableByWindowBackground=true
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        panel.sharingType = .none
        panel.appearance=NSAppearance(named:.darkAqua)
        panel.backgroundColor=NSColor(model.skin.background)
        for button in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
            panel.standardWindowButton(button)?.isHidden=true
        }
        let root=NSHostingView(rootView:BackgroundStrip(model:model,collapse:{[weak self] in self?.toggle()}))
        root.sizingOptions=[]
        panel.contentView=root
        panel.minSize = NSSize(width:328,height:176)
        panel.maxSize = NSSize(width:540,height:762)
        panel.setFrame(bounds,display:false)
        panel.delegate=self
        window=panel
        lastScreen=box
        compact=false
        model.background.visible=true
        model.background.folded=false
        #if EDGE_TESTS
        panel.setFrameOrigin(NSPoint(x:screen.frame.maxX+5500,y:0))
        #endif
        panel.orderFrontRegardless()
    }
    func updateLanguage(_ model:EdgeModel) {window?.title=model.l("Фоновые задачи","Background tasks")}

    func layoutIfNeeded() {
        guard let panel=window,let model=active else {return}
        if model.presenting || (model.mac.cleaning.active && model.running && !model.prefs.hideIslandContent) {
            if !tuckedAway {tuckedAway=true;panel.orderOut(nil)}
            return
        }
        guard model.mayFloatActivity,let screen=panel.screen ?? NSScreen.main else {close();return}
        if tuckedAway {tuckedAway=false;panel.orderFrontRegardless()}
        let box=screen.visibleFrame
        guard lastScreen != box else {return}
        lastScreen=box
        var f=Self.place(panel.frame,in:box)
        if compact {f.origin.y=f.maxY-110;f.size.height=110}
        panel.setFrame(f,display:true)
    }
    func toggle() {
        guard let panel=window,let model=active,let screen=panel.screen else {return}
        var f=panel.frame
        if !compact {regularHeight=f.height}
        compact.toggle()
        let next=compact ? 110:min(regularHeight,screen.visibleFrame.height)
        let maxY=f.maxY
        panel.minSize=NSSize(width:328,height:compact ? 110:176)
        panel.maxSize=NSSize(width:540,height:compact ? 110:762)
        f.origin.y=max(screen.visibleFrame.minY,maxY-next)
        f.size.height=next
        model.background.folded=compact
        panel.setFrame(f,display:true)
    }
    func windowWillClose(_ note:Notification) {releasePanel()}
    func close() {
        guard let panel=window else {return}
        panel.delegate=nil
        panel.orderOut(nil)
        releasePanel()
        panel.close()
    }
    private func releasePanel() {
        var box=window?.frame
        if compact, let last=box {box=CGRect(x:last.minX,y:last.maxY-regularHeight,width:last.width,height:regularHeight)}
        previous=box
        tuckedAway=false
        active?.background.visible=false
        active?.background.folded=false
        compact=false
        window?.delegate=nil
        window?.contentView=nil
        window=nil
        active=nil
    }
    #if EDGE_TESTS
    var testPanel:NSPanel? {window}
    #endif
}

struct BackgroundStrip:View {
    let model:EdgeModel
    let collapse:()->Void
    private var desk:BackgroundDesk {model.background}
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        let digest=model.activity(peripheral:true)
        let due=digest.lines.filter{$0.reminder?.due==true}
        let shown=due.isEmpty ? digest.lines:due+digest.lines.filter{$0.reminder?.due != true}
        VStack(spacing:0) {
            HStack(spacing:7) {
                if model.mark != .quiet {StudioEmblem(mark:model.mark,compact:true).frame(width:28,height:28)}
                Text(l("Задачи","Tasks")).font(.planet(14.5,725)).lineLimit(1)
                Text(String(digest.lines.count)).font(.figures(12.5,575)).foregroundStyle(skin.muted)
                Spacer(minLength:0)
                FlatIcon(symbol:desk.folded ? "chevron.down":"chevron.up",
                         label:desk.folded ? l("Весь список","Full list"):l("Одна строка","One line"),action:collapse)
                FlatIcon(symbol:"arrow.up.left.and.arrow.down.right",label:l("Открыть сводку","Open summary")){model.revealSummary()}
                FlatIcon(symbol:"xmark",label:l("Закрыть панель","Close panel")){desk.closePanel?()}
            }.padding(.horizontal,12).frame(height:45)
            Color.line.frame(height:1)
            if !model.mayFloatActivity {Spacer()}
            else if digest.lines.isEmpty {
                Button(l("Добавить наблюдение…","Add a task source…")){model.revealSummary()}
                    .buttonStyle(EdgeButton()).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if desk.folded {
                if let first=shown.first {row(first)}
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(shown) {item in
                                row(item).id(item.id)
                                Color.line.frame(height:1).padding(.leading,47)
                            }
                        }
                    }.scrollBounceBehavior(.basedOnSize)
                     .onChange(of:due.map(\.id)) {old,value in
                        if let id=value.first(where:{!old.contains($0)}) {reader.scrollTo(id,anchor:.top)}
                     }
                }
                HStack(spacing:8) {
                    Image(systemName:"exclamationmark.circle").foregroundStyle(skin.accent)
                    Text(l("Внимание","Attention")+"  \(digest.attention)")
                    Spacer()
                    Text(l("В работе","Running")+"  \(digest.busy)")
                }.font(.planet(11.5,625)).foregroundStyle(skin.muted).padding(.horizontal,15).frame(height:34).background(skin.rail)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .foregroundStyle(.white).background(skin.background).environment(\.studioSkin,skin)
            .font(.planet(13)).preferredColorScheme(.dark).ignoresSafeArea()
    }
    @ViewBuilder private func row(_ item:ActivityLine)->some View {
        let pinned = desk.order==item.id
        HStack(spacing:6) {
            Button {model.openActivity(item.id)} label:{
                HStack(spacing:9) {
                    Image(systemName:item.statusIcon).frame(width:23).foregroundStyle(item.phase.tint(skin))
                    VStack(alignment:.leading,spacing:4){
                        HStack(spacing:5) {
                            Text(item.title).font(.planet(13,650)).lineLimit(1)
                            Spacer(minLength:4)
                            if let p=item.percent {Text("\(p)%").font(.figures(12,600)).foregroundStyle(item.phase.tint(skin))}
                        }
                        HStack(spacing:4) {
                            Text(item.reminder?.label(model.ru) ?? item.project).lineLimit(1)
                            Spacer(minLength:4)
                            Text(item.state).foregroundStyle(item.phase.tint(skin)).lineLimit(1).layoutPriority(1)
                        }.font(.planet(11.5,525)).foregroundStyle(skin.muted)
                        if let p=item.percent,item.phase != .recent {AIMeter(value:p,color:item.phase.tint(skin))}
                    }
                }.frame(maxWidth:.infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.description(model.ru))
            FlatIcon(symbol:pinned ? "pin.fill":"pin",label:pinned ? l("Открепить","Unpin"):l("Оставить сверху","Keep on top"),
                     color:pinned ? skin.accent:skin.muted) {model.pinActivity(item.id)}
        }.padding(.leading,14).padding(.trailing,10).frame(height:63)
            .contextMenu {
                Button(l("Открыть","Open")) {model.openActivity(item.id)}
                RevisitActions(model:model,item:item)
                if item.id == .focus {Button(model.playTitle) {model.startTimer()}}
                if case .step = item.id {
                    Button(l("Отметить выполненной","Mark complete")){model.completeActivity(item.id)}
                }
                if case .application(let id)=item.id {
                    Button(l("Завершить наблюдение","Stop watching")){desk.remove(id)}
                }
                if case .file(let id)=item.id {
                    Button(l("Завершить наблюдение","Stop watching")){model.work.exports.remove(id)}
                }
            }
    }
}

extension ActivityPhase {
    func tint(_ skin:StudioSkin)->Color {
        switch self {
        case .attention:skin.accent
        case .running:skin == .factory ? skin.accent:Color(hex:0x91CEFF)
        case .due:.white
        case .recent:Color(hex:0x8ACEB2)
        case .waiting,.stale,.settled:skin.muted
        }
    }
}
