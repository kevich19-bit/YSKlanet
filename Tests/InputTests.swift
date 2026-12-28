import Foundation

@main
struct ControlTests {
    static func main() {
        var count=0
        for sign:Int64 in [-1,1] {
            for reverse in [true,false] {
                for linear in [true,false] {
                    for ease in [true,false] {
                        for gain in [0.25,0.5,0.75,1,1.15,1.5,1.75,2,2.4,3] {
                            for n:Int64 in 1...250 {
                                let steps=WheelPolicy(reverse:reverse,linear:linear,ease:ease,gain:gain)
                                    .steps(ticks:sign,points:sign*n)
                                let total=Int(steps.reduce(0,+))
                                precondition((total>0) == ((sign>0) != reverse))
                                precondition(!steps.isEmpty && steps.count<7 && (ease || steps.count==1))
                                precondition(abs(total)==min(480,max(1,Int((Double(linear ? 18:n)*gain).rounded()))))
                                precondition(steps.allSatisfy{abs($0)>0 && ($0<0)==(total<0)})
                                count+=1
                            }
                        }
                    }
                }
            }
        }
        precondition(WheelPolicy().steps(ticks:0,points:0).isEmpty)
        precondition(WheelPolicy(gain:.nan).steps(ticks:1,points:1).isEmpty)
        precondition(WheelPolicy(gain:.infinity).steps(ticks:1,points:10).isEmpty)
        precondition(WheelPolicy().steps(ticks:.min,points:.min)==[-480])
        precondition(WheelPolicy().steps(ticks:0,points:15)==[15])
        precondition(WheelPolicy().steps(ticks:-3,points:0)==[-30])
        var click=PressGuard()
        precondition(!click.reject(1,at:0.1,milliseconds:50))
        precondition(click.reject(1,at:0.13,milliseconds:50))
        precondition(!click.reject(1,at:0.18,milliseconds:50))
        precondition(!click.reject(2,at:0.19,milliseconds:50))
        precondition(!click.reject(2,at:0.10,milliseconds:50))
        precondition(!click.reject(2,at:0.11,milliseconds:0))
        for code in UInt16(0)...127 {
            precondition(BounceGroup.space.includes(code)==(code==49))
            precondition(BounceGroup.delete.includes(code)==(code==51))
            if code>=52 || [36,48].contains(code) {
                precondition(BounceGroup.allCases.allSatisfy{!$0.includes(code)})
            }
        }
        let labels=KeyboardPositions.rows.flatMap{$0}
        precondition(labels.count==49 && Set(labels.map(\.id)).count==49)
        precondition(labels.allSatisfy{!$0.label.isEmpty})
        precondition(BounceGroup.custom.includes(51,selection:[51]))
        precondition(!BounceGroup.custom.includes(53,selection:[53]))
        precondition(!BounceGroup.custom.includes(36,selection:[36]))
        precondition(KeyboardPositions.checked([48,0,1,1,2,3,4,5,6,7,8,9,10])==Array(0...7))
        for code in UInt16(0)...127 {
            let expected=code<52 && ![10,36,48].contains(code)
            precondition(BounceGroup.custom.includes(code,selection:[code])==expected)
            precondition(!BounceGroup.custom.includes(code,selection:[]))
        }
        var side=ModifierTap()
        side.down(1.0);precondition(side.acceptDigit(at:1.55) && !side.finish(1.65))
        side.down(5.0);precondition(!side.acceptDigit(at:4.9) && !side.finish(5.1))
        side.down(7.0);precondition(!side.acceptDigit(at:9.1) && !side.finish(7.2))
        side.down(7.0);precondition(!side.acceptDigit(at:.nan) && !side.finish(7.2))
        precondition(!side.finish(0))
        side.down(1);precondition(side.finish(1.09))
        precondition(!side.finish(1.11))
        side.down(2);side.cancel();precondition(!side.finish(2.03))
        side.down(3);precondition(!side.finish(3.28))
        side.down(4);precondition(!side.finish(3.90))
        side.down(5);precondition(!side.finish(.infinity))
        side.down(.nan);precondition(!side.finish(6.11))
        var tap=ThreeFingerTap()
        let p:[Int:CGPoint]=[1:.zero,2:.zero,3:.zero]
        precondition(!tap.update(p,at:1))
        precondition(tap.update([:],at:1.13))
        precondition(!tap.update(p,at:2))
        precondition(!tap.update([:],at:2.31))
        for c in [[1:CGPoint.zero],[1:.zero,2:.zero],[1:.zero,2:.zero,3:.zero,4:.zero]] {
            _=tap.update(c,at:3)
            precondition(!tap.update([:],at:3.13))
        }
        _=tap.update(p,at:4)
        _=tap.update([1:CGPoint(x:0.1,y:0),2:.zero,3:.zero],at:4.06)
        precondition(!tap.update([:],at:4.15))
        var dwell=HoverDwell()
        precondition(!dwell.ready(at:.zero,now:0,delay:0.5,blocked:false))
        precondition(dwell.ready(at:.zero,now:0.6,delay:0.5,blocked:false))
        precondition(!dwell.ready(at:.zero,now:0.9,delay:0.5,blocked:false))
        precondition(!dwell.ready(at:.zero,now:1.0,delay:0.5,blocked:true))
        precondition(!dwell.ready(at:.zero,now:2,delay:0.5,blocked:false))
        precondition(!dwell.ready(at:CGPoint(x:20,y:10),now:3,delay:0.5,blocked:false))
        precondition(dwell.ready(at:CGPoint(x:20,y:10),now:4,delay:0.5,blocked:false))
        var placement=0
        for width:CGFloat in [880,1440,1728,1920,2560,3840] {
            for height:CGFloat in [540,700,945,1117,1440,2160] {
                for origin in [CGPoint.zero,CGPoint(x:-width,y:80),CGPoint(x:1728,y:-height)] {
                    let full=CGRect(origin:origin,size:CGSize(width:width,height:height))
                    let visible=full.insetBy(dx:18,dy:33)
                    for x in [full.minX,full.midX,full.maxX-1] {
                        for y in [full.minY,full.midY,full.maxY-1] {
                            let anchor=CGPoint(x:x,y:y)
                            let popover=PeekGeometry.place(anchor:anchor,size:CGSize(width:536,height:304),
                                                            frame:full,visible:visible)
                            precondition(visible.contains(popover))
                            precondition(PeekGeometry.nearDock(anchor,frame:full,visible:visible) ==
                                         (x != full.midX || y==full.minY))
                            placement+=1
                        }
                    }
                    for grid in WindowGrid.allCases {
                        for gap:CGFloat in [0,8,16,24] {
                            let rects=grid.slots.map{$0.frame(in:visible,gap:gap)}
                            for (i,rect) in rects.enumerated() {
                                precondition(visible.contains(rect))
                                precondition(rects.prefix(i).allSatisfy{$0.intersection(rect).width<=1 ||
                                                                    $0.intersection(rect).height<=1})
                                let memory=WorkspaceFrame(rect,in:visible)
                                precondition(memory?.restored(in:visible)==rect)
                                precondition(full.contains(memory!.restored(in:full)))
                                placement+=1
                            }
                        }
                    }
                }
            }
        }
        precondition(WorkspaceFrame(.zero,in:.zero)==nil)
        precondition(WorkspaceFrame(CGRect(x:0,y:0,width:20,height:30),in:CGRect(x:100,y:100,width:20,height:30))==nil)
        print("PASS Input: \(count) wheel combinations, press timing, three-finger taps and hover guards")
        print("PASS Workspace: \(placement) gallery placement and multi-window geometry cases")
    }
}
