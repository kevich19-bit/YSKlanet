import AppKit
import SwiftUI

// Only receives events routed by AppKit to the island or the marked test pad.
// A complete scroll sequence, including its momentum, triggers at most one action.
@MainActor
final class LocalGestures {
    private var meter = GestureMeter()

    @discardableResult
    func receive(_ event: NSEvent, model: EdgeModel) -> Bool {
        guard model.prefs.gestures.enabled else { meter.clear(); return false }
        let config = model.prefs.gestures
        if event.type == .otherMouseDown {
            guard let kind=GestureKind.mouse(event.buttonNumber),config[kind] != .none else {return false}
            meter.clear()
            model.handle(GestureStep(kind:kind,direction:kind.sign))
            return true
        }
        if event.type == .rightMouseDown {
            meter.clear()
            model.handle(GestureStep(kind:.secondary,direction:1))
            return true
        }
        let phase = event.phase
        if phase.contains(.cancelled) { meter.clear(); return true }
        let type: GestureKind
        let x: Double
        let y: Double
        var continuous = true
        switch event.type {
        case .scrollWheel:
            guard event.momentumPhase.isEmpty else { return true }
            type = .horizontal
            x = event.scrollingDeltaX
            y = event.scrollingDeltaY
            continuous = event.hasPreciseScrollingDeltas
        case .magnify:
            type = .pinch
            x = 0
            y = event.magnification
        case .rotate:
            type = .rotate
            x = 0
            y = Double(event.rotation)
        case .smartMagnify:
            type = .doubleTap
            x = 0
            y = 1
        default: return false
        }
        let single = type == .doubleTap
        if let step = meter.read(type, dx:x, dy:y, at:event.timestamp,
                                 begin:phase.contains(.began) || single, finish:phase.contains(.ended) || single,
                                 continuous:continuous, config:config) {
            model.handle(step)
        }
        return true
    }
}

private struct GestureZone: NSViewRepresentable {
    let model: EdgeModel

    func makeNSView(context: Context) -> Pad {
        let v = Pad(frame:.zero)
        v.allowedTouchTypes=[.indirect]
        v.model = model
        return v
    }

    func updateNSView(_ v: Pad, context: Context) { v.model = model }

    final class Pad: NSView {
        weak var model: EdgeModel?
        let input = LocalGestures()
        private let fingers=TouchRelay()
        override func touchesBegan(with event:NSEvent) {fingers.sample(event,in:self,model:model)}
        override func touchesMoved(with event:NSEvent) {fingers.sample(event,in:self,model:model)}
        override func touchesEnded(with event:NSEvent) {fingers.sample(event,in:self,model:model)}
        override func touchesCancelled(with event:NSEvent) {fingers.cancel()}
        override var mouseDownCanMoveWindow: Bool { false }
        override func scrollWheel(with event: NSEvent) {
            guard let model, input.receive(event, model:model) else { super.scrollWheel(with:event); return }
        }
        override func otherMouseDown(with event:NSEvent) {
            guard let model,input.receive(event,model:model) else {super.otherMouseDown(with:event);return}
        }
        override func rightMouseDown(with event:NSEvent) {
            if let model { input.receive(event,model:model) }
        }
        override func magnify(with event: NSEvent) {
            if let model { input.receive(event, model:model) }
        }
        override func rotate(with event: NSEvent) {
            if let model { input.receive(event, model:model) }
        }
        override func smartMagnify(with event: NSEvent) {
            if let model { input.receive(event, model:model) }
        }
    }
}

extension GestureKind {
    var symbol: String {
        switch self {
        case .horizontal: "arrow.left.and.right"
        case .vertical: "arrow.up.and.down"
        case .pinch: "arrow.up.left.and.arrow.down.right"
        case .rotate: "rotate.right"
        case .doubleTap: "hand.tap"
        case .secondary: "computermouse"
        case .middleButton: "computermouse.fill"
        case .previousButton: "chevron.backward.circle"
        case .nextButton: "chevron.forward.circle"
        }
    }
}

struct GesturesPage: View {
    @Bindable var model: EdgeModel
    @State private var confirmReset = false

