import SwiftUI

struct HomeDesk:View {
    let model:EdgeModel
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var skin:StudioSkin {model.skin}
    var body:some View {
        GeometryReader {frame in
            let wide=frame.size.width>=720
            ScrollView {
                VStack(spacing:0) {
                    HStack(spacing:12) {
                        VStack(alignment:.leading,spacing:9) {
                            Text(model.homeDate).font(.planet(13,575)).foregroundStyle(skin.muted)
                            Text(model.greeting).font(.planet(36,725)).tracking(-0.75)
                                .accessibilityAddTraits(.isHeader)
                            Text(l("Здесь можно настроить Mac и открыть нужный инструмент.",
                                   "Adjust your Mac or open a favorite tool."))
                                .font(.planet(14.5,500)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer(minLength:0)
                        if model.mark != .quiet {OrbitArt(model:model).frame(width:wide ? 164:120,height:142)}
                    }.frame(minHeight:156).padding(.horizontal,30).padding(.top,10)
                        .background(LinearGradient(colors:[skin.background,skin.highlight],startPoint:.leading,endPoint:.trailing))
                    Color.line.frame(height:1)
                    if wide {
                        HStack(alignment:.top,spacing:0) {
                            summary.padding(.horizontal,25).frame(width:min(520,frame.size.width*0.54))
                            Color.line.frame(width:1)
                            favorites.padding(.horizontal,25)
                        }.padding(.top,20)
                    } else {
                        VStack(spacing:24) {summary;favorites}.padding(22)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,24)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
    private var summary:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(l("Мой Mac","My Mac")).font(.planet(18,725))
                Spacer()
                Button {model.onOverview?()} label:{
                    Label(l("Мини-панель","Mini panel"),systemImage:"menubar.rectangle")
                        .foregroundStyle(skin.accent).font(.planet(13,650)).frame(minHeight:30).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            MacOverview(model:model)
        }
    }
    private var favorites:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(l("Избранное","Favorites")).font(.planet(18,725))
                Spacer()
                Button(l("Изменить","Edit")) {model.openMac(.catalog)}
                    .buttonStyle(.plain).foregroundStyle(skin.accent).font(.planet(13,650))
            }.frame(height:30).padding(.bottom,10)
            Color.line.frame(height:1)
            if model.emptyStarter {
                Button {model.showWelcome()} label:{
                    Label(l("Начать первый проект","Start your first project"),systemImage:"plus")
                        .font(.planet(13.5,650)).foregroundStyle(skin.accent).frame(minHeight:44)
                }.buttonStyle(.plain).disabled(model.projects.storageUnavailable)
            }
            ForEach(model.mac.favorites) {link in
                Button {model.follow(link)} label:{
                    HStack(spacing:12) {
                        Image(systemName:link.symbol).frame(width:22).font(.system(size:16)).foregroundStyle(skin.muted)
                        VStack(alignment:.leading,spacing:2) {
                            Text(link.title(model.ru)).font(.planet(14,650)).lineLimit(2)
                            Text(link.quickDetail(model.ru)).font(.planet(12.5,500)).foregroundStyle(skin.muted).lineLimit(2)
                        }.multilineTextAlignment(.leading)
                        Spacer(minLength:2)
                        Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold)).foregroundStyle(skin.muted)
                    }.padding(.horizontal,6).frame(minHeight:55).contentShape(Rectangle())
                }.buttonStyle(QuickPress())
                Color.line.frame(height:1)
            }
            Button {model.openMac(.catalog)} label:{
                Label(l("Все инструменты","All tools"),systemImage:"square.grid.3x3")
                    .font(.planet(13,650)).foregroundStyle(skin.accent).frame(minHeight:44)
            }.buttonStyle(.plain)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct IslandOverview:View {
    let model:EdgeModel
    var preview:Bool
    var body:some View {
        VStack(spacing:3) {
            HStack(spacing:8) {
                Text(model.greeting).font(.planet(16,725))
                Spacer(minLength:2)
                if model.prefs.metrics {Text(model.compactPower).font(.planet(12,575)).monospacedDigit().lineLimit(1)}
                Button {model.onOverview?()} label:{
                    Image(systemName:"arrow.up.right").font(.system(size:13,weight:.semibold))
                        .frame(width:26,height:26).foregroundStyle(model.tone).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(model.l("Мини-панель Mac","Mac mini panel"))
            }
            OverviewVolume(model:model,small:true)
            HStack(spacing:7) {
                Button {model.onOverview?()} label:{
                    Text(model.prefs.metrics ? model.networkSummary:model.l("Мини-панель Mac","Mac mini panel"))
                        .font(.planet(12,575)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                }.buttonStyle(.plain)
                Spacer(minLength:0)
                if model.isAwake {
                    Button {model.stopAwake()} label:{
                        Label(model.awakeBatteryWarning ? model.l("Разрешить сон","Allow sleep"):model.awakeRemaining,
                              systemImage:model.awakeBatteryWarning ? "exclamationmark.triangle":"cup.and.saucer")
                            .font(.planet(12,625)).foregroundStyle(model.tone).lineLimit(1).frame(height:26)
                    }.buttonStyle(.plain).help(model.l("Разрешить сон","Allow sleep"))
                } else {
                    Button {model.onOverview?()} label:{
                        Label(model.l("Не спать","Stay awake"),systemImage:"cup.and.saucer")
                            .font(.planet(12,625)).foregroundStyle(model.tone).frame(height:26)
                    }.buttonStyle(.plain)
                }
                IconControl(symbol:"play.fill",label:model.playTitle,tint:model.tone,size:26){model.startTimer()}
            }
        }.padding(.horizontal,12).frame(height:104).disabled(preview || !model.canUsePersonalUI)
            .background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:14))
    }
}
