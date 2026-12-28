import SwiftUI

struct StudioSample:Equatable {
    var face:InterfaceFace
    var mark:StudioMark
    var follows:Bool
    var language:Language
    @MainActor init(_ model:EdgeModel) {
        face=ReadingStyle.shared.chosen
        mark=model.mark
        follows=model.prefs.globeFollows
        language=model.prefs.language
    }
    @MainActor func commit(to model:EdgeModel) {
        guard model.canUsePersonalUI else {return}
        ReadingStyle.shared.use(face)
        model.mark=mark
        var next=model.prefs
        next.globeFollows=follows
        next.language=language
        model.prefs=next
    }
}

extension EdgeModel {
    var interfaceLocale:Locale {Locale(identifier:ru ? "ru_RU":"en_US")}
    func showIdentity() {
        guard canUsePersonalUI,deskSheet==nil else {return}
        if !pinned {setExpanded(false)}
        onOpen?()
        deskSheet = .identity
    }
}

struct LanguageMenu:View {
    @Bindable var model:EdgeModel
    var body:some View {
        Menu {
            Picker("Русский / English",selection:$model.prefs.language) {
                Text("Русский").tag(Language.ru)
                Text("English").tag(Language.en)
            }.pickerStyle(.inline)
            Divider()
            Button(model.l("Шрифт и знак…","Type and mark…")){model.showIdentity()}
        } label:{
            HStack(spacing:4) {
                Image(systemName:"globe").font(.system(size:12))
                Text(model.ru ? "RU":"EN").font(.figures(11.5,550))
            }.frame(height:26).foregroundStyle(model.skin.muted).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Русский / English").help("Русский / English")
    }
}

struct IdentityDesk:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft:StudioSample
    init(model:EdgeModel) {
        self.model=model
        _draft=State(initialValue:StudioSample(model))
    }
    private var skin:StudioSkin {model.skin}
    private var ru:Bool {draft.language == .ru}
    private func l(_ r:String,_ e:String)->String {ru ? r:e}
    private var example:String {l("Съёмка и монтаж","Shoot and edit")}
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Text(l("Шрифт и знак","Type and mark")).font(.planet(22,700))
                Spacer()
                Picker("Русский / English",selection:$draft.language) {
                    Text("Русский").tag(Language.ru)
                    Text("English").tag(Language.en)
                }.labelsHidden().pickerStyle(.segmented).frame(width:182)
                    .accessibilityLabel("Русский / English")
            }.padding(.horizontal,24).frame(height:62)
            Color.line.frame(height:1)
            HStack(spacing:0) {
                choices.frame(width:317)
                Color.line.frame(width:1)
                preview.frame(maxWidth:.infinity,maxHeight:.infinity).background(skin.rail)
            }.frame(height:393)
            Color.line.frame(height:1)
            HStack(spacing:14) {
                Button(l("Вернуть как было","Revert changes")){draft=StudioSample(model)}
                    .buttonStyle(.plain).foregroundStyle(skin.muted).disabled(draft==StudioSample(model))
                Spacer()
                Button(l("Отмена","Cancel")){dismiss()}.buttonStyle(EdgeButton(large:true)).keyboardShortcut(.cancelAction)
                Button(l("Применить","Apply")) {draft.commit(to:model);dismiss()}
                    .buttonStyle(EdgeButton(tint:skin.accent,large:true)).keyboardShortcut(.defaultAction)
            }.frame(height:66).padding(.horizontal,24)
        }.frame(width:736)
    }
    private var choices:some View {
        VStack(alignment:.leading,spacing:0) {
            ForEach(InterfaceFace.allCases) {face in
                let selected=draft.face==face
                Button {draft.face=face} label:{
                    HStack(spacing:10) {
                        VStack(alignment:.leading,spacing:4) {
                            Text(example).font(face.font(18,650)).lineLimit(1)
                            Text(face.family+" · "+face.description(ru)).font(.planet(12)).foregroundStyle(skin.muted)
                        }
                        Spacer(minLength:0)
                        if selected {Image(systemName:"checkmark").font(.system(size:13,weight:.semibold)).foregroundStyle(skin.accent)}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(.horizontal,23)
                        .background(selected ? Color.white.opacity(0.055):Color.clear)
                        .overlay(alignment:.leading){if selected {skin.accent.frame(width:2,height:37)}}
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
                if face != InterfaceFace.allCases.last {Color.line.frame(height:1).padding(.horizontal,23)}
            }
        }
    }
    private var preview:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:0) {
                ForEach(StudioMark.allCases){mark in
                    let selected=draft.mark==mark
                    Button {draft.mark=mark} label:{
                        VStack(spacing:5) {
                            Group {
                                if mark == .quiet {Image(systemName:"minus").foregroundStyle(skin.muted)}
                                else {StudioEmblem(mark:mark,compact:true)}
                            }.frame(width:39,height:39)
                            Text(mark.name(ru)).font(.planet(11.5,selected ? 650:500)).lineLimit(1)
                                .foregroundStyle(selected ? Color.white:skin.muted)
                        }.frame(maxWidth:.infinity).frame(height:83)
                            .overlay(alignment:.bottom){if selected {skin.accent.frame(height:2)}}
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
                }
            }
            Color.line.frame(height:1)
            ZStack {
                if draft.mark == .quiet {
                    Text(l("Больше места для проекта","More space for your project"))
                        .font(draft.face.font(15)).foregroundStyle(skin.muted)
                } else {
                    OrbitArt(model:model,selection:draft.mark,reacts:draft.follows).frame(width:171,height:171)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            Text(l("Съёмка в июле № 7","July shoot no. 7")).font(draft.face.font(24,700)).lineLimit(1)
            Text(l("Утвердить обложку и выбрать шрифт","Approve the cover and choose a typeface"))
                .font(draft.face.font(13.5,500)).foregroundStyle(skin.muted).lineLimit(1).padding(.top,5)
            Color.line.frame(height:1).padding(.top,15)
            HStack(spacing:8) {
                Toggle(l("Поворачивать за курсором","Follow pointer"),isOn:$draft.follows)
                    .toggleStyle(.switch).controlSize(.small).disabled(draft.mark == .quiet)
                Spacer(minLength:0)
                if !model.animating && draft.follows && draft.mark != .quiet {
                    Text(l("На паузе","Paused")).font(.planet(11.5,550)).foregroundStyle(skin.muted)
                }
            }.frame(height:51)
        }.padding(.horizontal,22)
    }
}
