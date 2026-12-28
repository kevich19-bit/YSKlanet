import SwiftUI
import AppKit

extension EdgeModel {
    func sampleColor() {
        guard !suspended, !projects.storageUnavailable, deskSheet == nil else { return }
        guard project.colors.count < 8 else {
            openDesk()
            flash(l("В палитре уже восемь цветов", "Palette already contains eight colors"))
            return
        }
        let target = project.id
        NSColorSampler().show { [weak self] value in
            guard let self,let c = value?.usingColorSpace(.sRGB) else { return }
            func byte(_ value:CGFloat) -> Int { Int((min(1,max(0,value))*255).rounded()) }
            let rgb = byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent)
            Task { @MainActor in self.storeColor(rgb, projectID:target) }
        }
    }

    func storeColor(_ value:Int, projectID:UUID) {
        guard (0...0xFFFFFF).contains(value) else { return }
        let changed = projects.edit(projectID) { p in
            guard p.colors.count < 8,!p.colors.contains(value) else { return }
            p.colors.append(value)
        }
        flash((changed ? l("В палитре","Saved color") : l("Цвет не добавлен","Color not added")) + " · " + Swatch.hex(value))
    }
    func paletteFromProject() {
        let colors = project.colors
        guard colors.count >= 3 else { return }
        let swatches = colors.prefix(3).map { NSColor(Color(hex:$0)).usingColorSpace(.sRGB) ?? NSColor.systemOrange }
        var palette = prefs.design.palette
        palette.first = swatches[0].hueComponent
        palette.second = swatches[1].hueComponent
        palette.third = swatches[2].hueComponent
        palette.saturation = swatches.map(\.saturationComponent).reduce(0,+)/3
        palette.light = max(0.20,swatches.map(\.brightnessComponent).reduce(0,+)/3)
        endTrial(keep:false)
        prefs.design.palette = palette
        choose(.mist)
        page = .style
    }
}

struct PaletteStrip: View {
    let model: EdgeModel
    let colors: [Int]
    var body: some View {
        HStack(spacing: 5) {
            ForEach(colors,id:\.self) { value in
                let hex = Swatch.hex(value)
                Button { model.copyText(hex) } label: {
                    RoundedRectangle(cornerRadius:5).fill(Color(hex:value))
                        .frame(maxWidth:27).frame(height:23)
                        .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(Color.white.opacity(0.31),lineWidth:1))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(model.l("Скопировать ","Copy ") + hex)
                    .accessibilityLabel(model.l("Скопировать ","Copy ") + hex)
                    .contextMenu {
                        Button(hex) { model.copyText(hex) }
                        Button(Swatch.rgb(value)) { model.copyText(Swatch.rgb(value)) }
                        Divider()
                        Text(model.l("Контраст с белым","Contrast with white") + String(format:" %.2f∶1", Swatch.contrast(value,0xffffff)))
                        Text(model.l("Контраст с чёрным","Contrast with black") + String(format:" %.2f∶1",Swatch.contrast(value,0)))
                        Divider()
                        Button(model.l("Убрать цвет","Remove color"),role:.destructive) {
                            model.projects.edit { $0.colors.removeAll { $0 == value } }
                        }
                    }
            }
            if colors.count >= 3 {
                FlatIcon(symbol:"paintbrush", label:model.l("Создать фон из трёх первых оттенков", "Build wallpaper from the first three hues")) {
                    model.paletteFromProject()
                }
            }
            Spacer(minLength:0)
        }
    }
}

struct ProjectColors: View {
    let model: EdgeModel
    @State private var entered = ""
    var body: some View {
        SectionLabel(text:model.l("Палитра проекта","Project palette"))
        Block {
            SettingRow(icon:"eyedropper",title:model.project.title,
                       detail:model.l("До 8 цветов. Щелчок копирует HEX, правый клик показывает RGB и контраст.",
                                      "Up to 8 colors. Click to copy HEX. Right-click for RGB and contrast.")) {
                HStack(spacing:7) {
                    TextField("#FF8B46",text:$entered).frame(width:83).textFieldStyle(.roundedBorder)
                        .accessibilityLabel(model.l("Добавить HEX","Add HEX")).onSubmit(add)
                    FlatIcon(symbol:"plus",label:model.l("Добавить цвет","Add color")) { add() }
                        .disabled(Swatch.parse(entered) == nil)
                    Button(model.l("Пипетка","Pick color")) { model.sampleColor() }.buttonStyle(EdgeButton(tint:model.skin.accent))
                }.disabled(model.project.colors.count >= 8)
            }
            if !model.project.colors.isEmpty {
                PaletteStrip(model:model, colors:model.project.colors).padding(.leading,50).padding(.bottom,12)
            }
        }
    }
    private func add() {
        guard let value = Swatch.parse(entered) else { return }
        model.storeColor(value,projectID:model.project.id)
        entered = ""
    }
}
