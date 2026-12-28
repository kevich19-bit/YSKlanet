import SwiftUI

/// Cumulative input and output for one unique status record. Input includes
/// cached tokens if a reporter counts those. Budget is a user-defined target,
/// unrelated to account limits or billing. No inference from elapsed time.
struct TokenSnapshot:Codable,Equatable,Sendable {
    let input:Int
    let output:Int
    var budget:Int?
    static let ceiling=1_000_000_000
    var valid:Bool {
        (0...Self.ceiling).contains(input) && (0...Self.ceiling).contains(output) &&
        (budget.map{(1...2*Self.ceiling).contains($0)} ?? true)
    }
    var total:Int {valid ? input+output:0}
    var reached:Bool {valid && budget.map{total >= $0} == true}
    var fill:Double {
        guard valid,let budget else {return 0}
        return min(1,Double(total)/Double(budget))
    }
    static func digits(_ n:Int)->String {
        let fmt=NumberFormatter()
        fmt.numberStyle = .decimal
        fmt.groupingSize=3;fmt.groupingSeparator="\u{202F}"
        return fmt.string(from:NSNumber(value:n)) ?? String(n)
    }
    var compact:String {
        let number=Double(total)
        if number>=1e9 {return String(format:"%.1fB",number/1e9)}
        if number>=1e6 {return String(format:"%.1fM",number/1e6)}
        if number>=1000 {return String(format:"%.1fk",number/1000)}
        return String(total)
    }
}

struct AgentReport {
    private(set) var jobs:[AIJob]=[]
    private(set) var input=0
    private(set) var output=0
    private(set) var reached=0
    private(set) var unreported=0
    var total:Int {input+output}
    init(_ list:[AIJob]) {
        var seen=Set<String>()
        for job in list.sorted(by:{$0.updated>$1.updated}) where seen.insert(job.id).inserted {
            guard let usage=job.usage,usage.valid else {unreported+=1;continue}
            jobs.append(job)
            input+=usage.input;output+=usage.output
            if usage.reached {reached+=1}
        }
        jobs.sort{
            let a=$0.usage?.total ?? 0,b=$1.usage?.total ?? 0
            return a==b ? $0.id<$1.id:a>b
        }
    }
}

struct AgentUsageView:View {
    let model:EdgeModel
    let jobs:[AIJob]
    let example:Bool
    let show:(AIJob)->Void
    @State private var agent=""
    private var skin:StudioSkin {model.skin}
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var agents:[String] {Array(Set(jobs.compactMap{$0.usage==nil ? nil:$0.agent})).sorted()}
    var body:some View {
        let report=AgentReport(agent.isEmpty ? jobs:jobs.filter{$0.agent==agent})
        VStack(alignment:.leading,spacing:13) {
            HStack(spacing:8) {
                Text(l("Токены по задачам","Tokens by task")).font(.planet(19,725))
                if example {
                    Text(l("Пример","Example")).font(.planet(12,600)).foregroundStyle(skin.accent)
                }
                Spacer()
                if !agents.isEmpty {
                    Picker(l("Агент","Agent"),selection:$agent) {
                        Text(l("Все агенты","All agents")).tag("")
                        ForEach(agents,id:\.self){name in Text(name).tag(name)}
                    }.labelsHidden().frame(maxWidth:175)
                }
            }
            if report.jobs.isEmpty {
                VStack(spacing:11) {
                    Image(systemName:"number.square").font(.system(size:29)).foregroundStyle(skin.accent)
                    Text(l("Источник не передал счётчики","No counters reported")).font(.planet(16,675))
                    Text(l("Добавьте к команде set два числа — входные и выходные токены за задачу.",
                           "Include cumulative input and output counts for a task in the set command."))
                        .multilineTextAlignment(.center).foregroundStyle(skin.muted)
                    Text("--tokens 1200 350 --token-budget 5000").font(.figures(13,575)).textSelection(.enabled)
                        .padding(10).background(skin.surface,in:RoundedRectangle(cornerRadius:7))
                }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                HStack(spacing:12) {
                    figure(l("Всего","Total"),report.total)
                    figure(l("На входе","Input"),report.input)
                    figure(l("На выходе","Output"),report.output)
                }.padding(14).background(skin.surface,in:RoundedRectangle(cornerRadius:11))
                HStack(spacing:10) {
                    Text(l("С данными","Reported")+" · \(report.jobs.count)")
                    Text(l("Без данных","Missing")+" · \(report.unreported)").foregroundStyle(skin.muted)
                    Spacer()
                    if report.reached>0 {
                        Label(l("Достигнут порог","At threshold")+" · \(report.reached)",systemImage:"flag")
                            .foregroundStyle(skin.accent)
                    }
                }.font(.planet(12,600))
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(report.jobs) {job in
                            if let usage=job.usage {
                                Button{show(job)} label:{
                                    row(job,usage,total:report.total)
                                }.buttonStyle(.plain)
                                Color.line.frame(height:1)
                            }
                        }
                    }
                }
            }
            Text(l("Итог по последним данным каждой карточки. Порог задаёт автор задачи. Баланс и тариф сервиса здесь не учитываются.",
                   "Each task contributes its latest reported counts. Thresholds belong to tasks. This does not track account credits or billing."))
                .font(.planet(12)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(.horizontal,25).padding(.vertical,16)
            .foregroundStyle(.white).font(.planet(13)).background(skin.background)
            .onChange(of:agents){_,list in if !list.contains(agent){agent=""}}
    }
    private func figure(_ label:String,_ number:Int)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(label).font(.planet(12,575)).foregroundStyle(skin.muted)
            Text(TokenSnapshot.digits(number)).font(.figures(21,625)).lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func row(_ job:AIJob,_ usage:TokenSnapshot,total:Int)->some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:10) {
                Image(systemName:job.glyph).foregroundStyle(skin.accent).frame(width:17)
                Text(job.title).font(.planet(14,650)).lineLimit(1)
                Spacer()
                if usage.reached {Image(systemName:"flag.fill").foregroundStyle(skin.accent)}
                Text(TokenSnapshot.digits(usage.total)).font(.figures(14,625))
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(skin.muted)
            }
            HStack(spacing:7) {
                Text(job.agent+" · "+job.project).lineLimit(1)
                Spacer()
                if let budget=usage.budget {
                    Text(l("Порог","Target")+" "+TokenSnapshot.digits(budget)).lineLimit(1)
                }
            }.font(.planet(12,525)).foregroundStyle(skin.muted)
            GeometryReader {geo in
                let base=Double(max(1,total))
                HStack(spacing:0){
                    skin.accent.frame(width:geo.size.width*Double(usage.input)/base)
                    skin.muted.frame(width:geo.size.width*Double(usage.output)/base)
                }.frame(maxWidth:.infinity,alignment:.leading).background(skin.surface)
            }.frame(height:4).clipShape(Capsule()).accessibilityHidden(true)
        }.padding(.vertical,12).contentShape(Rectangle())
            .accessibilityLabel(job.title+" · "+TokenSnapshot.digits(usage.total)+" "+l("токенов","tokens"))
    }
}
