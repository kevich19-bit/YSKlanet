import SwiftUI

struct SkinSelector:View {
    let model:EdgeModel
    var small=false
    var body:some View {
        HStack(spacing:small ? 7:12) {
            ForEach(StudioSkin.allCases) {style in
                let selected=style==model.skin
                Button {model.mac.choices.skin=style} label:{
                    VStack(spacing:0) {
                        if !small {sample(style).padding(.bottom,9)}
                        HStack(spacing:small ? 5:8) {
                            if !small {Circle().fill(style.accent).frame(width:10,height:10)}
                            Text(style.name(model.ru)).font(.planet(small ? 12:14,selected ? 750:600))
                                .lineLimit(1).minimumScaleFactor(0.90)
                            if !small {Spacer(minLength:2)}
                            if selected {
                                Image(systemName:"checkmark").font(.system(size:small ? 10:12,weight:.bold))
                                    .foregroundStyle(style.accent)
                            }
                        }.frame(maxWidth:.infinity).foregroundStyle(selected ? .white:style.muted)
                            .padding(.horizontal,small ? 5:11).frame(height:small ? 33:22)
                    }.padding(.bottom,small ? 0:9)
                        .background(style.surface,in:RoundedRectangle(cornerRadius:small ? 8:12))
                        .overlay{RoundedRectangle(cornerRadius:small ? 8:12).strokeBorder(selected ? style.accent:Color.line,lineWidth:selected ? 1.5:1)}
                        .contentShape(Rectangle())
                }.buttonStyle(QuickPress())
                    .accessibilityLabel(style.name(model.ru))
                    .accessibilityAddTraits(selected ? .isSelected:[])
            }
        }.accessibilityElement(children:.contain).accessibilityLabel(model.l("Палитра приложения","Interface palette"))
    }
    private func sample(_ style:StudioSkin)->some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:3) {
                    ForEach(0..<3,id:\.self){_ in Circle().fill(style.muted.opacity(0.55)).frame(width:4,height:4)}
                }
                RoundedRectangle(cornerRadius:3).fill(style.accent.opacity(0.25)).frame(height:11)
                    .overlay(alignment:.leading){Capsule().fill(style.accent).frame(width:14,height:3).padding(.leading,4)}
                Capsule().fill(style.muted.opacity(0.45)).frame(width:24,height:3).padding(.leading,4)
                Capsule().fill(style.muted.opacity(0.45)).frame(width:17,height:3).padding(.leading,4)
            }.frame(width:36).padding(.horizontal,8).frame(maxHeight:.infinity).background(style.rail)
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text("Aa").font(.planet(20,725)).tracking(-1).foregroundStyle(Color.white)
                    Spacer()
                    Text("76%").font(.figures(11.5,600)).foregroundStyle(style.accent)
                }
                RoundedRectangle(cornerRadius:4).fill(style.surface).frame(height:16)
                    .overlay(alignment:.trailing) {Capsule().fill(style.accent).frame(width:20,height:7).padding(.trailing,6)}
            }.padding(.horizontal,10)
        }.frame(height:72).background(style.background)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius:11,topTrailingRadius:11))
            .accessibilityHidden(true)
    }
}
