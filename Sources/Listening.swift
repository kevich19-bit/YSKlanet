import AppKit
import AVFoundation
import Observation

struct Cue:Equatable,Sendable {
    let at:Double
    let until:Double?
    let text:String
    static func parse(_ raw:String)->[Cue] {
        guard raw.utf8.count<=512*1024 else {return []}
        var result=[Cue]()
        let cleaned=raw.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        if cleaned.contains("-->") {
            for block in cleaned.components(separatedBy:"\n\n").prefix(4000) {
                let lines=block.split(separator:"\n")
                guard let i=lines.firstIndex(where:{$0.contains("-->")}) else {continue}
                let range=lines[i].components(separatedBy:"-->")
                guard range.count==2,let a=timestamp(range[0]),
                      let next=range[1].split(whereSeparator:{ $0.isWhitespace }).first,
                      let b=timestamp(String(next)),a<b else {continue}
                let value=CleanInput.title(lines.dropFirst(i+1).joined(separator:" "),max:260)
                if !value.isEmpty {result.append(Cue(at:a,until:b,text:value))}
            }
        } else {
            for line in cleaned.split(separator:"\n").prefix(4000) where line.first=="[" {
                if result.count>=4000 {break}
                var content=line
                var times=[Double]()
                while content.first=="[",times.count<10,let end=content.firstIndex(of:"]"),
                      let t=timestamp(String(content[..<end].dropFirst())) {
                    times.append(t)
                    content=content[content.index(after:end)...]
                }
                guard !times.isEmpty else {continue}
                let value=CleanInput.title(String(content),max:260)
                if !value.isEmpty {
                    for time in times where result.count<4000 {result.append(Cue(at:time,until:nil,text:value))}
                }
            }
        }
        return result.sorted{$0.at<$1.at}
    }
    private static func timestamp(_ str:String)->Double? {
        let v=str.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")
        guard v.count<=20,v.allSatisfy({ $0.isASCII && ($0.isNumber || $0==":" || $0==".") }) else {return nil}
        let parts=v.split(separator:":",omittingEmptySubsequences:false)
        guard (2...3).contains(parts.count),let m=Int(parts[parts.count-2]),m<=9999,
              let seconds=Double(parts[parts.count-1]),seconds>=0,seconds<60 else {return nil}
        if parts.count==3 {
            guard m<60,let hours=Int(parts[0]),hours<=99 else {return nil}
            return Double(hours*3600+m*60)+seconds
        }
        return Double(m*60)+seconds
    }
    static func line(_ cues:[Cue],_ seconds:Double)->String? {
        var low=0,high=cues.count
        while low<high {
            let mid=(low+high)/2
            if cues[mid].at<=seconds {low=mid+1} else {high=mid}
        }
        guard low>0 else {return nil}
        let cue=cues[low-1]
        if let stop=cue.until, seconds>=stop {return nil}
        return cue.text
    }
}

@MainActor
final class LocalTrack:Identifiable {
    nonisolated let id=UUID()
    let grant:LocalAccess
    let stamp:FileStamp
    var name:String {grant.url.lastPathComponent}
    var cues=[Cue]()
    var shift=0.0
    init?(grant:LocalAccess) {
        guard !grant.closed,grant.kind == .file,StudioFile.sound.contains(grant.url.pathExtension.lowercased()),
              let stamp=FileStamp.read(grant.url),(1...536_870_912).contains(stamp.size) else {return nil}
        self.stamp=stamp;self.grant=grant
    }
}

