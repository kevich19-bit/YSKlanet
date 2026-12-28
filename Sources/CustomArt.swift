import SwiftUI

extension Palette {
    var accent: Color { Color(hue:first, saturation:min(0.42,saturation*0.52), brightness:0.99) }
    var swatches: [Color] { [first,second,third].map { Color(hue:$0,saturation:saturation,brightness:light) } }
    func pigment(_ hue: Double, value: Double = 1) -> Color {
        Color(hue:hue,saturation:saturation,brightness:light*value)
    }
}

struct CustomArt: View {
    let theme: Theme
    let colors: Palette
    var body: some View {
        Canvas(opaque:true) { context,size in
            let side = hypot(size.width,size.height)
            guard side > 0 else { return }
            context.translateBy(x:size.width/2,y:size.height/2)
            context.rotate(by:.degrees(colors.angle*360))
            context.scaleBy(x:side,y:side)
            let rect = Path(CGRect(x:-0.52,y:-0.52,width:1.04,height:1.04))
            let base = Gradient(colors:[colors.pigment(colors.third,value:0.13),Color.black,
                                        colors.pigment(colors.second,value:0.19)])
            context.fill(rect,with:.linearGradient(base,startPoint:.init(x:-0.36,y:-0.3),endPoint:.init(x:0.35,y:0.38)))
            switch theme {
            case .mist: mist(&context)
            case .contour: contour(&context)
            case .rosette: rosette(&context)
            case .facets: facets(&context)
            default: break
            }
        }
    }

    private func cloud(_ c: inout GraphicsContext,_ center:CGPoint,_ radius:Double,_ color:Color) {
        let gradient = Gradient(colors:[color,color.opacity(0.51),color.opacity(0)])
        let path = Path(ellipseIn:.init(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2))
        c.fill(path,with:.radialGradient(gradient,center:center,startRadius:0,endRadius:radius))
    }

    private func mist(_ c: inout GraphicsContext) {
        let d = colors.form
        c.blendMode = .screen
        cloud(&c,.init(x:0.12+d*0.20,y:-0.12),0.38+0.12*d,colors.pigment(colors.first))
        cloud(&c,.init(x:-0.3+d*0.32,y:0.24),0.47,colors.pigment(colors.second))
        cloud(&c,.init(x:-0.25,y:-0.32+d*0.15),0.34+d*0.16,colors.pigment(colors.third))
        c.blendMode = .normal
        for n in 0..<4 {
            var p = Path()
            let a = Double(n)*0.07
            p.move(to:.init(x:-0.58,y:a+0.08))
            p.addCurve(to:.init(x:0.58,y:-0.38+a),control1:.init(x:-0.14,y:-0.61+d*0.39+a),
                       control2:.init(x:0.08,y:0.42-d*0.37+a))
            p.addLine(to:.init(x:0.58,y:0.58))
            p.addLine(to:.init(x:-0.58,y:0.58))
            p.closeSubpath()
            c.fill(p,with:.linearGradient(Gradient(colors:[.white.opacity(0.15),.black.opacity(0.27),.clear]),
                    startPoint:.init(x:0,y:a-0.18),endPoint:.init(x:0.1,y:a+0.21)))
            c.stroke(p,with:.color(.white.opacity(0.2)),lineWidth:0.00055)
        }
    }

    private func contour(_ c: inout GraphicsContext) {
        let z = colors.form
        cloud(&c,.init(x:0.18,y:-0.09),0.45,colors.pigment(colors.first,value:0.30))
        let gradient = Gradient(colors:colors.swatches)
        for n in 0...148 {
            let f = Double(n)/148
            let ridge = 0.13 * sin(f * Double.pi * (1.4+2.5*z))
            var p = Path()
            p.move(to:.init(x:-0.68,y:-0.46+f*0.8))
            p.addCurve(to:.init(x:0.66,y:-0.48+f*0.94),
                       control1:.init(x:-0.22+ridge,y:0.73-f*0.96+ridge),
                       control2:.init(x:0.28+ridge,y:-0.76+f*1.35+z*0.23))
            c.opacity = 0.23 + 0.74*pow(cos(9.4*f),2)
            c.stroke(p,with:.linearGradient(gradient,startPoint:.init(x:-0.3,y:-0.01),endPoint:.init(x:0.29,y:0.09)),
                     lineWidth:n.isMultiple(of:12) ? 0.00155 : 0.00062)
        }
    }

    private func rosette(_ c: inout GraphicsContext) {
        cloud(&c,.init(x:0.08,y:-0.04),0.37,colors.pigment(colors.third,value:0.28))
        c.translateBy(x:0.055,y:-0.02)
        c.blendMode = .screen
        let cycle = 42 + Int(colors.form*99)
        let gradient = Gradient(colors:colors.swatches)
        for i in 0..<cycle {
            c.rotate(by:.degrees(360/Double(cycle)))
            let r = 0.13+0.15*colors.form
            let a = 0.09+0.025*cos(Double(i)*Double.pi*12/Double(cycle))
            let ring = Path(ellipseIn:.init(x:-0.062,y:-a,width:r*1.46,height:2*a))
            c.opacity = 0.31 + Double(i%4)*0.10
            c.stroke(ring,with:.linearGradient(gradient,startPoint:.init(x:-0.062,y:-a),
                                              endPoint:.init(x:r,y:a)),lineWidth:0.00088)
        }
    }

