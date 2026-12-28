import SwiftUI
import AppKit

struct FrameBoard:View {
    let source:CGImage
    var instrument=FrameInstrument.crop
    var marks:[FrameMark]
    var accent:Color
    var add:(FrameMark)->Void
    @State private var draft:FrameMark?
    var body:some View {
        GeometryReader {area in
            let outer=CGRect(origin:.zero,size:area.size)
            let native=CGRect(x:0,y:0,width:source.width,height:source.height)
            let box=EDRStudy.fit(native,in:outer)
            ZStack(alignment:.topLeading) {
                Color.black.opacity(0.75)
                Image(decorative:source,scale:1).resizable().frame(width:box.width,height:box.height)
                    .position(x:box.midX,y:box.midY)
                Canvas {g,size in
                    let current=marks+(draft.map{[$0]} ?? [])
                    let ink=Color(red:1,green:0.46,blue:0.12)
                    let thickness=max(1.5,FrameCanvas.stroke(in:native.size)*box.width/native.width)
                    for mark in current {
                        switch mark.kind {
                        case .outline:g.stroke(Path(mark.zone.inBox(box)),with:.color(ink),lineWidth:thickness)
                        case .arrow:
                            g.stroke(Path(mark.arrow(in:box,thickness:thickness)),with:.color(ink),
                                     style:StrokeStyle(lineWidth:thickness,lineCap:.round,lineJoin:.round))
                        case .crop,.mask:break
                        }
                    }
                    for mark in current where mark.kind == .mask {
                        g.fill(Path(mark.zone.inBox(box)),with:.color(.black))
                    }
                    let active=FrameCanvas.zone(current)
                    if active != .whole {
                        let region=active.inBox(box)
                        var shade=Path(box);shade.addRect(region)
                        g.fill(shade,with:.color(.black.opacity(0.64)),style:FillStyle(eoFill:true))
                        g.stroke(Path(region),with:.color(.white),lineWidth:1.2)
                        for x in [region.minX,region.maxX] {
                            for y in [region.minY,region.maxY] {
                                g.fill(Path(CGRect(x:x-3,y:y-3,width:6,height:6)),with:.color(accent))
                            }
                        }
                    }
                }
            }.frame(width:area.size.width,height:area.size.height)
                .clipShape(RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:2,coordinateSpace:.local)
                    .onChanged {value in
                        guard let zone=ImageZone.drag(value.startLocation,value.location,within:box) else {draft=nil;return}
                        draft=FrameMark(kind:instrument,zone:zone)
                    }.onEnded {value in
                        defer {draft=nil}
                        guard let zone=ImageZone.drag(value.startLocation,value.location,within:box) else {return}
                        let step=FrameMark(kind:instrument,zone:zone)
                        if step.visible(in:box.size) {add(step)}
                    })
        }
    }
}

struct FrameEditor:View {
    let model:EdgeModel
    let frame:CGImage
    @State var marks=[FrameMark]()
    @State private var mode=FrameInstrument.crop
    @State private var busy=false
    @State private var failed=false
    @Environment(\.dismiss) private var dismiss
    private var native:CGSize {CGSize(width:frame.width,height:frame.height)}
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private func record(_ item:FrameMark) {
        guard marks.count<FrameCanvas.limit else {return}
        marks.append(item)
    }
    private func aspect(_ ratio:CGFloat) {
        mode = .crop
        record(FrameMark(kind:.crop,zone:ImageZone.center(ratio:ratio,in:native)))
    }
    private var message:String {
        if failed {return l("Не удалось изменить кадр. Оригинал сохранён.","Edit unavailable. The original is intact.")}
        if marks.count>=FrameCanvas.limit {return l("Достигнут предел в 32 действия.","Limit of 32 actions reached.")}
        switch mode {
        case .arrow:return l("Протяните стрелку от начала к цели.","Drag from the start to the tip of your arrow.")
        case .crop:return l("Выделите часть кадра. Новое выделение заменяет предыдущее.","Drag to crop. A new selection replaces the last one.")
        case .mask:return l("Закройте данные с запасом. Перед отправкой проверьте результат.","Cover sensitive data with some margin. Check the result before sharing.")
        case .outline:return l("Проведите по диагонали вокруг нужного объекта.","Drag diagonally to outline a detail.")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:12) {
                Text(l("Правка кадра","Edit frame")).font(.planet(20,740))
                Spacer()
                Button(l("Отменить шаг","Undo")){_ = marks.popLast()}
                    .buttonStyle(EdgeButton()).keyboardShortcut("z").disabled(marks.isEmpty)
                Button(l("Сбросить","Reset")){marks=[]}.buttonStyle(EdgeButton()).disabled(marks.isEmpty)
            }
            HStack(spacing:7) {
                ForEach(FrameInstrument.allCases) {tool in
                    Button {mode=tool} label:{Label(tool.name(model.ru),systemImage:tool.icon)}
                        .buttonStyle(EdgeButton(tint:mode==tool ? skin.accent:nil))
                        .accessibilityAddTraits(mode==tool ? .isSelected:[])
                }
                Spacer(minLength:5)
                Menu(l("Пропорции","Aspect ratio")) {
                    Button("1 ∶ 1"){aspect(1)}
                    Button("16 ∶ 9"){aspect(16/9)}
                    Button("9 ∶ 16"){aspect(9/16)}
                    Button("4 ∶ 3"){aspect(4/3)}
                    Button(l("Весь кадр","Full frame")){record(FrameMark(kind:.crop,zone:.whole))}
                }.fixedSize()
            }
            FrameBoard(source:frame,instrument:mode,marks:marks,accent:skin.accent,add:record)
                .accessibilityLabel(l("Область редактирования","Editing area"))
            HStack(spacing:12) {
                Text(message).font(.planet(12.5)).foregroundStyle(failed ? skin.accent:skin.muted).lineLimit(2)
                Spacer()
                if let size=FrameCanvas.zone(marks).pixels(frame)?.size {
                    Text("\(Int(size.width)) × \(Int(size.height))").font(.figures(12.5,600))
                }
            }.frame(minHeight:33)
            HStack {
                Text(l("Изменения затронут только кадр в YSKlanet.","Edits only affect the frame in YSKlanet."))
                    .font(.planet(12)).foregroundStyle(skin.muted)
                Spacer()
                if busy {ProgressView().controlSize(.small)}
                Button(l("Отмена","Cancel")){dismiss()}.keyboardShortcut(.cancelAction).buttonStyle(EdgeButton())
                Button(l("Применить","Apply")) {apply()}.buttonStyle(EdgeButton(tint:skin.accent))
                    .keyboardShortcut(.defaultAction).disabled(marks.isEmpty)
            }
        }.padding(22).frame(width:742,height:545).background(skin.background)
            .foregroundStyle(.white).preferredColorScheme(.dark).tint(skin.accent)
            .disabled(busy).interactiveDismissDisabled(busy)
    }
    private func apply() {
        let actions=marks
        let image=frame
        busy=true
        Task {
            let result=await Task.detached(priority:.userInitiated){FrameCanvas.flatten(image,marks:actions)}.value
            busy=false
            guard let result,model.work.media.replaceFrame(image,with:result) else {failed=true;return}
            dismiss()
        }
    }
}
