import SwiftUI

struct MacStudio:View {
    let model:EdgeModel
    private var desk:MacDesk {model.mac}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Text(model.title(.mac)).font(.planet(25,750)).tracking(-0.45)
                Spacer()
                if desk.page != .catalog {
                    Button {desk.page = .catalog} label:{
                        Label(l("Все функции","All tools"),systemImage:"square.grid.2x2")
                    }.buttonStyle(EdgeButton())
                }
                Button {model.openArrangement()} label:{
                    Label(l("Окна и мышь","Windows & mouse"),systemImage:"rectangle.split.2x1")
                }.buttonStyle(EdgeButton(tint:model.skin.accent))
            }.padding(.horizontal,26).padding(.top,30).padding(.bottom,19)
            HStack(spacing:0) {
                ForEach(MacPane.allCases) {pane in
                    Button {
                        guard pane != desk.page else {return}
                        let pages=MacPane.allCases
                        model.turn((pages.firstIndex(of:pane) ?? 0)>(pages.firstIndex(of:desk.page) ?? 0) ? 1:-1)
                        desk.page=pane
                    } label:{
                        HStack(spacing:5) {
                            if pane == .mirror && desk.mirror.active {Circle().fill(.green).frame(width:6,height:6)}
                            Text(pane.name(model.ru)).font(.planet(13,pane==desk.page ? 725:525))
                                .lineLimit(1).minimumScaleFactor(0.90)
                        }.foregroundStyle(pane==desk.page ? Color.white:model.skin.muted)
                            .padding(.bottom,12)
                            .overlay(alignment:.bottom) {
                                if pane==desk.page {model.skin.accent.frame(height:2)}
                            }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(pane==desk.page ? .isSelected:[])
                        .help(pane.name(model.ru))
                    if pane != .feed {Spacer(minLength:7)}
                }
            }.background(alignment:.bottom) {Color.line.frame(height:1)}.padding(.horizontal,26)
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    if model.work.launchError {
                        ToolHint(value:l("Нужна проверенная копия YSKlanet Windows из этого выпуска.",
                            "Choose the matching YSKlanet Windows from this release."),warning:true)
                    }
                    switch desk.page {
                    case .catalog:ModuleCatalog(model:model)
                    case .input:MacInputView(model:model)
                    case .cleaner:CleanFolderView(model:model)
                    case .apps:ApplicationLabView(model:model)
                    case .brew:BrewView(model:model)
                    case .mirror:MirrorView(model:model)
                    case .display:ScreenLabView(model:model)
                    case .feed:PulseView(model:model)
                    }
                }.frame(maxWidth:930,alignment:.leading).padding(.horizontal,26).padding(.vertical,21)
                    .frame(maxWidth:.infinity)
            }.id(desk.page).scrollBounceBehavior(.basedOnSize)
        }
    }
}

private enum CatalogScope:CaseIterable {
    case all,pinned,access
    func name(_ ru:Bool)->String {
        switch self {
        case .all:ru ? "Все":"All"
        case .pinned:ru ? "Избранное":"Favorites"
        case .access:ru ? "Доступ":"Access"
        }
    }
}

