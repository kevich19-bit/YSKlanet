import SwiftUI

extension Compact {
    @ViewBuilder var project:some View {
        if concealed {
            privatePanel
        } else {
            let item=model.project
            let count=model.projects.book.projects.count
            HStack(spacing:4) {
                Text(item.title).font(.planet(18,750)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                if count>1 {
                    icon("chevron.left",l("Предыдущий проект","Previous project")){model.cycleProject(-1)}
                    icon("chevron.right",l("Следующий проект","Next project")){model.cycleProject(1)}
                }
                icon("calendar",l("План проектов","Project schedule")){navigate {model.openAgenda()}}
                icon("square.and.pencil",l("Открыть заметку","Open note"),active:true){go(.note)}
            }.padding(.leading,4)
            Button{navigate {model.resumeWork()}} label:{
                HStack(spacing:7) {
                    Image(systemName:"arrow.uturn.right").foregroundStyle(skin.accent)
                    Text(l("Продолжить работу","Resume work")).font(.planet(13,650))
                    Spacer()
                    Text("⌘R").font(.figures(12)).foregroundStyle(skin.muted)
                }.frame(height:25).padding(.horizontal,5).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if item.steps.isEmpty {
                hint(l("Для этого проекта ещё нет задач.","No tasks for this project yet."))
            } else {
                HStack(spacing:10) {
                    ProgressView(value:Double(item.completed)/Double(max(item.steps.count,1))).tint(skin.accent)
                    Text("\(item.completed) / \(item.steps.count)").font(.figures(12,575)).foregroundStyle(skin.muted)
                }.padding(.horizontal,4)
                let steps=Array((item.steps.filter{!$0.done}+item.steps.filter{$0.done}).prefix(5))
                group {
                    ForEach(steps) {task in
                        if task.id != steps.first?.id {separator(43)}
                        Button {model.toggleTask(task.id)} label:{
                            HStack(spacing:11) {
                                Image(systemName:task.done ? "checkmark.circle.fill":"circle")
                                    .font(.system(size:16)).foregroundStyle(task.done ? skin.accent:skin.muted).frame(width:19)
                                Text(task.title).lineLimit(2).strikethrough(task.done).multilineTextAlignment(.leading)
                                    .foregroundStyle(task.done ? skin.muted:Color.white)
                                Spacer(minLength:1)
                            }.padding(.horizontal,13).padding(.vertical,10).frame(minHeight:43).contentShape(Rectangle())
                        }.buttonStyle(QuickPress())
                            .accessibilityLabel(task.title)
                            .accessibilityValue(task.done ? l("Выполнено","Done"):l("Открыто","Open"))
                            .accessibilityHint(task.done ? l("Вернуть в работу","Reopen task"):l("Завершить","Mark complete"))
                    }
                }
            }
            links([.projects,.shelf,.watch,.assistant])
        }
    }
    var privatePanel:some View {
        VStack(spacing:13) {
            Image(systemName:"eye.slash").font(.system(size:26)).foregroundStyle(skin.accent)
            Text(l("Личные данные скрыты","Personal information hidden")).font(.planet(15,700))
            Text(l("Чтобы показать их здесь и на островке, нажмите на значок глаза внизу.",
                   "Use the eye button below to show content here and on the island."))
                .multilineTextAlignment(.center).foregroundStyle(skin.muted)
        }.padding(24).frame(maxWidth:.infinity).padding(.top,40)
    }

    var focus:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                heading(tab.name(model.ru))
                Spacer()
                if !concealed {
                    Text(model.project.title).font(.planet(12.5,575)).lineLimit(1)
                        .foregroundStyle(skin.muted).truncationMode(.middle).padding(.trailing,3)
                }
            }
            group {
                VStack(spacing:10) {
                    Text(model.timerTitle).font(.planet(13,575)).foregroundStyle(skin.muted)
                    Text(model.text).font(.figures(42,550)).tracking(-2)
                        .foregroundStyle(skin.accent).lineLimit(1).minimumScaleFactor(0.82)
                    ProgressView(value:model.timer.progress(model.seconds)).tint(skin.accent)
                        .accessibilityLabel(model.timerTitle)
                    HStack(spacing:9) {
                        Button {model.startTimer()} label: {
                            Label(model.playTitle,systemImage:model.timer.phase == .running ? "pause.fill":"play.fill")
                                .font(.planet(13,750)).frame(maxWidth:.infinity).frame(height:33)
                                .foregroundStyle(skin.ink).background(skin.accent,in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain)
                        Menu {
                            if model.timer.phase == .running || model.timer.phase == .paused {
                                Button(l("Сбросить текущий отсчёт","Reset current timer"),role:.destructive){model.resetTimer()}
                            } else {
                                ForEach([5,15,25,45,60,90],id:\.self){n in
                                    Button("\(n) "+l("минут","minutes")){model.resetTimer(n,mode:.countdown)}
                                }
                                Button(l("Секундомер","Stopwatch")){model.resetTimer(mode:.stopwatch)}
                            }
                        } label:{
                            Image(systemName:"ellipsis").frame(width:30,height:33)
                        }.menuStyle(.borderlessButton).frame(width:46).accessibilityLabel(l("Интервалы и сброс","Durations and reset"))
                    }.padding(.top,6)
                }.padding(16)
            }
            group {
                StayAwakeControl(model: model, compact: true)
            }
            links([.timer,.projects])
        }
    }
    @ViewBuilder var activity:some View {
        if concealed {
            privatePanel
        } else {
            heading(l("Экспорт","Exports"),detail:String(model.work.exports.items.count))
            if model.work.exports.items.isEmpty {
                hint(l("Добавьте файл, чтобы следить за его размером.","Choose a file to follow its size."))
            } else {
                group {
                    ForEach(model.work.exports.items) {item in
                        if item.id != model.work.exports.items.first?.id {separator()}
                        Button {go(.watch)} label:{
                            VStack(alignment:.leading,spacing:5) {
                                Text(item.title).font(.planet(13,650)).lineLimit(1).truncationMode(.middle)
                                HStack(spacing:4) {
                                    Text(item.signal.phase.label(model.ru)).font(.planet(12))
                                    Spacer(minLength:4)
                                    if let time=item.signal.eta {
                                        Text("≈ "+SessionTimer.format(time)).font(.figures(11))
                                    }
                                    Text(StudioFile.byteString(item.signal.size)).font(.figures(11))
                                }.foregroundStyle(skin.muted)
                            }.padding(12).contentShape(Rectangle())
                        }.buttonStyle(QuickPress())
                    }
                }
            }
            heading(tab.name(model.ru),detail:String(mac.feed.count))
            if mac.feed.rows.isEmpty {
                hint(mac.choices.personalFeed ?
                     l("Здесь видны события YSKlanet за последние 15 минут.","YSKlanet events from the past 15 minutes appear here."):
                     l("История отключена.","History is off."))
            } else {
                group {
                    ForEach(mac.feed.ordered.prefix(5)) {item in
                        if item.id != mac.feed.ordered.first?.id {separator(43)}
                        Button {navigate {model.goToPulse(item)}} label:{
                            HStack(spacing:10) {
                                Image(systemName:item.source.icon).foregroundStyle(skin.accent).frame(width:20)
                                Text(item.compact(model.ru)).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength:0)
                                Text(item.date.formatted(date:.omitted,time:.shortened)).font(.figures(11)).foregroundStyle(skin.muted)
                            }.padding(12).contentShape(Rectangle())
                        }.buttonStyle(QuickPress())
                    }
                }
            }
            links([.watch,.feed])
        }
    }
}
