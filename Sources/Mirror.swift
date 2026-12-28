import AppKit
import SwiftUI
import Observation
@preconcurrency import AVFoundation

/// All session mutations run on this private serial queue. The preview layer
/// connects on the main actor only after configuration has finished. There are
/// no sample buffers, image callbacks, audio inputs or file outputs.
private final class CameraPipeline:@unchecked Sendable {
    private let queue=DispatchQueue(label:"studio.ysk.planet.mirror",qos:.userInitiated)
    let session=AVCaptureSession()
    func run() async -> Bool {
        await withCheckedContinuation {continuation in
            queue.async { [self] in
                guard AVCaptureDevice.authorizationStatus(for:.video) == .authorized,
                      let device=AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.unspecified)
                        ?? AVCaptureDevice.default(for:.video),
                      let input=try? AVCaptureDeviceInput(device:device),session.canAddInput(input) else {
                    continuation.resume(returning:false);return
                }
                session.beginConfiguration()
                if session.canSetSessionPreset(.hd1280x720) {session.sessionPreset = .hd1280x720}
                session.addInput(input)
                session.commitConfiguration()
                session.startRunning()
                continuation.resume(returning:session.isRunning)
            }
        }
    }
    func stop() {
        queue.async { [self] in
            if session.isRunning {session.stopRunning()}
            session.beginConfiguration()
            for input in session.inputs {session.removeInput(input)}
            session.commitConfiguration()
        }
    }
}

@Observable @MainActor
final class MirrorSession {
    enum Phase {case idle,requesting,starting,running,denied,unavailable}
    static let maximum = 120
    private(set) var phase=Phase.idle
    private(set) var left=0
    var reversed=true
    var guides=false
    var active:Bool {phase == .requesting || phase == .starting || phase == .running}
    @ObservationIgnored private var current:CameraPipeline?
    @ObservationIgnored private var work:Task<Void,Never>?
    @ObservationIgnored private var epoch:UInt64=0
    @ObservationIgnored private var deadline:TimeInterval=0
    var preview:AVCaptureSession? {phase == .running ? current?.session:nil}
    func request(_ model:EdgeModel) {
        guard !active,model.running,model.settingsVisible,model.page == .mac,model.mac.page == .mirror,
              NSApp.isActive,model.work.mainWindow?.isKeyWindow==true else {return}
        stop()
        phase = .requesting
        let ticket=epoch
        work=Task { [weak self,weak model] in
            let status=AVCaptureDevice.authorizationStatus(for:.video)
            let access:Bool
            if status == .notDetermined {access=await AVCaptureDevice.requestAccess(for:.video)}
            else {access=status == .authorized}
            guard let self,epoch==ticket,!Task.isCancelled else {return}
            guard access else {phase = .denied;return}
            guard let model,model.page == .mac,model.mac.page == .mirror,model.running,model.settingsVisible,
                  NSApp.isActive,model.work.mainWindow?.isKeyWindow==true else {stop();return}
            phase = .starting
            let result=CameraPipeline()
            current=result
            deadline=ProcessInfo.processInfo.systemUptime+Double(Self.maximum)
            let ok=await result.run()
            guard epoch==ticket,!Task.isCancelled else {result.stop();return}
            guard ok,NSApp.isActive,model.work.mainWindow?.isKeyWindow==true else {
                result.stop();current=nil;phase = .unavailable;return
            }
            phase = .running
            tick(ProcessInfo.processInfo.systemUptime)
        }
    }
    func tick(_ now:TimeInterval) {
        guard phase == .running || phase == .starting else {return}
        guard now<deadline,NSApp.isActive else {stop();return}
        left=Int(ceil(deadline-now))
        if phase == .running,current?.session.isRunning != true {stop();phase = .unavailable}
    }
    func stop() {
        guard phase != .idle || current != nil || work != nil else {return}
        epoch &+= 1
        work?.cancel();work=nil
        phase = .idle;left=0
        current?.stop();current=nil
    }
    isolated deinit {stop()}
}

