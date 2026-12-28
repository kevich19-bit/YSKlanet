import CoreText
import Foundation
import SwiftUI
import Observation

/// The files travel with each app. A descriptor bound to the file makes the
/// result independent of user-installed fonts and does not install any font.
@MainActor enum PlanetType: String, CaseIterable {
    case ui = "Manrope"
    case data = "JetBrainsMono"
    case mark = "SpaceGrotesk"

    private static let weightAxis = NSNumber(value: 0x77676874)
    private static let descriptors: [PlanetType:CTFontDescriptor] = {
        var table = [PlanetType:CTFontDescriptor]()
        for face in PlanetType.allCases {
            guard let file = Bundle.main.url(forResource: face.rawValue, withExtension: "ttf", subdirectory: "Fonts"),
                  let list = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor],
                  let first = list.first else {continue}
            table[face] = first
        }
        return table
    }()
    private static let variations: [PlanetType:[Int:CTFontDescriptor]] = {
        var table = [PlanetType:[Int:CTFontDescriptor]]()
        for (face,descriptor) in descriptors {
            for weight in stride(from: 300, through: 800, by: 25) {
                let w = min(weight, face == .mark ? 700 : 800)
                let value = [weightAxis: NSNumber(value:w)] as CFDictionary
                let attrs = [kCTFontVariationAttribute:value] as CFDictionary
                table[face,default:[:]][weight] = CTFontDescriptorCreateCopyWithAttributes(descriptor,attrs)
            }
        }
        return table
    }()

    func face(_ points:CGFloat, weight:Int) -> CTFont? {
        let w = (min(800,max(300,weight)) + 12) / 25 * 25
        guard let descriptor = Self.variations[self]?[w] else {return nil}
        return CTFontCreateWithFontDescriptor(descriptor,points,nil)
    }

    func font(_ size: CGFloat, _ weight: Int) -> Font {
        if let ct = face(size,weight:weight) {return Font(ct)}
        return .system(size:size, weight:weight >= 600 ? .semibold : .regular,
                       design:self == .data ? .monospaced : .default)
    }
}


/// A face never installs fonts or changes the system choice. System faces are
/// resolved with public descriptors in this process only.
enum InterfaceFace:String,CaseIterable,Identifiable,Sendable {
    case native,manrope,rounded,avenir,editorial,technical
    var id:String {rawValue}
    var family:String {
        switch self {
        case .native:"SF Pro"
        case .manrope:"Manrope"
        case .rounded:"SF Rounded"
        case .avenir:"Avenir Next"
        case .editorial:"New York"
        case .technical:"JetBrains Mono"
        }
    }
    func description(_ ru:Bool)->String {
        switch self {
        case .native:ru ? "Системный":"System"
        case .manrope:ru ? "Как в Factory":"Factory"
        case .rounded:ru ? "Скруглённый":"Rounded"
        case .avenir:ru ? "Геометрический":"Geometric"
        case .editorial:ru ? "С засечками":"Serif headings"
        case .technical:ru ? "Моноширинный":"Mono headings"
        }
    }
    @MainActor func resolved(_ size:CGFloat,_ weight:Int)->CTFont {
        let w:NSFont.Weight = switch weight {
        case ..<475: .regular
        case ..<585: .medium
        case ..<685: .semibold
        case ..<775: .bold
        default: .heavy
        }
        let base=NSFont.systemFont(ofSize:size,weight:w)
        switch self {
        case .native:return base
        case .manrope:return PlanetType.ui.face(size,weight:weight) ?? base
        case .rounded,.editorial:
            if self == .editorial,size<15 {return base}
            if let d=base.fontDescriptor.withDesign(self == .rounded ? .rounded:.serif),
               let f=NSFont(descriptor:d,size:size) {return f}
        case .technical:
            if size>=15,let f=PlanetType.data.face(size*0.94,weight:weight) {return f}
        case .avenir:
            let suffix = weight<475 ? "Regular":weight<585 ? "Medium":weight<710 ? "DemiBold":"Bold"
            if let f=NSFont(name:"AvenirNext-"+suffix,size:size) {return f}
        }
        return base
    }
    @MainActor func font(_ size:CGFloat,_ weight:Int=550)->Font {Font(resolved(size,weight))}
}

@MainActor @Observable
final class ReadingStyle {
    static let key="YSKlanet.interfaceFont.v7"
    #if EDGE_TESTS || CONTROL_TESTS
    static let shared=ReadingStyle(defaults:nil)
    #else
    static let shared=ReadingStyle(defaults:.standard)
    #endif
    private let defaults:UserDefaults?
    private(set) var chosen:InterfaceFace
    init(defaults:UserDefaults?) {
        self.defaults=defaults
        chosen=defaults?.string(forKey:Self.key).flatMap(InterfaceFace.init(rawValue:)) ?? .native
    }
    func use(_ selection:InterfaceFace) {
        guard chosen != selection else {return}
        chosen=selection
        defaults?.set(selection.rawValue,forKey:Self.key)
    }
    func reset() {
        chosen = .native
        defaults?.removeObject(forKey:Self.key)
    }
}

@MainActor extension Font {
    static func planet(_ size:CGFloat, _ weight:Int = 500) -> Font {
        ReadingStyle.shared.chosen.font(size,weight)
    }
    static func figures(_ size: CGFloat, _ weight:Int = 500) -> Font {
        PlanetType.data.font(size,weight)
    }
    static func wordmark(_ size:CGFloat, _ weight:Int = 650) -> Font {
        PlanetType.mark.font(size,weight)
    }
}