@Observable @MainActor
final class ListeningDesk {
    private(set) var queue=[LocalTrack]()
    private(set) var selected:UUID?
    private(set) var playing=false
    private(set) var position=0.0
    private(set) var duration=0.0
    private(set) var peaks=[Double]()
    private(set) var cue:String?
    private(set) var cueCount=0
    var failed=false
    private(set) var repeatMode=PlaybackRepeat.none
    private(set) var segment=ListeningLoop()
    private(set) var bands=[Double]()
    private(set) var rate:Float=1
    private(set) var level:Float=1
    private(set) var offset=0.0
    private(set) var restMinutes=0
    private(set) var remaining=0
    var showLevels=true {didSet {if !showLevels {stopAnalysis();peaks=[]}}}
    var analyze=false {didSet {if !analyze {stopAnalysis()}}}
    var animate=true {didSet {if !animate && oldValue {stopAnalysis();peaks=[]}}}
    @ObservationIgnored private var until:Date?
    @ObservationIgnored private var scanner:TrackMeter?
    @ObservationIgnored private var sampleTask:Task<Void,Never>?
    @ObservationIgnored private var lastProbe=0.0
    var current:LocalTrack? {queue.first{$0.id==selected}}
    @ObservationIgnored private var player:AVAudioPlayer?
    @ObservationIgnored private var meter:Timer?
    @discardableResult
    func add(_ grant:LocalAccess)->Bool {
        guard queue.count<32,!queue.contains(where:{$0.grant.url==grant.url}),let entry=LocalTrack(grant:grant) else {
            if !queue.contains(where:{$0.grant === grant}) {grant.close()}
            failed=true;return false
        }
        failed=false;queue.append(entry)
        if selected==nil {selected=entry.id;segment=ListeningLoop();offset=0}
        return true
    }
    func select(_ id:UUID) {
        guard let item=queue.first(where:{$0.id==id}) else {return}
        pause()
        player=nil;position=0;duration=0
        selected=id;cueCount=item.cues.count;offset=item.shift;cue=Cue.line(item.cues,-offset)
        segment=ListeningLoop()
        failed=false
    }
    func step(_ delta:Int) {
        guard !queue.isEmpty,let index=queue.firstIndex(where:{$0.id==selected}) else {return}
        let resume=playing
        select(queue[(index+delta%queue.count+queue.count)%queue.count].id)
        if resume {toggle()}
    }
    func remove(_ id:UUID){
        guard let i=queue.firstIndex(where:{$0.id==id}) else {return}
        if selected==id {pause();player=nil;position=0;duration=0;cue=nil;cueCount=0;selected=nil}
        let removed=queue.remove(at:i)
        removed.grant.close()
        if selected==nil,!queue.isEmpty {select(queue[min(i,queue.count-1)].id)}
        if queue.isEmpty {timeLimit(0);segment=ListeningLoop();offset=0}
    }
    func playNext(_ id:UUID) {
        guard id != selected,let index=queue.firstIndex(where:{$0.id==id}),let selected else {return}
        let entry=queue.remove(at:index)
        if let position=queue.firstIndex(where:{$0.id==selected}) {queue.insert(entry,at:position+1)}
        else {queue.append(entry)}
    }
    func shuffle() {
        guard let current,queue.count>1 else {return}
        queue=[current]+queue.filter{$0.id != current.id}.shuffled()
    }
    func move(_ source:UUID,before anchor:UUID)->Bool {
        guard anchor != source,let index=queue.firstIndex(where:{$0.id==source}),
              let target=queue.firstIndex(where:{$0.id==anchor}) else {return false}
        let track=queue.remove(at:index)
        queue.insert(track,at:index<target ? target-1:target)
        return true
    }
    func moveLater(_ id:UUID) {
        guard let i=queue.firstIndex(where:{$0.id==id}),i+1<queue.count else {return}
        queue.swapAt(i,i+1)
    }
    func nextRepeat() {repeatMode=repeatMode.next}
    func volume(_ next:Float) {
        guard next.isFinite else {return}
        level=min(1,max(0,next));player?.volume=level
    }
    func speed(_ next:Float) {
        guard [Float(0.5),0.75,1,1.25,1.5,1.75,2].contains(next) else {return}
        rate=next;player?.rate=next
    }
    func timeLimit(_ minutes:Int,now:Date=Date()) {
        guard [0,5,10,15,30,45,60].contains(minutes) else {return}
        restMinutes=minutes
        remaining=minutes*60
        until=minutes>0 ? now.addingTimeInterval(Double(remaining)):nil
    }
    func checkTimer(now:Date=Date()) {
        guard let until else {return}
        let delta=until.timeIntervalSince(now)
        if delta<=0 || !delta.isFinite || delta>Double(restMinutes*60+2) {
            timeLimit(0);pause()
        } else {remaining=Int(ceil(delta))}
    }
    func mark() {
        segment.mark(position,duration:duration)
        if let t=segment.start,segment.active {seek(t)}
    }
    func stopLoop() {segment=ListeningLoop()}
    func shift(_ delta:Double) {
        guard delta.isFinite,let current else {return}
        offset=min(10,max(-10,delta))
        current.shift=offset
        cue=Cue.line(current.cues,position-offset)
    }
    func removeCues() {
        current?.cues=[];current?.shift=0;offset=0;cueCount=0;cue=nil
    }
    func moveEarlier(_ id:UUID) {
        guard let i=queue.firstIndex(where:{$0.id==id}),i>0 else {return}
        queue.swapAt(i,i-1)
    }
    func attach(_ file:LocalAccess) {
        defer {file.close()}
        guard let current,["lrc","vtt","srt"].contains(file.url.pathExtension.lowercased()),
              let stamp=FileStamp.read(file.url),stamp.size<=524288,
              let data=AIFile.bytes(file.url.deletingLastPathComponent(),name:file.url.lastPathComponent,limit:524288),
              let raw=String(data:data,encoding:.utf8) else {failed=true;return}
        let lines=Cue.parse(raw)
        guard !lines.isEmpty else {failed=true;return}
        current.cues=lines;offset=0;current.shift=0
        cueCount=lines.count;cue=Cue.line(lines,position);failed=false
    }
    func toggle() {
        if playing {pause();return}
        guard let current,FileStamp.read(current.grant.url)==current.stamp else {failed=true;return}
        if player==nil {
            player=try? AVAudioPlayer(contentsOf:current.grant.url)
            player?.enableRate=true
        }
        guard let player,player.duration.isFinite,player.duration>0 else {failed=true;return}
        duration=player.duration
        player.rate=rate;player.volume=level
        player.isMeteringEnabled=showLevels && animate
        if position>=duration-0.01 {position=segment.start ?? 0}
        player.currentTime=position
        guard player.play() else {failed=true;return}
        failed=false;playing=true
        let tick=Timer(timeInterval:0.1,repeats:true){[weak self] tick in
            let keep=MainActor.assumeIsolated { () -> Bool in
                guard let self else {return false}
                self.measure()
                return true
            }
            if !keep {tick.invalidate()}
        }
        tick.tolerance=0.025
        RunLoop.main.add(tick,forMode:.common)
        meter=tick
    }
    func seek(_ t:Double) {
        guard t.isFinite,duration>0 else {return}
        position=min(duration,max(0,t))
        player?.currentTime=position
        cue=Cue.line(current?.cues ?? [],position-offset)
    }
    private func measure() {
        guard let player,playing else {pause();return}
        if !player.isPlaying {
            let complete=position>=duration-0.45
            if complete,let point=segment.start,segment.active {
                pause();seek(point);toggle()
            } else if complete,let i=queue.firstIndex(where:{$0.id==selected}),
                      let next=repeatMode.following(i,count:queue.count) {
                select(queue[next].id);toggle()
            } else {
                pause()
                if complete {position=0;cue=nil}
            }
            return
        }
        position=player.currentTime
        if let point=segment.wrapped(position) {seek(point)}
        cue=Cue.line(current?.cues ?? [],position-offset)
        if showLevels && animate {
            player.isMeteringEnabled=true
            player.updateMeters()
            if analyze {sampleSpectrum()}
            let power=(0..<min(2,player.numberOfChannels)).map{player.averagePower(forChannel:$0)}.max() ?? -160
            let scaled=(Double(power)+56)/56
            peaks=Array((peaks+[scaled.isFinite ? min(1,max(0,scaled)):0]).suffix(28))
        } else {player.isMeteringEnabled=false;peaks=[]}
    }
    private func sampleSpectrum() {
        let now=ProcessInfo.processInfo.systemUptime
        guard sampleTask==nil,now-lastProbe>=0.11,let current else {return}
        lastProbe=now
        if scanner==nil {scanner=TrackMeter(current.grant.url,stamp:current.stamp)}
        guard let scanner else {return}
        let at=position
        let tick=selected
        sampleTask=Task { [weak self] in
            let values=await scanner.levels(at)
            guard !Task.isCancelled,let self,self.selected==tick else {return}
            self.bands=values
            self.sampleTask=nil
        }
    }
    private func stopAnalysis() {
        sampleTask?.cancel();sampleTask=nil
        scanner=nil;bands=[]
    }
    func pause() {
        player?.pause();playing=false;meter?.invalidate();meter=nil;peaks=[]
        stopAnalysis()
    }
    #if EDGE_PREVIEWS
    func illustrate(_ directory:URL) {
        let example=directory.appendingPathComponent("Студия · дорожка 01.wav",isDirectory:false)
        guard !FileManager.default.fileExists(atPath:example.path),
              (try? Data(repeating:0,count:32).write(to:example,options:.withoutOverwriting)) != nil else {return}
        defer {try? FileManager.default.removeItem(at:example)}
        guard let grant=LocalAccess(example,kind:.file),add(grant) else {return}
        position=31;duration=142;showLevels=true;analyze=true
        bands=[0.6,0.44,0.72,0.82,0.33,0.61,0.91,0.85,0.44,0.62,0.51,0.27,0.17,0.08]
        peaks=Array((bands+bands).prefix(28))
        cue="Проверить синхронизацию с кадром";cueCount=12;offset=0.1
    }
    #endif
    func clear() {
        pause();player=nil
        for item in queue {item.grant.close()}
        queue=[];selected=nil;position=0;duration=0;cue=nil;cueCount=0;failed=false
        segment=ListeningLoop();offset=0;timeLimit(0);repeatMode = .none
    }
}
