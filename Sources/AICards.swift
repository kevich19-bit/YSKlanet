import SwiftUI

extension AIState {
    var color: Color {
        switch self {
        case .running: .ice
        case .failed, .blocked: Color(hex:0xff9088)
        case .waiting, .review: .solar
        case .queued, .deferred: Color(hex:0xbab1ff)
        case .complete: Color(hex:0x68e4b7)
        case .cancelled: .muted
        }
    }
}

struct AIMeter: View {
    let value: Int
    let color: Color
    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(Color.white.opacity(0.10))
            Capsule().fill(color).frame(width: proxy.size.width * CGFloat(value) / 100)
        }.frame(height:3).accessibilityHidden(true)
    }
}

extension AIJob {
    var glyph: String {
        let name = agent.lowercased()
        if name.contains("codex") { return "chevron.left.forwardslash.chevron.right" }
        if name.contains("рендер") || name.contains("render") || name.contains("ffmpeg") { return "film" }
        if name.contains("аналит") || name.contains("research") { return "chart.xyaxis.line" }
        if name.contains("сценар") || name.contains("writ") { return "pencil.line" }
        if name.contains("звук") || name.contains("audio") { return "waveform" }
        if name.contains("дизайн") || name.contains("art") { return "paintbrush.pointed" }
        return "terminal"
    }
}