struct ModuleCatalog:View {
    let model:EdgeModel
    private var desk:MacDesk {model.mac}
    @State private var scope=CatalogScope.all
    @State private var previous:[StationLink]?
    @State private var group:ToolGroup?
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var matches:[StationLink] {
        let list=scope == .pinned ? desk.favorites:ToolGroup.allCases.flatMap{category in
            StationLink.allCases.filter{$0.group==category && (group==nil || group==category)}
        }
        return StationLink.matches(desk.search,among:list)
    }
    var body:some View {
        @Bindable var desk=desk
        let links=matches
        HStack(spacing:14) {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundStyle(model.skin.muted)
                TextField(l("Найти функцию","Find a tool"),text:$desk.search).textFieldStyle(.plain)
                    .onSubmit {if let first=links.first {model.follow(first)}}
                if !desk.search.isEmpty {
                    FlatIcon(symbol:"xmark.circle.fill",label:l("Очистить","Clear")) {desk.search=""}
                }
            }.padding(.horizontal,3).frame(height:34)
                .overlay(alignment:.bottom){Color.line.frame(height:1)}
            Picker(l("Показать","Show"),selection:$scope) {
                ForEach(CatalogScope.allCases,id:\.self) {s in Text(s.name(model.ru)).tag(s)}
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:286)
        }
        if scope == .access {
            ToolHint(value:l("Здесь указано, что понадобится при использовании функции. Список не запрашивает системные разрешения.",
                             "These are requirements for using each feature. Browsing does not request permissions."))
        } else if desk.search.isEmpty && (group==nil || scope == .pinned) {
            HStack(spacing:12) {
                Text(l("Избранное","Favorites")).font(.planet(15,700))
                Text("\(desk.favorites.count) / 8").font(.figures(12)).foregroundStyle(model.skin.muted)
                Spacer(minLength:8)
                if let before=previous {
                    Button(l("Вернуть","Undo")) {
                        desk.setFavorites(before);previous=nil
                    }.buttonStyle(EdgeButton())
                }
                Menu {
                    Button(desk.hasProjectSet ? l("Использовать общий набор","Use global favorites"):l("Свой набор для проекта","Customize this project")) {
                        previous=nil
                        desk.projectSet(!desk.hasProjectSet)
                        scope = .pinned
                    }.disabled(model.projects.storageUnavailable)
                    Divider()
                    ForEach(StarterSet.allCases) {preset in
                        Button(preset.name(model.ru)) {
                            previous=desk.favorites
                            desk.setFavorites(preset.links)
                            scope = .pinned
                        }
                    }
                } label:{Label(l("Выбрать набор","Choose a set"),systemImage:"square.stack")}
                    .menuStyle(.borderlessButton).fixedSize().tint(model.skin.accent)
            }
            .onChange(of:model.project.id){_,_ in previous=nil}
            if scope == .pinned {
                Block {
                    SettingRow(icon:"folder",title:l("Свои инструменты проекта","Project favorites"),
                               detail:desk.hasProjectSet ? l("Изменения относятся только к «","Editing only “")+model.project.title+l("». При отключении вернётся общий набор.","”. Turning this off restores global favorites."):
                                  l("Сейчас используется общий набор. Включите, чтобы настроить этот проект отдельно.","Global favorites are in use. Turn on to customize just this project.")) {
                        Toggle("",isOn:Binding(get:{desk.hasProjectSet},set:{enabled in
                            previous=nil;desk.projectSet(enabled)
                        })).toggleStyle(.switch).labelsHidden().disabled(model.projects.storageUnavailable)
                            .accessibilityLabel(l("Свои инструменты проекта","Project favorites"))
                    }
                }
            }
            if scope == .all && !desk.favorites.isEmpty {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:245),spacing:26)],alignment:.leading,spacing:0) {
                    ForEach(Array(desk.favorites.enumerated()),id:\.element.id) {i,link in
                        FavoriteRow(link:link,model:model,index:i)
                    }
                }
            }
            if scope == .pinned {
                ToolHint(value:l("Порядок совпадает с панелью в строке меню и клавишами Hyper. Изменение набора выключит эти сочетания.",
                                 "This order is used by the menu panel and Hyper keys. Editing the set disables those shortcuts."))
            }
        }
        if scope != .pinned {
            HStack {
                Text(scope == .access ? l("Разрешения и данные","Access & data"):l("Инструменты","Tools")).font(.planet(15,700))
                Text("\(links.count)").font(.figures(12)).foregroundStyle(model.skin.muted)
                Spacer()
                Menu {
                    Button(l("Все разделы","All sections")){group=nil}
                    Divider()
                    ForEach(ToolGroup.allCases){choice in
                        Button(choice.title(model.ru)){group=choice}
                    }
                } label:{Text(group?.title(model.ru) ?? l("Все разделы","All sections"))}
                    .menuStyle(.borderlessButton).fixedSize()
            }
        }
        if links.isEmpty {
            ToolHint(value:scope == .pinned && desk.search.isEmpty ?
                l("Нажмите звезду рядом с инструментом в разделе «Все».","Star a tool in the All tab."):
                l("По этому запросу ничего нет.","No matching tools."))
        } else {
            LazyVStack(alignment:.leading,spacing:0) {
                ForEach(Array(links.enumerated()),id:\.element.id) {i,link in
                    if scope != .pinned && group==nil && (i==0 || links[i-1].group != link.group) {
                        Text(link.group.title(model.ru)).font(.planet(12.5,600)).foregroundStyle(model.skin.muted)
                            .padding(.top,i>0 ? 20:0).padding(.bottom,9).accessibilityAddTraits(.isHeader)
                        Color.line.frame(height:1)
                    } else if i>0 {Rule()}
                    ModuleLine(model:model,link:link,editing:scope == .pinned,access:scope == .access)
                }
            }
        }
    }
}