private struct CameraSurface:NSViewRepresentable {
    let source:AVCaptureSession
    let flip:Bool
    final class Host:NSView {
        let preview=AVCaptureVideoPreviewLayer()
        override func layout() {super.layout();preview.frame=bounds}
    }
    func makeNSView(context:Context)->Host {
        let host=Host()
        host.wantsLayer=true
        host.preview.videoGravity = .resizeAspect
        host.layer?.addSublayer(host.preview)
        return host
    }
    func updateNSView(_ view:Host,context:Context) {
        if view.preview.session !== source {view.preview.session=source}
        if let connection=view.preview.connection,connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring=false
            connection.isVideoMirrored=flip
        }
    }
    static func dismantleNSView(_ view:Host,coordinator:()) {
        view.preview.session=nil
        view.preview.removeFromSuperlayer()
    }
}

struct MirrorView:View {
    let model:EdgeModel
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        @Bindable var mirror=model.mac.mirror
        HStack {
            ToolHeading(name:l("Зеркало перед встречей","Check your framing"))
            Spacer()
            if mirror.phase == .running {
                Text(String(format:"%02d:%02d",mirror.left/60,mirror.left%60)).font(.figures(16))
                    .foregroundStyle(model.skin.accent)
            }
            Button(mirror.active ? l("Выключить","Turn off"):l("Включить камеру","Start camera")) {
                if mirror.active {mirror.stop()} else {mirror.request(model)}
            }.buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
                .disabled(!model.running && !mirror.active)
        }
        ZStack {
            Rectangle().fill(.black)
            if let source=mirror.preview {CameraSurface(source:source,flip:mirror.reversed)}
            else {
                VStack(spacing:14) {
                    if mirror.active {ProgressView().controlSize(.small)}
                    else {
                        Image(systemName:"video.slash").font(.system(size:32,weight:.light))
                            .foregroundStyle(model.skin.muted)
                    }
                    Text(status).font(.planet(14)).foregroundStyle(model.skin.muted)
                        .multilineTextAlignment(.center).padding(.horizontal,36)
                }
            }
            if mirror.guides {
                GeometryReader {geo in
                    Path { p in
                        for fraction in [1.0/3,2.0/3] {
                            let w=geo.size.width,h=geo.size.height
                            p.move(to:CGPoint(x:w*fraction,y:0));p.addLine(to:CGPoint(x:w*fraction,y:h))
                            p.move(to:CGPoint(x:0,y:h*fraction));p.addLine(to:CGPoint(x:w,y:h*fraction))
                        }
                    }.stroke(.white.opacity(0.45),lineWidth:1)
                }
            }
        }.aspectRatio(16/9,contentMode:.fit).frame(maxWidth:720)
            .clipShape(RoundedRectangle(cornerRadius:16))
        HStack(spacing:25) {
            Toggle(l("Зеркально","Mirror"),isOn:$mirror.reversed)
            Toggle(l("Сетка третей","Thirds grid"),isOn:$mirror.guides)
            Spacer()
            Text("2 "+l("мин","min")).font(.figures(12)).foregroundStyle(model.skin.muted)
        }.toggleStyle(.checkbox)
        ToolHint(value:l("Встроенная камера или камера по умолчанию. Изображение остаётся в этом окне. Без микрофона и сохранения. Показ остановится при уходе с вкладки, переключении приложения или через две минуты.",
                         "Built-in or default camera. Video stays here, without audio or saving. Switching tabs or apps or reaching two minutes stops the preview."))
            .onDisappear{mirror.stop()}
    }
    private var status:String {
        switch model.mac.mirror.phase {
        case .idle: model.running ? l("Камера выключена","Camera off"):l("Снимите паузу в меню YSKlanet.","Resume YSKlanet from the menu.")
        case .requesting:l("Ожидаем разрешения macOS","Waiting for camera access")
        case .starting:l("Подключаем камеру","Starting camera")
        case .denied:l("Разрешите камеру для YSKlanet в настройках конфиденциальности macOS.",
                       "Allow Camera for YSKlanet in macOS Privacy & Security.")
        case .unavailable:l("Камера недоступна. Закройте другие программы камеры и повторите.",
                            "Camera unavailable. Close other camera apps and try again.")
        case .running:""
        }
    }
}