struct AIIsland: View {
    let model: EdgeModel
    var body: some View {
        if let job = model.islandAI ?? (model.prefs.hideIslandContent || model.ai.unavailable ? nil : model.ai.history.first) {
            let stale = job.inactive(model.date)
            let color: Color = stale ? .muted : job.state.color
            HStack(spacing:10) {
                Button { model.revealSummary(job.id) } label: {
                    VStack(alignment:.leading,spacing:6) {
                        HStack(spacing:6) {
                            Image(systemName:job.glyph)
                            Text(job.agent).lineLimit(1)
                            Spacer(minLength:2)
                            Text(stale ? model.l("Нет обновлений","No updates") : job.state.label(model.prefs.language))
                            if let p = job.progress, !stale { Text("\(p)%").monospacedDigit().bold() }
                        }.font(.system(size:12,weight:.medium)).foregroundStyle(color)
                        Text(job.title).font(.system(size:15,weight:.semibold)).lineLimit(1)
                        HStack(spacing:6) {
                            Text(job.detail).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(1)
                            Spacer(minLength:0)
                            if let usage=job.usage {
                                Label(usage.compact,systemImage:usage.reached ? "flag.fill":"number")
                                    .font(.figures(11,575)).foregroundStyle(usage.reached ? Color.solar:Color.muted)
                                    .fixedSize().help(model.l("Токены задачи","Task tokens"))
                            }
                        }
                        if let p = job.progress, !stale { AIMeter(value:p,color:color).padding(.top,3) }
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if model.ai.active.count > 1 && model.ai.finished == nil && model.ai.attention==nil {
                    VStack(spacing:4) {
                        FlatIcon(symbol:"chevron.up",label:model.l("Предыдущая задача","Previous task")) { cycle(job,-1) }
                        FlatIcon(symbol:"chevron.down",label:model.l("Следующая задача","Next task")) { cycle(job,1) }
                    }
                } else {
                    FlatIcon(symbol:"arrow.up.right",label:model.title(.ai),color:color) {model.revealSummary(job.id)}
                }
            }.padding(.horizontal,14).frame(maxWidth:.infinity).frame(height:104)
                .background(LinearGradient(colors:[Color(hex:0x142d4b),Color(hex:0x09192c)],startPoint:.topLeading,endPoint:.bottomTrailing),
                            in: RoundedRectangle(cornerRadius:14))
        } else {
            Button { model.openAI() } label: {
                Label(model.title(.ai),systemImage:model.prefs.hideIslandContent ? "eye.slash" : "list.bullet.rectangle")
            }.buttonStyle(EdgeButton(large:true)).frame(height:104)
        }
    }
    private func cycle(_ current: AIJob, _ step: Int) {
        let jobs = model.ai.active
        guard let index = jobs.firstIndex(of:current) else { return }
        model.ai.selected = jobs[(index + step + jobs.count) % jobs.count].id
    }
}

struct AIDetail: View {
    let model: EdgeModel
    let id: String
    let example: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var error = false
    @State private var expandedTrail = false
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var record:AIJob? {
        (example ? AICenter.examples(model) : model.ai.jobs).first{$0.id==id}
    }
    private var slot:ActivityRoute {.job(id)}
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                Image(systemName:record?.glyph ?? "terminal")
                Text(record?.agent ?? l("Задача","Task")).font(.planet(14,650)).lineLimit(1)
                if let job=record {
                    Text("·")
                    Text(job.project).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength:5)
                Button(l("Закрыть","Close")){dismiss()}.keyboardShortcut(.cancelAction).buttonStyle(EdgeButton())
            }.foregroundStyle(skin.muted).padding(.horizontal,22).frame(height:60)
            Color.line.frame(height:1)
            if let job=record {
                let samples=example ? []:model.ai.trail(for:job)
                let height:CGFloat = job.usage != nil || !samples.isEmpty || job.detail.count>200 ? 351:215
                ScrollView {
                    VStack(alignment:.leading,spacing:15) {
                        Text(job.title).font(.planet(22,700)).tracking(-0.4).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        Text(job.detail).font(.planet(14,500)).lineSpacing(3).textSelection(.enabled)
                            .fixedSize(horizontal:false,vertical:true).foregroundStyle(Color.white.opacity(0.9))
                        let stale=job.inactive(model.date) || model.ai.unavailable && !example
                        HStack(spacing:8) {
                            Label(stale ? l("Проверьте статус","Check status"):job.state.label(model.prefs.language),
                                  systemImage:stale ? "clock":job.state.symbol).foregroundStyle(stale ? skin.accent:job.state.color)
                            if let p = job.progress,!stale {Text("\(p)%").font(.figures(13,650))}
                            Spacer()
                            Text(job.date,format:.dateTime.day().month().hour().minute().second()).foregroundStyle(skin.muted)
                        }.font(.planet(13,600))
                        if let p=job.progress,!stale { AIMeter(value:p,color:job.state.color) }
                        if stale {
                            Text(l("Показана последняя запись. Проверьте время и источник обновлений.",
                                   "Showing the last report. Check the timestamp and source.")).foregroundStyle(skin.accent)
                        }
                        if samples.count>1 {timeline(samples)}
                        if let usage=job.usage {counter(usage)}
                        if error {Text(l("Файл недоступен","File unavailable")).foregroundStyle(skin.accent)}
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(22)
                }.scrollBounceBehavior(.basedOnSize).frame(height:height)
                if !example && !model.ai.unavailable {
                    Color.line.frame(height:1)
                    actions(job).frame(height:59).padding(.horizontal,22)
                }
            } else {
                Text(l("Задача больше недоступна","Task no longer available")).padding(24)
            }
        }.frame(width:493).font(.planet(13,525)).background(skin.background).foregroundStyle(.white)
            .preferredColorScheme(.dark).environment(\.studioSkin,skin)
            .onChange(of:model.background.epoch){dismiss()}
    }

