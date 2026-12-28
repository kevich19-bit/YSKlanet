import SwiftUI
import AppKit

// Outbound access only starts from this visible grip and only on a real drag.
// The pasteboard gets file URLs, never saved security-scoped bookmarks.
@MainActor final class FileGrip:NSImageView,NSDraggingSource {
    weak var model:EdgeModel?
    var ids=[UUID]()
    private var anchor:NSPoint?
    private var started=false
    override var mouseDownCanMoveWindow:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func mouseDown(with event:NSEvent) {
        guard event.type == .leftMouseDown else {return}
        anchor=event.locationInWindow
    }
    override func mouseUp(with event:NSEvent) {anchor=nil}
    override func mouseDragged(with event:NSEvent) {
        guard event.type == .leftMouseDragged,!started,let model,!model.suspended,let anchor,
              hypot(event.locationInWindow.x-anchor.x,event.locationInWindow.y-anchor.y)>=4 else {return}
        self.anchor=nil
        let shelf=model.work.transit
        guard let urls=shelf.resolve(ids),let icon=NSImage(systemSymbolName:"doc.fill",accessibilityDescription:nil) else {
            shelf.message=model.l("Файл изменился. Добавьте заново.","A file changed. Add it again.")
            return
        }
        let items=Self.items(urls,icon:icon)
        started=true
        let session=beginDraggingSession(with:items,event:event,source:self)
        session.animatesToStartingPositionsOnCancelOrFail=true
        session.draggingFormation = .stack
    }
    static func items(_ urls:[URL],icon:NSImage)->[NSDraggingItem] {
        urls.enumerated().map {index,url in
            let item=NSDraggingItem(pasteboardWriter:url as NSURL)
            let offset=Double(min(index,3))*2
            item.setDraggingFrame(NSRect(x:offset,y:offset,width:22,height:26),contents:icon)
            return item
        }
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation {.copy}
    func ignoreModifierKeys(for session:NSDraggingSession)->Bool {true}
    func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation) {
        anchor=nil;started=false
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds,cursor:.openHand)
    }
}

struct TransferGrip:NSViewRepresentable {
    let model:EdgeModel
    let ids:[UUID]
    var symbol="line.3.horizontal"
    func makeNSView(context:Context)->FileGrip {
        let handle=FileGrip()
        handle.imageScaling = .scaleProportionallyUpOrDown
        return handle
    }
    func updateNSView(_ view:FileGrip,context:Context) {
        view.model=model
        view.ids=ids
        let hint=model.l("Перетащите для копирования","Drag to copy")+" · \(ids.count)"
        view.image=NSImage(systemSymbolName:symbol,accessibilityDescription:hint)
        view.contentTintColor=NSColor(model.skin.accent)
        view.toolTip=hint
        view.setAccessibilityLabel(hint)
    }
}

