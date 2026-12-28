import AVFoundation
import Foundation

/// Fixed bands for visualization, not an audio effect. Only numerical levels
/// leave the analyzer. The input is the player's chosen local file.
enum AudioBands {
    static let centers:[Double]=[63,100,160,250,400,630,1000,1600,2500,4000,6300,8000,10000,12500]
    static let window=2048
    static let weights:[Double]=(0..<window).map {0.5-0.5*cos(2 * Double.pi * Double($0)/Double(window-1))}
    /// Inspect up to two planar channels separately. Averaging the waveforms
    /// first would hide an audible stereo signal with opposite polarities.
    @inline(never)
    static func peaks(_ buffer:AVAudioPCMBuffer)->[Double] {
        let format=buffer.format
        let count=Int(buffer.frameLength)
        guard format.commonFormat == .pcmFormatFloat32,!format.isInterleaved,
              (1...8).contains(format.channelCount),buffer.stride==1,
              (1...window).contains(count),buffer.frameLength<=buffer.frameCapacity,
              let data=buffer.floatChannelData else {return []}
        var input=[Float](repeating:0,count:window)
        var peak=[Double](repeating:0,count:centers.count)
        for channel in 0..<min(2,Int(format.channelCount)) {
            if Task.isCancelled {return []}
            input.replaceSubrange(0..<count,with:UnsafeBufferPointer(start:data[channel],count:count))
            let next=analyze(input,rate:format.sampleRate)
            guard next.count==peak.count else {return []}
            for i in peak.indices {peak[i]=max(peak[i],next[i])}
        }
        return peak
    }

    static func analyze(_ samples:[Float],rate:Double)->[Double] {
        guard rate.isFinite,(8000...384000).contains(rate),samples.count==window else {return []}
        var input=[Double](repeating:0,count:window)
        for i in 0..<window {
            let value=samples[i]
            input[i]=(value.isFinite ? min(1,max(-1,Double(value))):0)*weights[i]
        }
        let bin=rate/Double(window)
        return centers.map {center in
            guard center<rate/2 else {return 0}
            let radius=min(12,max(1,Int((center*0.16/bin).rounded())))
            let mid=Int((center/bin).rounded())
            var peak=0.0
            let first=max(1,mid-radius),last=min(window/2-1,mid+radius)
            guard first<=last else {return 0}
            for k in first...last {
                let w=2*cos(2*Double.pi*Double(k)/Double(window))
                var q=0.0,p=0.0
                for item in input {
                    let next=item+w*q-p
                    p=q;q=next
                }
                peak=max(peak,q*q+p*p-w*q*p)
            }
            guard peak>0 else {return 0}
            let decibels=20*log10(4*sqrt(peak)/Double(window))
            return min(1,max(0,(decibels+58)/58))
        }
    }
}

actor TrackMeter {
    let source:URL
    let identity:FileStamp
    private var stream:AVAudioFile?
    init(_ url:URL,stamp:FileStamp) {source=url;identity=stamp}
    func levels(_ second:Double)->[Double] {
        guard second.isFinite,(0...86_400).contains(second),!Task.isCancelled,
              FileStamp.read(source)==identity else {return []}
        if stream==nil {stream=try? AVAudioFile(forReading:source,commonFormat:.pcmFormatFloat32,interleaved:false)}
        guard let stream else {return []}
        let format=stream.processingFormat
        let rate=format.sampleRate
        guard rate.isFinite,(8000...384000).contains(rate),(1...8).contains(format.channelCount),
              stream.length>0,let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(AudioBands.window))
        else {return []}
        let target=max(0,Int64(second*rate)-Int64(AudioBands.window/2))
        guard target<stream.length else {return []}
        stream.framePosition=target
        do {
            try stream.read(into:buffer,frameCount:AVAudioFrameCount(AudioBands.window))
            guard !Task.isCancelled,FileStamp.read(source)==identity else {return []}
            return AudioBands.peaks(buffer)
        } catch {return []}
    }
}

enum PlaybackRepeat:Int,CaseIterable,Identifiable {
    case none,queue,track
    var id:Int {rawValue}
    var icon:String {self == .track ? "repeat.1":"repeat"}
    var next:Self {Self(rawValue:(rawValue+1)%3) ?? .none}
    func name(_ ru:Bool)->String {
        switch self {
        case .none:ru ? "Без повтора":"Repeat off"
        case .queue:ru ? "Повтор очереди":"Repeat queue"
        case .track:ru ? "Повтор дорожки":"Repeat track"
        }
    }
    func following(_ index:Int,count:Int)->Int? {
        guard index>=0,index<count else {return nil}
        if self == .track {return index}
        if index+1<count {return index+1}
        return self == .queue ? 0:nil
    }
}

struct ListeningLoop:Equatable {
    private(set) var start:Double?
    private(set) var stop:Double?
    var active:Bool {start != nil && stop != nil}
    mutating func mark(_ t:Double,duration:Double) {
        guard t.isFinite,duration.isFinite,t>=0,t<=duration,duration>0.3 else {return}
        if active {self=ListeningLoop();return}
        if let start,t>=start+0.3 {stop=t;return}
        if t<=duration-0.3 {start=t}
    }
    func wrapped(_ t:Double)->Double? {
        guard let start,let stop,t.isFinite,t>=stop else {return nil}
        return start
    }
}
