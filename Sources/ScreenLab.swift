import SwiftUI
import AppKit
import MetalKit
import CoreImage

enum EDRStudy {
    static func clamp(_ value:Double,potential:Double)->Double {
        guard value.isFinite,potential.isFinite else {return 1}
        return max(1,min(2,value,potential))
    }
    static func safeGain(_ asked:Double,potential:Double,current:Double)->Double {
        guard current.isFinite,current>=1 else {return 1}
        return min(current,clamp(asked,potential:potential))
    }
    static func permitted(level:ProcessInfo.ThermalState,low:Bool,potential:Double)->Bool {
        !low && potential.isFinite && potential>1 && (level == .nominal || level == .fair)
    }
    static func fit(_ source:CGRect,in area:CGRect)->CGRect {
        guard [source.origin.x,source.origin.y,source.width,source.height,area.origin.x,area.origin.y,area.width,area.height].allSatisfy(\.isFinite),
              !source.isInfinite,!area.isInfinite,!source.isNull,!area.isNull,
              !source.isEmpty,!area.isEmpty,source.width>0,source.height>0,area.width>0,area.height>0 else {return .zero}
        let scale=min(area.width/source.width,area.height/source.height)
        let w=source.width*scale,h=source.height*scale
        guard w.isFinite,h.isFinite,w>0,h>0 else {return .zero}
        return CGRect(x:area.midX-w/2,y:area.midY-h/2,width:w,height:h)
    }
}