private struct ModuleLine:View {
    let model:EdgeModel
    let link:StationLink
    let editing:Bool
    let access:Bool
    @State private var hover=false
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    var body:some View {
        let desk=model.mac
        let chosen=desk.favorites.contains(link)
        HStack(spacing:12) {
            Button {model.follow(link)} label:{
                HStack(spacing:13) {
                    Image(systemName:link.symbol).frame(width:28).font(.system(size:16,weight:.medium))
                        .foregroundStyle(hover ? model.skin.accent:model.skin.muted)
                    VStack(alignment:.leading,spacing:2) {
                        Text(link.title(model.ru)).font(.planet(14,650)).lineLimit(1)
                        Text(access ? link.disclosure(model.ru):link.detail(model.ru))
                            .font(.planet(12)).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                            .foregroundStyle(model.skin.muted)
                    }
                    Spacer(minLength:3)
                    if !editing {
                        Image(systemName:"chevron.right").font(.system(size:11,weight:.semibold))
                            .foregroundStyle(hover ? Color.white:model.skin.muted)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).onHover{hover=$0}
            if editing {
                FlatIcon(symbol:"arrow.up",label:l("Поднять","Move up")) {desk.shift(link,-1)}
                    .disabled(desk.favorites.first==link)
                FlatIcon(symbol:"arrow.down",label:l("Опустить","Move down")) {desk.shift(link,1)}
                    .disabled(desk.favorites.last==link)
            }
            let full = !chosen && desk.favorites.count>=8
            FlatIcon(symbol:chosen ? "star.fill":"star",
                     label:full ? l("Уберите одну из восьми звёзд","Remove a favorite to add another"):
                        (chosen ? l("Убрать из избранного","Unstar"):l("Добавить в избранное","Star")),
                     color:chosen ? model.skin.accent:model.skin.muted) {desk.pin(link)}
                .disabled(full)
        }.padding(.horizontal,4).padding(.vertical,9).frame(minHeight:55)
            .background(hover ? Color.white.opacity(0.04):.clear)
    }
}

private struct FavoriteRow:View {
    let link:StationLink
    let model:EdgeModel
    let index:Int
    @State private var hover=false
    var body:some View {
        Button {model.follow(link)} label:{
            HStack(spacing:10) {
                Text(String(format:"%02d",index+1)).font(.figures(11.5,575)).foregroundStyle(model.skin.accent)
                Text(link.title(model.ru)).font(.planet(13.5,575)).lineLimit(1)
                Spacer(minLength:0)
                Image(systemName:"arrow.up.right").font(.system(size:11,weight:.medium))
                    .foregroundStyle(hover ? model.skin.accent:model.skin.muted)
            }.padding(.horizontal,4).frame(maxWidth:.infinity).frame(height:37)
            .background(hover ? model.skin.accent.opacity(0.075):Color.clear)
            .overlay(alignment:.bottom){Color.line.frame(height:1)}
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover=$0}.help(link.detail(model.ru))
    }
}
