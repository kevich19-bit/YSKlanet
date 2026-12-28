import Foundation
import CoreGraphics

extension EdgeChecks {
    static func designTests(_ check: (Bool,String)->Void) {
        perimeterChecks(check)
        let v1 = """
        {"language":"en","selected":"sakura","calendar":false,"desktop":true,"weather":false,
        "density":0.55,"island":true,"position":"automatic","scale":"medium","screen":"primary",
        "hover":true,"hoverDelay":0.28,"pointer":"ring","intensity":0.65,"flyout":true,
        "reduceMotion":false,"conserveEnergy":true,"focusMinutes":37,"chime":false,"metrics":true,
        "showWindow":true,"compactWidget":"memory"}
        """
        let old = Preferences.decode(Data(v1.utf8))
        check(old?.selected == .sakura && old?.pointer == .ring && old?.focusMinutes == 37,"1.0 data migration")
        check(old?.design == DesignOptions() && old?.gestures == GestureConfig(),"safe defaults after upgrade")
        check(old?.language == .en && old?.compactWidget == .memory && old?.desktop == true,"1.0 choices retained")
        check(Theme.allCases.count == 16 && Theme.allCases.filter(\.live).count == 4,"16 backgrounds")
        check(CollectionKind.allCases.flatMap(\.items) == Theme.allCases,"every theme in exactly one collection")
        for t in Theme.allCases {
            check(t.moving(Int.max).moving(-Int.max) == t,"extreme forward shift")
            check(t.moving(Int.min) == t.moving(Int.min % Theme.allCases.count),"extreme negative shift")
            check(ParticleKind.automatic.actual(t) != .automatic,"automatic particle assignment")
        }
        let f = DateComponents(year:2026,month:12,day:25)
        let calendar = Calendar(identifier:.gregorian)
        var working = Preferences()
        working.schedule = .season
        check(working.calendar && working.resolved(on:calendar.date(from:f)!) == .christmas,"seasonal schedule")
        working.schedule = .daylight
        for day in [0,5,8,19,23] {
            for night in [0,5,8,19,23] where day != night {
                working.design.dayStart = day
                working.design.nightStart = night
                for hour in 0...23 {
                    var value = f
                    value.hour = hour
                    let now = calendar.date(from:value)!
                    let span = (night - day + 24) % 24
                    let elapsed = (hour - day + 24) % 24
                    check(working.resolved(on:now) == (elapsed < span ? .pearl : .onyx),"day/night including midnight")
                }
            }
        }
        working.schedule = .hourly
        for h in 0..<24 {
            var value = f
            value.hour = h
            let expected = Theme.allCases[h % Theme.allCases.count]
            check(working.resolved(on:calendar.date(from:value)!) == expected,"hourly local schedule")
        }
        working.select(.plasma)
        check(!working.calendar && working.schedule == .fixed,"manual selection overrides schedule")
        var dirty = DesignOptions()
        dirty.size = .infinity
        dirty.pointerSize = 49
        dirty.shade = .nan
        dirty.drift = -.infinity
        dirty.dim = 4
        dirty.dayStart = 39
        dirty.nightStart = 45
        dirty.transitionTime = -1
        dirty.sanitize()
        check(dirty.size == DesignOptions().size && dirty.pointerSize == 1,"finite render limits")
        check(dirty.shade == DesignOptions().shade && dirty.drift == 0 && dirty.dim == 0.75,"safe opacity and wind")
        check(dirty.dayStart == 23 && dirty.nightStart == 11 && dirty.transitionTime == 0.15,"distinct bounded hours")
        var looks = SavedLook.empty
        for (i,preset) in Starter.allCases.enumerated() {
            var p = Preferences()
            p.language = .en
            p.screen = .external
            p.focusMinutes = 64
            p.gestures.rotate = .particles
            p.conserveEnergy = false
            preset.apply(to:&p)
            check(p.language == .en && p.screen == .external && p.focusMinutes == 64,"preset leaves nonvisual state")
            check(!p.conserveEnergy && p.gestures.rotate == .particles,"preset preserves accessibility and controls")
            check(p.desktop && p.island && p.schedule == .fixed,"preset enables design")
            if preset == .rise { check(p.weather && p.design.particle == .snow && p.design.wind == .up,"rising snow shortcut") }
            looks[i] = SavedLook(p,active:p.selected)
            let blob = try? JSONEncoder().encode(p)
            check((blob?.count ?? 4097) <= 4096 && Preferences.decode(blob) == p,"bounded preference round trip")
        }
        check(SavedLook.safeTitle("\nТест 5 \u{202e}! ") == "Тест 5","remove control characters in local scene names")
        check(SavedLook.safeTitle(String(repeating:"я",count:70))?.count == 24,"limited scene titles")
        check(SavedLook.safeTitle("!!") == nil,"fallback to preset name")
        looks[0]?.title = "Работа"
        for set in PaletteSet.allCases {
            var palette = set.custom
            palette.form = 0.79
            palette.angle = 0.32
            palette.recolor(.blush)
            check(palette.form == 0.79 && palette.angle == 0.32,"palette does not replace geometry")
            palette.shuffle()
            check([palette.first,palette.second,palette.third].allSatisfy{ (0...1).contains($0) },"bounded shuffle")
            palette.first = .nan
            palette.light = 0
            palette.angle = 2
            palette.form = -.infinity
            palette.sanitize()
            check(palette.first.isFinite && palette.form.isFinite && palette.light == 0.2 && palette.angle == 1,"palette validation")
        }
        let data = try? JSONEncoder().encode(looks)
        check(SavedLook.decode(data) == looks && (data?.count ?? 24_577) <= 24_576,"six saved looks")
        check(SavedLook.decode(Data("[]".utf8)) == SavedLook.empty,"reject wrong slot count")
        check(SavedLook.decode(Data(repeating:1,count:24_577)) == SavedLook.empty,"reject oversized look payload")
        check(SavedLook.decode(Data("{".utf8)) == SavedLook.empty,"reject invalid looks")
        var safe = Preferences()
        looks[1]?.apply(&safe)
        check(safe.focusMinutes == 25 && safe.screen == .primary && safe.language == .ru,"look cannot change personal settings")
        check(safe.gestures == GestureConfig() && safe.conserveEnergy,"look cannot replace gesture mapping")
        var p = Preferences()
        check(!p.samplesPosition,"no tracking by default")
        p.design.parallax = true
        check(!p.samplesPosition,"no parallax sampling without visible background")
        p.desktop = true
        check(p.samplesPosition,"parallax reads location only when used")
        p.desktop = false
        p.compactWidget = .eyes
        check(p.samplesPosition,"eyes enabled")
        p.island = false
        check(!p.samplesPosition,"absent island stops gaze sampling")
        p.design.wind = .cursor
        check(!p.samplesPosition,"inactive particles do not follow")
        p.weather = true
        check(p.samplesPosition,"pointer emitter")
        p = Preferences()
        p.design.clickPulse = true
        check(p.samplesPosition && p.needsPointer,"pulse is opt-in")
        for wind in Wind.allCases {
            for size in [CGSize.zero,CGSize(width:1728,height:1117),CGSize(width:5120,height:2160)] {
                for drift in [-1.0,0.0,1.0,Double.nan] {
                    let v = wind.vector(size:size,drift:drift)
                    check(v.angle.isFinite && v.distance > 0 && v.span >= 0,"valid emission")
                    switch wind {
                    case .up: check(v.source.y < 0 && sin(v.angle) > 0,"start below and rise")
                    case .down: check(v.source.y > size.height && sin(v.angle) < 0,"start above and fall")
                    case .left: check(v.source.x > size.width && cos(v.angle) < 0 && v.vertical,"leftward")
                    case .right: check(v.source.x < 0 && cos(v.angle) > 0 && v.vertical,"rightward")
                    case .out,.cursor: check(v.span == 0,"point emission")
                    }
                }
            }
        }
        let scene = CGSize(width:780,height:190)
        for k in 0..<18 {
            for axis in [Wind.up,.down,.right,.left] {
                let a = ParticlePreview.point(index:k,time:0,in:scene,wind:axis,drift:0,speed:0.36)
                let b = ParticlePreview.point(index:k,time:0.001,in:scene,wind:axis,drift:0,speed:0.36)
                switch axis {
                case .up: check(b.y < a.y,"rising snow moves up in top-origin preview")
                case .down: check(b.y > a.y,"falling snow moves down in preview")
                case .left: check(b.x < a.x,"leftward particles in preview")
                case .right: check(b.x > a.x,"rightward particles in preview")
                default: break
                }
            }
        }
        let maxed = SavedLook.empty.indices.map { _ -> SavedLook? in
            var custom = Preferences()
            custom.design.palette.shuffle()
            custom.design.perimeter=PerimeterOptions.preset(.garland)
            custom.globeFollows=false
            custom.design.palette.angle = 0.123456789012345
            custom.gestures.secondary = .toggleSnow
            custom.compactWidget = .eyes
            custom.acrossFullScreen = true
            custom.silenceMotion = true
            let encoded = try? JSONEncoder().encode(custom)
            check(Preferences.decode(encoded) == custom,"advanced preferences size and round-trip")
            var snapshot = SavedLook(custom,active:.mist)
            snapshot.title = SavedLook.safeTitle(String(repeating:"я",count:24))
            return snapshot
        }
        check(SavedLook.decode(try? JSONEncoder().encode(maxed)) == maxed,"six custom named scenes fit in local storage")
        var meter = GestureMeter()
        var config = GestureConfig()
        check(meter.read(.horizontal,dx:-2,dy:3,at:0,begin:true,config:config) == nil,"ignore tiny scroll")
        check(meter.read(.horizontal,dx:-24,dy:2,at:0.1,config:config) == GestureStep(kind:.horizontal,direction:1),"dominant axis")
        check(meter.read(.horizontal,dx:-65,dy:3,at:0.2,finish:true,config:config) == nil,"once per gesture")
        check(meter.read(.horizontal,dx:94,dy:0,at:0.3,momentum:true,config:config) == nil,"ignore momentum")
        check(meter.read(.horizontal,dx:0,dy:89,at:0.4,finish:true,config:config) == GestureStep(kind:.vertical,direction:-1),"vertical")
        check(meter.read(.pinch,dx:0,dy:0.16,at:1,begin:true,config:config)?.direction == 1,"spread")
        check(meter.read(.pinch,dx:0,dy:-0.2,at:1.2,begin:true,config:config)?.direction == -1,"pinch")
        check(meter.read(.rotate,dx:0,dy:22,at:2,begin:true,config:config)?.direction == -1,"turn")
        check(meter.read(.doubleTap,dx:0,dy:0,at:2.2,begin:true,config:config)?.direction == 1,"smart zoom")
        config.reverse = true
        check(meter.read(.rotate,dx:0,dy:22,at:3,begin:true,config:config)?.direction == 1,"inverted gesture")
        config.enabled = false
        check(meter.read(.rotate,dx:0,dy:95,at:4,begin:true,config:config) == nil,"gestures disabled")
        config.enabled = true
        check(GestureKind.mouse(3)?.sign == -1 && GestureKind.mouse(4)?.sign == 1,"Side button directions")
        check(GestureKind.mouse(2) == .middleButton && GestureKind.mouse(5) == nil,"Only supported local buttons")
        check(config[.middleButton] == .tools && config[.previousButton] == .pages,"Defaults on pre-v4 mappings")
        check(meter.read(.previousButton,dx:0,dy:0,at:5,begin:true,finish:true,config:config)?.direction == -1,"Reverse gestures leave named back button intact")
        for kind in GestureKind.allCases {
            for action in GestureAction.allCases {
                config[kind] = action
                check(config[kind] == action,"user mapping")
            }
        }
        var shake = ShakeMeter()
        let flips = [30.0,-32,45,-50,20,-50,40,-30].enumerated().map { shake.detect(dx:$1,at:Double($0)*0.07) }
        check(flips.filter { $0 }.count == 1,"shake fires once within cooldown")
        var quiet = ShakeMeter()
        for i in 0..<45 {
            check(!quiet.detect(dx:i.isMultiple(of:2) ? 5 : -5,at:Double(i)*0.05),"small jitter ignored")
        }
    }
}