/// A still Metal surface is redrawn only when a control or its bounds change.
/// The app never writes display brightness or display configuration.
@MainActor private final class StudyCanvas:MTKView {
    private var context:CIContext?
    private var commandQueue:MTLCommandQueue?
    private let linear=CGColorSpace(name:CGColorSpace.extendedLinearSRGB)
    var still:CGImage?
    var peak=1.0
    var split=0.5
    var onFailure:(()->Void)?
    override init(frame:NSRect,device:MTLDevice?) {
        super.init(frame:frame,device:device)
        isPaused=true;enableSetNeedsDisplay=true;autoResizeDrawable=true
        colorPixelFormat = .rgba16Float
        framebufferOnly=false
        if let layer=layer as? CAMetalLayer {
            layer.colorspace=linear
            layer.wantsExtendedDynamicRangeContent=true
        }
        if let device,let linear {
            commandQueue=device.makeCommandQueue()
            context=CIContext(mtlDevice:device,options:[.workingColorSpace:linear,.cacheIntermediates:false])
        }
    }
    required init(coder:NSCoder) {fatalError("No archives")}
    func finish() {
        (layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent=false
        still=nil;context?.clearCaches();context=nil;commandQueue=nil;onFailure=nil
    }
    override func draw(_ dirtyRect:NSRect) {
        guard !bounds.isEmpty else {return}
        guard let context,let commandQueue,let linear,let target=currentDrawable,let cmd=commandQueue.makeCommandBuffer()
        else {onFailure?();return}
        let area=CGRect(x:0,y:0,width:target.texture.width,height:target.texture.height)
        var composite=CIImage(color:.black).cropped(to:area)
        if let still {
            let frame=CIImage(cgImage:still)
            let rect=EDRStudy.fit(frame.extent,in:area)
            let image=frame.transformed(by:CGAffineTransform(scaleX:rect.width/frame.extent.width,y:rect.height/frame.extent.height))
                .transformed(by:CGAffineTransform(translationX:rect.minX,y:rect.minY))
            composite=image.composited(over:composite).cropped(to:area)
        } else {
            for i in 0..<7 {
                let t=Double(i)/6
                let strip=CGRect(x:0,y:floor(area.height*t*6/7),width:area.width,height:ceil(area.height/7)+1)
                let v=pow(0.15+0.85*t,2)
                let shade=CIColor(red:v,green:v,blue:v)
                composite=CIImage(color:shade).cropped(to:strip).composited(over:composite)
            }
        }
        let compared=LightComparison.frame(composite,in:area,peak:peak,split:split)
        context.render(compared,to:target.texture,commandBuffer:cmd,bounds:area,colorSpace:linear)
        cmd.present(target);cmd.commit()
    }
}

private struct EDRSurface:NSViewRepresentable {
    let source:CGImage?
    let peak:Double
    let split:Double
    let failed:()->Void
    func makeNSView(context:Context)->StudyCanvas {
        StudyCanvas(frame:.zero,device:MTLCreateSystemDefaultDevice())
    }
    func updateNSView(_ view:StudyCanvas,context:Context) {
        let needsUpdate=view.onFailure==nil || view.still !== source || view.peak != peak || view.split != split
        view.still=source;view.peak=peak;view.split=split
        view.onFailure=failed
        if needsUpdate {view.needsDisplay=true}
    }
    static func dismantleNSView(_ view:StudyCanvas,coordinator:()) {view.finish()}
}

struct ScreenLabView:View {
    let model:EdgeModel
    @State private var screenStage=LightTable()
    @State private var style=LightView.split
    @State private var peak=1.45
    @State private var split=0.5
    @State private var media=false
    @State private var ends:TimeInterval?
    @State private var clock=ProcessInfo.processInfo.systemUptime
    @State private var potential=1.0
    @State private var current=1.0
    @State private var failed=false
    @State private var device=""
    @State private var screenID:UInt32=0
    private var frame:CGImage? {model.work.media.summary?.frame}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private func refresh() {
        let now=ProcessInfo.processInfo.systemUptime
        let screen=model.work.mainWindow?.screen ?? NSScreen.main
        let id=(screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        if screenID != id {finish();screenID=id}
        device=screen?.localizedName ?? "—"
        potential=Double(screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
        current=Double(screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)
        if let ends,now>=ends || !enabled || !NSApp.isActive {finish()}
        if ends != nil {clock=now}
    }
    private var enabled:Bool {
        model.running && !model.reducedLoad && EDRStudy.permitted(level:ProcessInfo.processInfo.thermalState,
            low:model.lowPower || ProcessInfo.processInfo.isLowPowerModeEnabled,potential:potential)
    }
    private func finish() {
        ends=nil;screenStage.stop()
    }
    var body:some View {
        ShadeRow(model:model)
        HStack {
            ToolHeading(name:l("Светлые участки EDR","EDR highlights"),hint:device)
            Spacer()
            if let ends {
                Text("\(Int(max(0,ceil(ends-clock)))) "+l("с","s")).font(.figures(13)).foregroundStyle(model.skin.accent)
            }
            Button(ends==nil ? l("Сравнить на 60 с","Compare for 60 s"):l("Завершить","Stop")) {
                if ends != nil {finish()}
                else {
                    failed=false;refresh()
                    guard enabled,NSApp.isActive else {return}
                    clock=ProcessInfo.processInfo.systemUptime
                    ends=clock+60
                }
            }.buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(ends==nil && !enabled)
        }
        Block {
            SettingRow(icon:"sun.max",title:l("Доступный запас яркости","Available headroom"),
                       detail:l("Сейчас и теоретический максимум текущего экрана","Current and potential values for this screen")) {
                Text(String(format:"%.2f× / %.2f×",current,potential)).font(.figures(14,600))
            }
            if potential>1 {
                Rule()
                SettingRow(icon:"circle.lefthalf.filled",title:l("Целевое усиление","Target gain")) {
                    HStack {
                        Slider(value:$peak,in:1...max(1.01,min(2,potential)),step:0.01).frame(width:138)
                            .accessibilityLabel(l("Усиление","Headroom"))
                        Text(String(format:"%.2f×",EDRStudy.clamp(peak,potential:potential))).font(.figures(12))
                    }
                }
            }
        }
        if let ends,!screenStage.active {
            let actual=EDRStudy.safeGain(peak,potential:potential,current:current)
            HStack(spacing:10) {
                Picker(l("Просмотр","View"),selection:$style) {
                    ForEach(LightView.allCases) {mode in Text(mode.title(model.ru)).tag(mode)}
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:342)
                Spacer()
                Button(l("На весь экран","Full screen")) {
                    guard enabled,let target=model.work.mainWindow?.screen ?? NSScreen.main else {return}
                    screenStage.start(on:target,mode:style,still:media ? frame:nil,asked:peak,split:split,
                                      ends:ends,ru:model.ru)
                }.buttonStyle(EdgeButton(tint:model.skin.accent))
            }
            EDRSurface(source:media ? frame:nil,peak:actual,split:style.divider(split)) {
                DispatchQueue.main.async {failed=true;finish()}
            }.frame(maxWidth:.infinity).frame(height:224)
                .overlay {if style == .split {ComparisonGrip(split:$split,ru:model.ru)}}
                .clipShape(RoundedRectangle(cornerRadius:11))
            HStack(spacing:14) {
                if style == .split {
                    Slider(value:$split,in:0.06...0.94).accessibilityLabel(l("Граница сравнения","Comparison split"))
                }
                Text(String(format:"%.2f×",style == .original ? 1:actual)).font(.figures(12.5))
                Spacer()
                if frame==nil {
                    Button(l("Открыть «Медиа»","Open Media")) {finish();model.openTool(.media)}.buttonStyle(EdgeButton())
                } else {
                    Toggle(l("Кадр из медиа","Media still"),isOn:$media)
                }
            }.font(.planet(12.5))
        }
        if !enabled || failed {
            ToolHint(value:failed ? l("Metal недоступен для этого окна.","Metal unavailable for this window."):
                l("Усиление недоступно на этом экране, при сильном нагреве или экономии энергии.",
                  "The display, thermal pressure or Low Power Mode limits extra headroom."),warning:true)
        }
        ToolHint(value:l("В сравнении оригинал слева. Для всего кадра выберите EDR. Усиление зависит от текущего запаса экрана. Просмотр закончится через минуту, при уходе из приложения или сильном нагреве.",
            "Compare shows the original on the left. Choose EDR for the full frame. Gain follows current headroom. Viewing ends after one minute, on leaving the app or under thermal pressure."))
            .onAppear {refresh()}
            .onReceive(Timer.publish(every:1.0,on:.main,in:.common).autoconnect()){_ in refresh()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)){_ in finish()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didChangeScreenParametersNotification)){_ in finish();refresh()}
            .onChange(of:model.suspended) {_,v in if v {finish()}}
            .onChange(of:model.presenting) {_,v in if v {finish()}}
            .onChange(of:model.reducedLoad) {_,v in if v {finish()}}
            .onChange(of:screenStage.failed) {_,v in if v {failed=true;finish()}}
            .onDisappear{finish()}
    }
}

enum LightView:String,Identifiable,CaseIterable {
    case original,split,full
    var id:String {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .original:ru ? "Оригинал":"Original"
        case .split:ru ? "Сравнить":"Compare"
        case .full:"EDR"
        }
    }
    func divider(_ value:Double)->Double {
        switch self {
        case .original:1
        case .split:value.isFinite ? min(0.94,max(0.06,value)):0.5
        case .full:0
        }
    }
}

