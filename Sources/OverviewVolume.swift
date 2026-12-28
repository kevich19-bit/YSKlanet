import SwiftUI

struct OverviewVolume: View {
    let model: EdgeModel
    var small=false
    private var audio: SoundDesk {model.work.audio}
    var body: some View {
        VStack(spacing:2) {
            if let output=audio.routes.playing {
                OutputLevel(model:model,item:output,small:small)
                    .id(output.token+String(output.id))
            } else {
                Label(model.l("Выход звука недоступен","Audio output unavailable"),systemImage:"speaker.slash")
                    .foregroundStyle(model.skin.muted).font(.planet(12.5))
            }
            if audio.failed && !small {
                Text(model.l("Проверьте выбранный аудиовыход.","Check the selected audio output."))
                    .font(.planet(12)).foregroundStyle(model.skin.accent)
            }
        }.frame(maxWidth:.infinity,minHeight:small ? 27:39)
            .onAppear {
                #if !EDGE_PREVIEWS
                model.work.audio.refresh()
                #endif
            }
    }
}

private struct OutputLevel: View {
    let model:EdgeModel
    let item:AudioRoute
    let small:Bool
    @State private var draft:Float?
    @State private var drag=false
    var audio:SoundDesk {model.work.audio}
    private func commit() {
        guard let level=draft else {return}
        draft=nil
        guard model.canUsePersonalUI, !audio.pending, audio.routes.playing?.token==item.token else {return}
        audio.apply(.gain(level),to:item)
    }
    var body: some View {
        HStack(spacing:10) {
            if let muted=item.outputMuted {
                Button {
                    if model.canUsePersonalUI {audio.apply(.outputMute(!muted),to:item)}
                } label:{
                    Image(systemName:muted ? "speaker.slash.fill":"speaker.wave.2.fill")
                        .foregroundStyle(muted ? model.skin.accent:model.skin.muted)
                        .frame(width:26,height:26).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(muted ? model.l("Включить звук","Unmute"):model.l("Выключить звук","Mute"))
            } else {
                Image(systemName:"speaker.wave.2").frame(width:26).foregroundStyle(model.skin.muted)
            }
            if let volume=item.gain {
                Slider(value:Binding(get:{draft ?? volume},set:{level in
                    draft=level
                    if !drag {
                        Task { @MainActor in if !drag {commit()} }
                    }
                }),in:0...1,onEditingChanged:{editing in
                    drag=editing
                    if !editing {commit()}
                }).controlSize(.small).accessibilityLabel(model.l("Громкость Mac","Mac volume"))
                    .tint(model.skin.accent)
                Text("\(Int(((draft ?? volume)*100).rounded()))%")
                    .font(.figures(12.5,600)).frame(width:42,alignment:.trailing)
            } else {
                Text(model.l("Регулируется на устройстве","Use the device volume controls"))
                    .font(.planet(12.5)).foregroundStyle(model.skin.muted).lineLimit(2)
                Spacer(minLength:0)
            }
        }.disabled(audio.pending || !model.canUsePersonalUI)
            .onDisappear {draft=nil;drag=false}
    }
}