    var body: some View {
        HStack(spacing:18) {
            VStack(alignment:.leading,spacing:9) {
                Label(model.l("Проверка жестов", "Test gestures"), systemImage:"hand.draw")
                    .font(.system(size:19,weight:.semibold))
                Text(model.l("Наведите курсор на площадку справа и сделайте жест двумя пальцами. Действие выполнится сразу.",
                             "Point at the pad on the right, then use two fingers. The mapped action runs immediately."))
                    .font(.system(size:13)).foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal:false,vertical:true)
                if let last = model.lastGesture {
                    Text("\(model.gestureCount)  ·  " + model.label(last.kind) + "  →  " + model.label(model.lastAction))
                        .foregroundStyle(model.tone).font(.system(size:12, weight:.medium))
                        .fixedSize(horizontal:false, vertical:true)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            ZStack {
                RoundedRectangle(cornerRadius:16).fill(.white.opacity(0.09))
                RoundedRectangle(cornerRadius:16).stroke(model.tone.opacity(0.63),style:StrokeStyle(lineWidth:1.2,dash:[5,5]))
                VStack(spacing:10) {
                    Image(systemName:model.lastGesture?.kind.symbol ?? "hand.raised.fingers.spread")
                        .font(.system(size:31,weight:.medium)).foregroundStyle(model.tone)
                    Text(model.prefs.gestures.enabled ? model.l("Зона жестов","Gesture pad") : model.l("Выключено","Off"))
                        .font(.system(size:12,weight:.semibold))
                }
                if model.prefs.gestures.enabled { GestureZone(model:model) }
            }.frame(width:241,height:125)
        }
        .padding(21).background {
            Landscape(theme:model.theme,palette:model.prefs.design.palette)
            LinearGradient(colors:[.black.opacity(0.83),.black.opacity(0.51)],startPoint:.leading,endPoint:.trailing)
        }.clipShape(RoundedRectangle(cornerRadius:19))

        Block {
            CheckRow(icon:"hand.draw",title:model.l("Жесты над островком","Island gestures"),
                     detail:model.l("Действуют над панелью и в зоне проверки.","Active over the island and test pad."),
                     value:$model.prefs.gestures.enabled)
            ForEach(GestureKind.allCases, id:\.self) { kind in
                Rule()
                SettingRow(icon:kind.symbol,title:model.label(kind)) {
                    HStack(spacing:6) {
                        let map = Binding<GestureAction>(get:{ model.prefs.gestures[kind] },
                                                         set:{ model.prefs.gestures[kind] = $0 })
                        let label = model.label(kind)
                        let twice = !kind.single && model.prefs.gestures[kind].bidirectional
                        if twice {
                            IconControl(symbol:"minus",label:label + model.l(" · назад"," · previous"),size:24) {
                                model.handle(GestureStep(kind:kind,direction:-1),haptic:false)
                            }
                        }
                        IconControl(symbol:twice ? "plus" : "play.fill",
                                    label:label + model.l(" · проверить"," · try"),size:24) {
                            model.handle(GestureStep(kind:kind,direction:kind.sign),haptic:false)
                        }
                        Picker(label,selection:map) {
                            ForEach(GestureAction.allCases,id:\.self) { action in Text(model.label(action)).tag(action) }
                        }.labelsHidden().frame(width:223).accessibilityLabel(label)
                    }
                }.disabled(!model.prefs.gestures.enabled)
            }
        }
        ToolHint(value:model.l("Боковые кнопки и колёсико работают над островком и площадкой. Нужна мышь, которая передаёт кнопки 2, 3 или 4 в AppKit.",
                               "Middle and side clicks work over the island and test pad when the mouse sends AppKit buttons 2, 3 or 4."))
        OrbitSettings(model:model)
        Block {
            ValueRow(icon:"slider.horizontal.3",title:model.l("Чувствительность","Sensitivity"),
                     value:$model.prefs.gestures.sensitivity)
            Rule()
            CheckRow(icon:"arrow.left.arrow.right",title:model.l("Обратное направление","Reverse gestures"),
                     value:$model.prefs.gestures.reverse)
            Rule()
            CheckRow(icon:"waveform",title:model.l("Тактильный отклик","Haptic feedback"),
                     detail:model.l("На трекпадах с поддержкой Force Touch.","On supported Force Touch trackpads."),
                     value:$model.prefs.gestures.haptic)
            Rule()
            SettingRow(icon:"arrow.counterclockwise",title:model.l("Стандартные жесты","Default gestures")) {
                Button(model.l("Восстановить","Restore")) { confirmReset = true }.buttonStyle(EdgeButton())
                    .confirmationDialog(model.l("Сбросить назначения жестов?","Reset gesture mappings?"),isPresented:$confirmReset) {
                        Button(model.l("Восстановить","Restore"),role:.destructive) { model.prefs.gestures = GestureConfig() }
                        Button(model.l("Отмена","Cancel"),role:.cancel){}
                    }
            }
        }
        Hint(icon:"lock.shield",text:model.l("В других приложениях жесты остаются системными. Поворот, щипок и смарт-масштаб зависят от настроек macOS и активного окна. Кнопки в строках запускают те же команды.",
                                            "Other apps keep their own gestures. Rotate, pinch and Smart Zoom depend on macOS settings and the active window. Each row has buttons for the same commands."))
    }
}