@MainActor enum LightPrivacy {
    static func endPreviews() {
        for case let panel as LightPanel in NSApp.windows where panel.isVisible {panel.owner?.stop()}
    }
}

@MainActor private final class LightPanel:NSPanel {
    weak var owner:LightTable?
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    override func resignKey() {super.resignKey();owner?.stop()}
    override func cancelOperation(_ sender:Any?) {owner?.stop()}
}

@MainActor @Observable private final class LightTable {
    private(set) var active=false
    private(set) var failed=false
    private(set) var remaining=0
    private(set) var actual=1.0
    private(set) var ru=true
    private(set) var still:CGImage?
    var mode=LightView.split
    var divider=0.5
    @ObservationIgnored private var until=0.0
    @ObservationIgnored private var requested=1.0
    @ObservationIgnored private var window:LightPanel?
    @ObservationIgnored private var timer:Timer?
    @ObservationIgnored private var display:NSScreen?
    func start(on screen:NSScreen,mode:LightView,still:CGImage?,asked:Double,split:Double,ends:TimeInterval,ru:Bool) {
        let now=ProcessInfo.processInfo.systemUptime
        let capacity=Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
        guard !active,ends.isFinite,ends>now,NSApp.isActive,screen.frame.width>=640,screen.frame.height>=400,
              EDRStudy.permitted(level:ProcessInfo.processInfo.thermalState,low:ProcessInfo.processInfo.isLowPowerModeEnabled,potential:capacity) else {
            failed=true;return
        }
        display=screen;self.mode=mode;divider=LightView.split.divider(split);self.still=still
        until=min(ends,now+60);requested=EDRStudy.clamp(asked,potential:capacity);self.ru=ru
        remaining=Int(ceil(until-now));failed=false;active=true
        actual=EDRStudy.safeGain(requested,potential:capacity,current:Double(screen.maximumExtendedDynamicRangeColorComponentValue))
        let panel=LightPanel(contentRect:screen.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        panel.owner=self;window=panel
        panel.level = .floating
        panel.backgroundColor = .black
        panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.isReleasedWhenClosed=false;panel.hidesOnDeactivate=true;panel.isRestorable=false
        panel.contentView=NSHostingView(rootView:LightStage(table:self).preferredColorScheme(.dark))
        panel.setFrame(screen.frame,display:false)
        panel.makeKeyAndOrderFront(nil)
        guard panel.isKeyWindow else {stop();return}
        let pulse=Timer(timeInterval:0.40,repeats:true){[weak self] _ in
            MainActor.assumeIsolated {self?.check()}
        }
        timer=pulse;RunLoop.main.add(pulse,forMode:.common)
    }
    private func check() {
        let now=ProcessInfo.processInfo.systemUptime
        guard let display,active,window?.isKeyWindow==true,window?.screen==display,NSApp.isActive,
              now<until else {stop();return}
        let capacity=Double(display.maximumPotentialExtendedDynamicRangeColorComponentValue)
        guard EDRStudy.permitted(level:ProcessInfo.processInfo.thermalState,low:ProcessInfo.processInfo.isLowPowerModeEnabled,potential:capacity)
              else {stop();return}
        let value=EDRStudy.safeGain(requested,potential:capacity,current:Double(display.maximumExtendedDynamicRangeColorComponentValue))
        if abs(actual-value)>0.001 {actual=value}
        let left=Int(ceil(until-now))
        if left != remaining {remaining=left}
    }
    func error() {failed=true;stop()}
    func stop() {
        guard active || window != nil else {return}
        timer?.invalidate();timer=nil;active=false
        let old=window;window=nil;old?.owner=nil
        old?.orderOut(nil);old?.contentView=nil;old?.close()
        still=nil;display=nil;remaining=0;actual=1
    }
    isolated deinit {stop()}
}

/// Direct manipulation of the divider. The labelled native slider remains
/// the keyboard and accessibility control. No global pointer observation.
private struct ComparisonGrip:View {
    @Binding var split:Double
    let ru:Bool
    var body:some View {
        GeometryReader {area in
            let x=area.size.width*LightView.split.divider(split)
            Image(systemName:"arrow.left.and.right")
                .font(.system(size:12,weight:.medium))
                .foregroundStyle(.white).frame(width:30,height:23)
                .background(.black.opacity(0.76),in:Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.43),lineWidth:0.8))
                .position(x:x,y:area.size.height/2)
                .frame(width:area.size.width,height:area.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0,coordinateSpace:.local).onChanged {move in
                    if let ratio=LightComparison.position(move.location.x,width:area.size.width) {split=ratio}
                })
                .onTapGesture(count:2) {split=0.5}
                .help(ru ? "Перетащите границу. Двойной щелчок вернёт её в центр.":
                           "Drag to compare. Double-click to center.")
                .accessibilityHidden(true)
        }
    }
}

