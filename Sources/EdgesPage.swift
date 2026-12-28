import SwiftUI

extension PerimeterStyle {
    var symbol:String {
        switch self {
        case .copper:"line.diagonal"
        case .aurora:"wind"
        case .frost:"snowflake"
        case .garland:"lightswitch.on"
        case .meteors:"sparkle"
        case .progress:"chart.bar.fill"
        }
    }
}

extension EdgeModel {
    func previewEdges(_ style:PerimeterStyle) {
        guard !suspended,deskSheet==nil else {return}
        page = .edges
        guard animating,tryOn==nil else {return}
        let current=prefs.design.perimeter
        var sample=PerimeterOptions.preset(style)
        sample.follow=sample.follow && current.follow
        sample.pulse=sample.pulse && current.pulse
        sample.behind=current.behind
        sample.safeArea=current.safeArea
        sample.reverse=current.reverse
        tryScene(edges:sample)
    }
    func selectPerimeter(_ next:PerimeterStyle) {
        let old=prefs.design.perimeter
        guard old.style != next else {return}
        let currentDefaults=PerimeterOptions.preset(old.style)
        var new=PerimeterOptions.preset(next)
        new.enabled=old.enabled
        new.safeArea=old.safeArea
        new.behind=old.behind
        new.reverse=old.reverse
        new.source=old.source
        if !old.follow {new.follow=false}
        if old.placement != currentDefaults.placement {new.placement=old.placement}
        if old.intensity != currentDefaults.intensity {new.intensity=old.intensity}
        if old.speed != currentDefaults.speed {new.speed=old.speed}
        if old.pulse != currentDefaults.pulse {new.pulse=old.pulse}
        prefs.design.perimeter=new
    }
}