    private func counter(_ usage:TokenSnapshot)->some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(l("Токены","Tokens")).font(.planet(13.5,675))
                Spacer()
                Text(TokenSnapshot.digits(usage.total)).font(.figures(14,675))
            }
            HStack {
                Text(l("Вход","Input")+" "+TokenSnapshot.digits(usage.input))
                Text(l("Выход","Output")+" "+TokenSnapshot.digits(usage.output))
                Spacer()
                if let budget=usage.budget {Text(l("Порог","Target")+" "+TokenSnapshot.digits(budget))}
            }.foregroundStyle(skin.muted).font(.planet(12))
            if usage.budget != nil {
                ProgressView(value:usage.fill).tint(skin.accent)
                if usage.reached {Text(l("Порог задачи достигнут","Task threshold reached")).foregroundStyle(skin.accent)}
            }
        }.padding(13).background(skin.rail,in:RoundedRectangle(cornerRadius:9))
    }
    private func timeline(_ samples:[TaskChange])->some View {
        VStack(alignment:.leading,spacing:7) {
            Color.line.frame(height:1)
            HStack {
                Text(l("Последние изменения","Recent changes")).font(.planet(13,650))
                Spacer()
                if samples.count>3 {
                    Button {
                        expandedTrail.toggle()
                    } label:{
                        Label(expandedTrail ? l("Свернуть","Show less"):l("Все за час","All in last hour")+" · "+String(samples.count),
                              systemImage:expandedTrail ? "chevron.up":"chevron.down")
                    }.buttonStyle(.plain).foregroundStyle(skin.accent).help(l("Изменения за последний час","Updates in the last hour"))
                } else {
                    Text(l("За час","Last hour")).foregroundStyle(skin.muted)
                }
            }.padding(.vertical,3)
            if samples.compactMap(\.percentage).count>=2 {
                ProgressTrace(data:samples,accent:skin.accent).frame(height:44)
            }
            ForEach(Array(samples.suffix(expandedTrail ? samples.count:3).reversed().enumerated()),id:\.offset){_,point in
                HStack(spacing:10){
                    Text(point.at,format:.dateTime.hour().minute().second()).font(.figures(11.5,500)).foregroundStyle(skin.muted)
                    Text(point.phase.label(model.prefs.language)).font(.planet(12.5)).foregroundStyle(point.phase.color)
                    Spacer()
                    if let p=point.percentage {Text("\(p)%").font(.figures(12,575))}
                }
            }
        }
    }

    private func actions(_ job:AIJob)->some View {
        HStack(spacing:9) {
            let pinned=model.background.order==slot
            if !job.state.closed {
                Button(pinned ? l("Открепить","Unpin"):l("В мини-панель","Mini panel")) {
                    model.mac.choices.setActivity(.jobs,show:true)
                    model.pinActivity(slot)
                    if !pinned {model.background.showPanel?()}
                    dismiss()
                }.buttonStyle(EdgeButton()).disabled(!model.mayFloatActivity)
            }
            Spacer(minLength:2)
            if job.result != nil {
                Button(l("Открыть результат","Open result")) {error = !model.ai.openResult(job)}.buttonStyle(EdgeButton(tint:skin.accent))
            } else if !job.state.closed {
                let island=model.ai.selected==job.id
                Button(island ? l("Снять с островка","Unpin from island"):l("На островок","Show on island")) {
                    model.ai.selected=island ? nil:job.id
                    if !island {model.presentAIIsland()}
                    dismiss()
                }.buttonStyle(EdgeButton(tint:skin.accent)).disabled(model.prefs.hideIslandContent || !model.running)
            } else {
                Text(l("Задача закрыта","Closed task")).foregroundStyle(skin.muted)
            }
        }
    }
}

/// A step plot deliberately makes no smooth progress estimates between real reports.
/// A missing percentage interrupts the trace. All points also have a textual equivalent.
struct ProgressTrace:View {
    let data:[TaskChange]
    let accent:Color
    var body:some View {
        Canvas {g,size in
            guard let start=data.first?.at,let end=data.last?.at,end>start,size.width>=6,size.height>=6 else {return}
            var last:CGPoint?
            for sample in data {
                guard let p=sample.percentage,(0...100).contains(p) else {last=nil;continue}
                let t=sample.at.timeIntervalSince(start)/end.timeIntervalSince(start)
                let point=CGPoint(x:3+(size.width-6)*max(0,min(1,t)),y:3+(size.height-6)*(1-Double(p)/100))
                if let last {
                    var path=Path()
                    path.move(to:last);path.addLine(to:CGPoint(x:point.x,y:last.y));path.addLine(to:point)
                    g.stroke(path,with:.color(accent.opacity(0.78)),style:StrokeStyle(lineWidth:1.4,lineJoin:.round))
                }
                let radius:Double=size.height>25 ? 2.4:1.65
                g.fill(Path(ellipseIn:CGRect(x:point.x-radius,y:point.y-radius,width:2*radius,height:2*radius)),with:.color(accent))
                last=point
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