private struct LightStage:View {
    @Bindable var table:LightTable
    var body:some View {
        ZStack(alignment:.bottom) {
            Color.black
            EDRSurface(source:table.still,peak:table.actual,split:table.mode.divider(table.divider)) {
                DispatchQueue.main.async {table.error()}
            }
            .accessibilityLabel(table.ru ? "Кадр EDR":"EDR still")
            .overlay {if table.mode == .split {ComparisonGrip(split:$table.divider,ru:table.ru)}}
            VStack(spacing:12) {
                if table.mode == .split {
                    Slider(value:$table.divider,in:0.06...0.94)
                        .accessibilityLabel(table.ru ? "Граница сравнения":"Comparison split")
                }
                HStack(spacing:13) {
                    Picker(table.ru ? "Режим":"View",selection:$table.mode) {
                        ForEach(LightView.allCases) {item in Text(item.title(table.ru)).tag(item)}
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:290)
                    Text(String(format:"%.2f×",table.mode == .original ? 1:table.actual)).font(.figures(13,650))
                    Text(String(table.remaining)+(table.ru ? " с":" s")).font(.figures(12))
                    Button(table.ru ? "Закрыть  Esc":"Close  Esc"){table.stop()}
                        .keyboardShortcut(.cancelAction).buttonStyle(EdgeButton(tint:.solar))
                }
            }.frame(maxWidth:556).padding(14).foregroundStyle(.white)
                .background(.black.opacity(0.86),in:RoundedRectangle(cornerRadius:15)).padding(.bottom,22)
        }.ignoresSafeArea()
    }
}