struct TransitView:View {
    let model:EdgeModel
    @State private var hovering=false
    private var tray:TransitShelf {model.work.transit}
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    static func host(_ model:EdgeModel)->NSView {
        let view=NSHostingView(rootView:Self(model:model))
        view.sizingOptions=[]
        return view
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:10) {
                Button {model.chooseTransit()} label:{
                    Label(l("Добавить","Add files"),systemImage:"plus")
                }.buttonStyle(EdgeButton()).disabled(tray.rows.count>=TransitShelf.maximum)
                Text("\(tray.rows.count) / \(TransitShelf.maximum)").font(.figures(12,575)).foregroundStyle(skin.muted)
                Spacer(minLength:0)
                if tray.active {
                    Button(tray.selected.count==tray.rows.count ? l("Снять выбор","Deselect"):l("Выбрать все","Select all")) {
                        tray.selected=tray.selected.count==tray.rows.count ? []:Set(tray.rows.map(\.id))
                    }.buttonStyle(.plain).foregroundStyle(skin.muted)
                }
            }
            Group {
                if tray.rows.isEmpty {
                    VStack(spacing:9) {
                        Image(systemName:"tray.and.arrow.down").font(.system(size:25)).foregroundStyle(skin.accent)
                        Text(l("Перетащите файлы сюда","Drop files here")).font(.planet(15,700))
                        Text(l("Соберите документы и медиа, затем перетащите выбранные файлы в другое окно.",
                               "Collect documents and media, then drag the selection to another window."))
                            .multilineTextAlignment(.center).foregroundStyle(skin.muted).padding(.horizontal,15)
                    }.padding(9).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        VStack(spacing:0) {
                            ForEach(tray.rows) {entry in
                                if entry.id != tray.rows.first?.id {Color.line.frame(height:1).padding(.leading,40)}
                                row(entry)
                            }
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(skin.surface,in:RoundedRectangle(cornerRadius:10))
                .overlay{RoundedRectangle(cornerRadius:10).strokeBorder(hovering ? skin.accent:Color.line,lineWidth:hovering ? 1.8:1).allowsHitTesting(false)}
                .contentShape(Rectangle())
                .dropDestination(for:URL.self){urls,_ in
                    !model.suspended && tray.collect(urls,ru:model.ru)
                } isTargeted:{hovering=$0}
            if !tray.message.isEmpty {
                Text(tray.message).font(.planet(12)).foregroundStyle(skin.accent).lineLimit(2)
            }
            if tray.active {
                HStack(spacing:8) {
                    TransferGrip(model:model,ids:tray.items.map(\.id),symbol:"doc.on.doc")
                        .frame(width:26,height:25).allowsHitTesting(!tray.items.isEmpty).opacity(tray.items.isEmpty ? 0.4:1)
                    Text(l("Перетащить","Drag selection")+"  \(tray.items.count)").font(.planet(13,650)).lineLimit(1)
                    Spacer(minLength:2)
                    Button(l("На полку проекта","Pin to project")){model.keepTransit()}
                        .buttonStyle(EdgeButton()).disabled(tray.items.isEmpty || model.projects.storageUnavailable)
                        .help(l("Сохранить ссылки в проекте","Save file references to project")+" · "+model.project.title)
                    FlatIcon(symbol:"xmark.circle",label:l("Очистить временную полку","Clear temporary shelf")){tray.clear()}
                }
            }
            Text(tray.active ?
                 l("До снятия первого файла — \(tray.minute) мин. Закрытие очистит полку.",
                   "First file expires in \(tray.minute) min. Closing clears the shelf."):
                 l("Ссылки хранятся в памяти до 15 минут. Исходные файлы остаются на месте.",
                   "In-memory links expire in 15 minutes. Originals stay in place."))
                .font(.planet(11.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(14).frame(minWidth:340,minHeight:278)
            .background(skin.background).foregroundStyle(Color.white)
            .font(.planet(12.5)).tint(skin.accent).environment(\.studioSkin,skin)
    }
    private func row(_ entry:TransitShelf.Entry)->some View {
        HStack(spacing:9) {
            Toggle(entry.name,isOn:Binding(get:{tray.selected.contains(entry.id)},set:{checked in
                if checked {tray.selected.insert(entry.id)} else {tray.selected.remove(entry.id)}
            })).toggleStyle(.checkbox).labelsHidden().accessibilityLabel(entry.name)
            TransferGrip(model:model,ids:[entry.id]).frame(width:20,height:17)
            Text(entry.name).lineLimit(1).truncationMode(.middle).help(entry.name)
            Spacer(minLength:2)
            Text(StudioFile.byteString(entry.node.bytes)).font(.figures(11)).foregroundStyle(skin.muted)
            FlatIcon(symbol:"xmark",label:l("Снять с полки","Remove from shelf")+" "+entry.name){tray.remove(entry.id)}
        }.padding(.horizontal,9).frame(height:38)
    }
}