struct EdgesPage:View {
    @Bindable var model:EdgeModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var skin:StudioSkin {model.skin}
    private var config:PerimeterOptions {model.prefs.design.perimeter}
    private var style:PerimeterStyle {config.style}
    private var meter:Bool {style == .progress}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var gauge:GaugeValue? {meter ? model.edgeGauge:nil}
    private var placement:Binding<PerimeterPlacement> {$model.prefs.design.perimeter.placement}

    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            preview
            HStack(spacing:4) {
                ForEach(PerimeterStyle.allCases,id:\.self) {item in styleButton(item)}
            }
            if !model.motion {MotionNote(model:model)}
            Block {
                CheckRow(icon:"rectangle.dashed",title:l("Оформить края экрана","Show edge effects"),
                    detail:model.displayName,value:$model.prefs.design.perimeter.enabled)
                if meter {
                    Rule()
                    SettingRow(icon:"chart.bar.fill",title:l("Что показывать","Progress source"),
                               detail:gaugeHint) {
                        Picker(l("Источник","Source"),selection:$model.prefs.design.perimeter.source) {
                            ForEach(ProgressSource.allCases) {option in Text(option.title(model.ru)).tag(option)}
                        }.labelsHidden().frame(width:186)
                    }
                }
                Rule()
                SettingRow(icon:"rectangle.on.rectangle",title:l("Где показывать","Placement")) {
                    Picker(l("Края","Edges"),selection:placement) {
                        ForEach(PerimeterPlacement.allCases,id:\.self) {p in Text(p.label(model.ru)).tag(p)}
                    }.labelsHidden().frame(width:186)
                }
                Rule()
                CheckRow(icon:"cursorarrow.motionlines",title:l("Следить за курсором","Follow pointer"),
                    detail:l("Блик перемещается вместе с указателем на этом экране.","The glint follows the pointer on this display."),
                    value:$model.prefs.design.perimeter.follow)
                Rule()
                CheckRow(icon:"rectangle.portrait.and.arrow.right",title:l("Блик при перелистывании","Page-change glint"),
                    detail:l("При смене страницы и срабатывании эффекта прокрутки.","When a page changes or a scroll effect fires."),
                    value:$model.prefs.design.perimeter.pulse)
            }
            Block {
                ValueRow(icon:"sun.max",title:l("Яркость эффекта","Intensity"),value:$model.prefs.design.perimeter.intensity)
                Rule()
                ValueRow(icon:"arrow.left.and.right",title:l("Ширина полосы","Band width"),value:$model.prefs.design.perimeter.width)
                if !meter || config.follow {
                    Rule()
                    ValueRow(icon:"speedometer",title:l("Скорость","Speed"),value:$model.prefs.design.perimeter.speed)
                }
                if style != .copper {
                    Rule()
                    CheckRow(icon:"arrow.up.arrow.down",title:style == .frost ? l("Снег снизу вверх","Rising snow"):
                            l("Обратное направление","Reverse direction"),value:$model.prefs.design.perimeter.reverse)
                }
            }
            Block {
                CheckRow(icon:"dock.rectangle",title:l("Свободные Dock и строка меню","Leave Dock and menu bar clear"),
                    detail:l("Отключите для рамки у самого края дисплея.","Turn off to reach the physical edges of the screen."),
                    value:$model.prefs.design.perimeter.safeArea)
                Rule()
                CheckRow(icon:"macwindow",title:l("Только за окнами","Behind windows only"),
                    detail:l("Эффект останется на рабочем столе.","Keep the effect on the desktop layer."),
                    value:$model.prefs.design.perimeter.behind)
            }
            HStack {
                Hint(icon:"hand.point.up.left",text:l("Клики проходят сквозь эффекты. Сохраните сцену для проекта во вкладке «Сцены».",
                                                  "Clicks pass through. Save a project look on the Scenes tab."))
                Spacer(minLength:4)
                Button(l("По умолчанию","Reset style")){
                    var base=PerimeterOptions.preset(style)
                    base.enabled=config.enabled
                    model.prefs.design.perimeter=base
                }.buttonStyle(EdgeButton())
            }
        }
    }
    private var gaugeHint:String {
        switch config.source {
        case .pinned:l("Закрепите строку в Центре задач. Выбор действует до конца сеанса.",
                       "Pin a row in Task Center for this session.")
        case .automatic:l("Сначала таймер, затем видео, сравнение файлов и задача агента.",
                          "Countdown first, then video, file review and an agent task.")
        case .timer:l("Только обратный отсчёт.","Countdown only.")
        case .comparison:l("По числу файлов или проверенных версий.","By number of files or versions checked.")
        case .jobs:l("Выбранная задача с прогрессом или первая активная с процентом.",
                     "Selected task with reported progress, or the first active one reporting it.")
        case .conversion:l("Текущий экспорт в YSKlanet.","Video export running in YSKlanet.")
        }
    }
    private var preview:some View {
        let live=model.settingsExposed && model.animating && !reduced && model.deskSheet==nil
        return ZStack {
            LinearGradient(colors:[Color(hex:0x07121F),Color(hex:0x162E49),Color(hex:0x0B182A)],
                           startPoint:.bottomLeading,endPoint:.topTrailing)
            PerimeterPreview(options:config,moving:live,progress:gauge?.fraction)
            VStack(spacing:6) {
                Text(style.label(model.ru)).font(.planet(24,725)).tracking(-0.45)
                Text(style.summary(model.ru)).font(.planet(13,525)).foregroundStyle(Color(hex:0xC0CFE3))
                    .multilineTextAlignment(.center).lineLimit(2).frame(maxWidth:385)
                if meter {
                    if let gauge {
                        HStack(spacing:6){
                            Text(gauge.title).font(.planet(12.5,625)).lineLimit(1)
                            Text("\(Int((gauge.fraction*100).rounded()))%").font(.figures(13,625))
                        }.foregroundStyle(skin.accent).frame(maxWidth:320)
                    } else {
                        Text(l("Нет доступного процента","No progress value available")).font(.planet(12,625)).foregroundStyle(skin.muted)
                    }
                }
            }.allowsHitTesting(false)
        }.frame(height:192).clipShape(RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.line,lineWidth:0.7).allowsHitTesting(false))
    }
    private func styleButton(_ item:PerimeterStyle)->some View {
        let selected=item==style
        return Button {
            model.selectPerimeter(item)
        } label:{
            VStack(spacing:7) {
                Image(systemName:item.symbol).font(.system(size:15,weight:.medium))
                    .foregroundStyle(selected ? skin.accent:skin.muted).frame(height:18)
                Text(item.label(model.ru)).lineLimit(1).minimumScaleFactor(0.9)
                    .font(.planet(12.5,selected ? 700:550)).foregroundStyle(selected ? .white:skin.muted)
            }.frame(maxWidth:.infinity).frame(height:61)
                .background(selected ? skin.surface:Color.clear,in:RoundedRectangle(cornerRadius:8))
                .overlay(alignment:.bottom){
                    if selected {Capsule().fill(skin.copper).frame(width:27,height:2)}
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[]).help(item.summary(model.ru))
    }
}