extension EdgeChecks {
    static func perimeterChecks(_ check:(Bool,String)->Void) {
        let original=Preferences()
        check(!original.design.perimeter.enabled && !original.samplesPosition,"Edges off by default")
        for source in ProgressSource.allCases {
            var prefs=original
            prefs.design.perimeter=PerimeterOptions.preset(.progress)
            prefs.design.perimeter.source=source
            let data=try? JSONEncoder().encode(prefs)
            check(data.flatMap{Preferences.decode($0)}?.design.perimeter.source==source,"Progress source round trip")
            check(!source.title(true).isEmpty && !source.title(false).isEmpty,"Localize progress sources")
        }
        var bounded=PerimeterOptions.preset(.frost)
        bounded.intensity=10
        bounded.speed = .nan
        bounded.width = -.infinity
        bounded.sanitize()
        check(bounded.intensity==1 && bounded.width==0.45 && bounded.speed==0.44,"Finite edge controls")
        for broken:CGRect in [.null,.infinite,.zero,CGRect(x:0,y:0,width:40,height:32),
                              CGRect(x:0,y:0,width:32769,height:100)] {
            check(EdgeBand.layout(bounded,in:broken).isEmpty,"Reject degenerate edge frames")
        }
        let frames=[CGRect(x:0,y:30,width:1728,height:1024),CGRect(x:-2000,y:-505,width:1920,height:1080),
                    CGRect(x:970,y:1024,width:1060,height:1840),CGRect(x:-300,y:0,width:96,height:96)]
        for style in PerimeterStyle.allCases {
            check(style.colors.count==5 && !style.label(true).isEmpty && !style.summary(false).isEmpty,"Palette and labels")
            for placement in PerimeterPlacement.allCases {
                for width in [0.1,0.5,1.0] {
                    var p=PerimeterOptions.preset(style)
                    p.placement=placement
                    p.width=width
                    var prefs=original
                    prefs.design.perimeter=p
                    check(prefs.samplesPosition==p.follow,"Cursor sampling only when requested")
                    check(Preferences.decode(try? JSONEncoder().encode(prefs))==prefs,"Bounded edge preferences round trip")
                    let tryOn=TryOn(prefs:original,now:2,edges:p)
                    check(tryOn.proposed == prefs && tryOn.remaining(at:22)==0,"Edge preview independent of desktop and cursor presets")
                    var during=tryOn.proposed
                    during.weather.toggle()
                    let restored=tryOn.restored(during)
                    check(restored.design.perimeter==original.design.perimeter && restored.weather != original.weather,"Only edge options roll back")
                    for frame in frames {
                        let boxes=EdgeBand.layout(p,in:frame)
                        check(boxes.map(\.edge)==placement.edges,"Each selected edge once")
                        for band in boxes {
                            check(frame.contains(band.frame) && band.breadth<=52 && band.length>=96,"Thin contained strips")
                            check(band.projection(CGPoint(x:frame.midX,y:frame.midY))==band.length/2,
                                  "Projection handles negative and non-zero screen origins")
                            check(band.projection(CGPoint(x:CGFloat.infinity,y:CGFloat.nan)) == band.length/2,
                                  "Invalid pointer sample fallback")
                            check(band.rect(0,0,band.length,band.breadth)==CGRect(origin:.zero,size:band.frame.size),
                                  "Local coordinate directions agree")
                            for ratio in [0.0,0.25,0.5,0.75,1.0] {
                                let rect=band.rect(0,0,ratio*band.length,band.breadth/2)
                                check(rect.maxX<=band.frame.width && rect.maxY<=band.frame.height &&
                                    rect.minX>=0 && rect.minY>=0,"Progress never leaves perimeter")
                            }
                        }
                    }
                }
            }
        }
    }
}