    private func facets(_ c: inout GraphicsContext) {
        let n = 6+Int(colors.form*13)
        let step = 1.24/Double(n)
        func point(_ i:Int, _ j:Int) -> CGPoint {
            let v = Double(i*173+j*137)
            return .init(x:-0.62+step*(Double(i)+0.29*sin(v*1.3)), y:-0.62+step*(Double(j)+0.26*cos(v*0.7)))
        }
        let hues = [colors.first,colors.second,colors.third]
        func triangle(_ a:CGPoint, _ b:CGPoint, _ d:CGPoint, key:Int) {
            var p = Path()
            p.move(to:a)
            p.addLine(to:b)
            p.addLine(to:d)
            p.closeSubpath()
            let dist = hypot(a.x-0.13,a.y+0.07)
            let strength = max(0.14,1-1.6*dist)
            let face = abs(sin(Double(key)*17.11))
            let tone = hues[key % 3]
            let g = Gradient(colors:[colors.pigment(tone,value:strength*(0.6+0.4*face)),
                                     colors.pigment(tone,value:strength*(0.21+0.49*face))])
            c.fill(p,with:.linearGradient(g,startPoint:a,endPoint:d))
            c.stroke(p,with:.color(.white.opacity(0.11)),lineWidth:0.00045)
        }
        for y in 0..<n {
            for x in 0..<n {
                let key = x*7+y*13
                let a = point(x,y), b = point(x+1,y), e = point(x+1,y+1), d = point(x,y+1)
                triangle(a,b,d,key:key)
                triangle(d,b,e,key:key+2)
            }
        }
    }
}

struct PaletteControls: View {
    @Bindable var model: EdgeModel
    var body: some View {
        Block {
            SettingRow(icon:"paintpalette",title:model.l("Палитра фона","Wallpaper colors")) {
                HStack(spacing:8) {
                    ForEach(PaletteSet.allCases,id:\.self) { set in
                        Button { model.prefs.design.palette.recolor(set) } label: {
                            LinearGradient(colors:set.custom.swatches,startPoint:.topLeading,endPoint:.bottomTrailing)
                                .frame(width:39,height:26)
                                .clipShape(RoundedRectangle(cornerRadius:7))
                                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(.white.opacity(0.24)))
                        }.buttonStyle(.plain).help(model.label(set)).accessibilityLabel(model.label(set))
                    }
                    IconControl(symbol:"shuffle",label:model.l("Случайные цвета","Shuffle colors"),size:27) {
                        model.prefs.design.palette.shuffle()
                    }
                }
            }
            Rule()
            hue(title:model.l("Первый цвет","First color"),value:$model.prefs.design.palette.first)
            Rule()
            hue(title:model.l("Второй цвет","Second color"),value:$model.prefs.design.palette.second)
            Rule()
            hue(title:model.l("Третий цвет","Third color"),value:$model.prefs.design.palette.third)
            Rule()
            ValueRow(icon:"circle.hexagongrid",title:model.l("Форма рисунка","Pattern shape"),value:$model.prefs.design.palette.form,range:0...1,step:0.01)
            Rule()
            ValueRow(icon:"rotate.right",title:model.l("Поворот","Rotation"),value:$model.prefs.design.palette.angle,
                     suffix:"°",multiplier:360,range:0...1,step:1/72)
            Rule()
            ValueRow(icon:"drop",title:model.l("Насыщенность","Saturation"),value:$model.prefs.design.palette.saturation,range:0...1,step:0.01)
            Rule()
            ValueRow(icon:"sun.max",title:model.l("Свет","Light"),value:$model.prefs.design.palette.light,range:0.20...1,step:0.01)
        }
        HStack {
            Button(model.l("Вернуть цвета","Reset colors")) { model.prefs.design.palette = Palette() }
                .buttonStyle(EdgeButton())
            Spacer()
            Button(model.l("К сохранению сцен","Save as a scene")) { model.page = .scenes }.buttonStyle(EdgeButton(tint:model.tone))
        }
        Hint(text:model.l("У четырёх рисунков общая палитра. Чтобы запомнить разные варианты, сохраните их в «Сценах».",
                          "All four designs share one palette. Keep multiple versions by saving them in Scenes."))
    }

    private func hue(title:String,value:Binding<Double>) -> some View {
        SettingRow(icon:"swatchpalette",title:title) {
            HStack(spacing:11) {
                Circle().fill(model.prefs.design.palette.pigment(value.wrappedValue)).frame(width:23,height:23)
                VStack(spacing:4) {
                    Slider(value:value,in:0...1,step:1.0/360).controlSize(.small).accessibilityLabel(title)
                    LinearGradient(colors:(0...24).map{ Color(hue:Double($0)/24,saturation:0.86,brightness:1) },
                                   startPoint:.leading,endPoint:.trailing).frame(height:3).clipShape(Capsule())
                }.frame(width:208)
                Text("\(Int((value.wrappedValue*360).rounded()))°")
                    .font(.system(size:12,weight:.medium).monospacedDigit()).foregroundStyle(Color.muted).frame(width:38)
            }
        }
    }
}
