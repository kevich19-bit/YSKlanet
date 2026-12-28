import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class DisplayShade {
    private(set) var end:Date?
    private(set) var name=""
    var amount=0.22 {didSet {panel?.alphaValue=Self.adjust(amount)}}
    @ObservationIgnored private var panel:GlassPanel?
    @ObservationIgnored private var display:NSNumber?
    static func adjust(_ value:Double)->Double {value.isFinite ? min(0.5,max(0.05,value)):0.22}
    static func layer(_ frame:CGRect,amount:Double)->GlassPanel {
        let view=GlassPanel(level:NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue-1),
                            acceptsInput:false,fullscreen:true)
        view.backgroundColor = .black
        view.alphaValue=adjust(amount)
        view.setFrame(frame,display:false)
        return view
    }
    func start(on screen:NSScreen,now:Date=Date()) {
        clear()
        guard let id=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {return}
        let view=Self.layer(screen.frame,amount:amount)
        display=id;name=screen.localizedName
        end=now.addingTimeInterval(1800)
        panel=view
        view.orderFrontRegardless()
    }
    func tick(now:Date=Date()) {
        guard let end else {return}
        guard now<end,end.timeIntervalSince(now)<=1801,
              let display,let screen=NSScreen.screens.first(where: {
                  ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)==display
              }) else {clear();return}
        if screen.frame != panel?.frame {panel?.setFrame(screen.frame,display:false)}
    }
    func clear() {
        panel?.orderOut(nil);panel=nil
        display=nil;name="";end=nil
    }
}

struct ShadeRow:View {
    let model:EdgeModel
    var body:some View {
        @Bindable var shade=model.work.shade
        let live=shade.end != nil
        let screen=NSScreen.chosen(model.prefs.screen)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(live ? shade.name:(screen?.localizedName ?? model.l("Экран","Display")),systemImage:"sun.min").font(.headline)
                Spacer()
                if let end=shade.end {Text(end,style:.timer).font(.callout.monospacedDigit()).foregroundStyle(model.skin.muted)}
                Button(live ? model.l("Снять фильтр","Remove shade"):model.l("Затемнить на 30 минут","Dim for 30 minutes")){
                    if live {shade.clear()}
                    else if let screen {shade.start(on:screen)}
                }.buttonStyle(EdgeButton(tint:model.skin.accent)).disabled(!live && (!model.running || screen==nil))
            }
            HStack(spacing:16) {
                Text(model.l("Затемнение","Dimming")).foregroundStyle(model.skin.muted)
                Slider(value:$shade.amount,in:0.05...0.5,step:0.01).accessibilityLabel(model.l("Степень затемнения","Level of dimming"))
                Text("\(Int((shade.amount*100).rounded()))%").monospacedDigit().frame(minWidth:42)
            }
            ToolHint(value:model.l("Полупрозрачный слой пропускает нажатия. Снимается при паузе или сне. Подсветка дисплея остаётся прежней.",
                                   "A click-through shade clears on pause or sleep. Hardware brightness stays unchanged."))
        }.padding(16).background(model.skin.surface,in:RoundedRectangle(cornerRadius:11))
    }
}
