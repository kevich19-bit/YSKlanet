import SwiftUI

struct BoundPort:Hashable,Comparable,Sendable {
    let number:UInt16
    let family:UInt16
    static func < (lhs:Self,rhs:Self)->Bool {
        (lhs.number,lhs.family)<(rhs.number,rhs.family)
    }
    static func list(_ ports:ArraySlice<YSKBoundPort>)->[Self]? {
        guard ports.count<=128 else {return nil}
        var unique=Set<Self>()
        for item in ports {
            guard item.number>0,item.family==4 || item.family==6 else {return nil}
            unique.insert(Self(number:item.number,family:item.family))
        }
        return unique.sorted()
    }
}

struct PortDelta:Identifiable,Equatable {
    enum Difference {case present,added,missing,retained}
    enum Family:UInt16,CaseIterable,Identifiable {
        case both=0,v4=4,v6=6
        var id:UInt16 {rawValue}
        func title(_ ru:Bool)->String {
            self == .both ? (ru ? "Все":"All"):"IPv"+String(rawValue)
        }
    }
    let id:BoundPort
    let change:Difference
    static func compare(_ reference:[BoundPort]?,to sample:[BoundPort],filter:String,
                        family:Family = .both,changesOnly:Bool=false)->[Self] {
        let before=Set(reference ?? [])
        let now=Set(sample)
        return now.union(before).sorted().compactMap {item in
            guard family == .both || family.rawValue==item.family,
                  filter.isEmpty || String(item.number).hasPrefix(filter) else {return nil}
            let status:Difference
            if reference==nil {status = .present}
            else if !now.contains(item) {status = .missing}
            else if !before.contains(item) {status = .added}
            else {status = .retained}
            if changesOnly && status == .retained {return nil}
            return PortDelta(id:item,change:status)
        }
    }
}

struct PortReview:View {
    let desk:ConsoleModel
    private var inspector:AppInspector {desk.inspector}
    private func l(_ r:String,_ e:String)->String {desk.l(r,e)}
    private func label(_ status:PortDelta.Difference)->String {
        switch status {
        case .present:l("Виден","Visible")
        case .added:l("Появился","New")
        case .missing:l("Уже не виден","No longer visible")
        case .retained:l("Без изменений","Unchanged")
        }
    }
    var body:some View {
        DeskSection(title:l("Локальные порты TCP","Local TCP listeners")) {
            if let sample=inspector.usage,let ports=sample.ports {
                HStack(spacing:8) {
                    Text(l("Замер","Snapshot"))
                    Text(sample.measured.formatted(.dateTime.hour().minute().second())).font(.figures(12.5))
                    Spacer()
                    if inspector.reference==nil {
                        Button(l("Запомнить","Set baseline")){inspector.mark()}.buttonStyle(DeskAction())
                    } else {
                        Button(l("Сбросить","Clear baseline")){inspector.resetMarker()}.buttonStyle(DeskAction())
                    }
                    Button(l("Обновить","Refresh")){inspector.refresh()}.buttonStyle(DeskAction(main:true))
                }.padding(.vertical,10)
                if let before=inspector.reference {
                    HStack(spacing:7) {
                        Label(l("Сравнение с","Compared to"),systemImage:"pin")
                        Text(before.measured.formatted(.dateTime.hour().minute().second())).font(.figures(12))
                        Spacer()
                        if let ram=before.memory,let next=sample.memory {
                            let delta=Int64(clamping:next)-Int64(clamping:ram)
                            let bytes=ByteCountFormatter.string(fromByteCount:delta,countStyle:.memory)
                            Text((delta>0 ? "+":"")+bytes).font(.figures(12))
                        }
                    }.font(.planet(12)).foregroundStyle(Color.steel).padding(.bottom,9)
                }
                DeskDivider()
                @Bindable var selection=inspector
                let changes=inspector.comparisons
                HStack {
                    Text(l("Сейчас · ","Now · ")+String(ports.count)).font(.planet(12.5,625))
                    Picker(l("Протокол","Protocol"),selection:$selection.family) {
                        ForEach(PortDelta.Family.allCases) {family in Text(family.title(desk.ru)).tag(family)}
                    }.labelsHidden().pickerStyle(.segmented).frame(width:178)
                    Spacer()
                    TextField(l("Номер","Number"),text:Binding(get:{inspector.filter},set:{v in
                        inspector.filter=String(v.filter{$0.isASCII && $0.isNumber}.prefix(5))
                    })).frame(width:96).textFieldStyle(.roundedBorder)
                }.padding(.vertical,8)
                if inspector.reference != nil {
                    HStack {
                        Toggle(l("Только изменения","Changes only"),isOn:$selection.changesOnly)
                        Spacer()
                        let added=changes.filter{$0.change == .added}.count
                        let removed=changes.filter{$0.change == .missing}.count
                        Label(String(added),systemImage:"plus.circle").foregroundStyle(Color.ember)
                            .accessibilityLabel(l("Появилось ","New ")+String(added))
                        Label(String(removed),systemImage:"minus.circle").foregroundStyle(Color.steel)
                            .accessibilityLabel(l("Исчезло ","Missing ")+String(removed))
                    }.font(.planet(12.5,570)).padding(.bottom,10)
                }
                if changes.isEmpty {
                    let filtered=inspector.family != .both || !inspector.filter.isEmpty
                    let blank=inspector.changesOnly ? l("Изменений нет.","No changes."):l("Нет видимых портов.","No visible listeners.")
                    DeskFootnote(value:filtered ? l("По этому фильтру ничего нет.","No matches for this filter."):blank).padding(.bottom,9)
                } else {
                    LazyVStack(spacing:0) {
                        ForEach(changes) {row in
                            DeskDivider()
                            HStack(spacing:14) {
                                Text(String(row.id.number)).font(.figures(14,650)).textSelection(.enabled).frame(width:63,alignment:.leading)
                                Text("IPv"+String(row.id.family)).font(.figures(12)).foregroundStyle(Color.steel)
                                Spacer()
                                Text(label(row.change)).font(.planet(12.5,625))
                                    .foregroundStyle(row.change == .added ? Color.ember:Color.steel)
                            }.frame(height:33)
                        }
                    }
                }
            } else {
                DeskFootnote(value:inspector.usage==nil ?
                    l("Выберите свою программу и нажмите «Проверить».","Choose your app and select Inspect."):
                    l("Снимок недоступен или неполный. Повторите проверку.","Snapshot unavailable or incomplete. Try again."),
                             warn:inspector.usage != nil).padding(.vertical,10)
            }
        }
    }
}
