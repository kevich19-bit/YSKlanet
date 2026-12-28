import Foundation

@main struct EnergyPolicyTests {
    static func main() {
        var count=0
        func check(_ pass:Bool) {precondition(pass);count+=1}
        for direct in [true,false] {
            for clicks in [true,false] {
                let p=EnergyPolicy.Pointer(direct:direct,detectsClicks:clicks)
                check(p.interval(resting:false) == 1.0 / (direct ? 60 : 24))
                check(p.interval(resting:true) == (clicks ? 0.030 : (direct ? 0.075 : 0.125)))
                check(p.tolerance(resting:true) <= (clicks ? 0.003 : 0.025))
                check(p.tolerance(resting:false) == 0.003)
                check(p.settle == (direct ? 0.25 : 0.15))
            }
        }
        for mask in 0..<32 {
            func flag(_ bit:Int) -> Bool {mask & (1 << bit) != 0}
            let actual=EnergyPolicy.meterInterval(overview:flag(0),menu:flag(1),island:flag(2),
                                                  reduced:flag(3),lowPower:flag(4))
            switch (mask & 7,flag(3),flag(0),flag(1),flag(4)) {
            case (0,_,_,_,_):check(actual==nil)
            case (_,true,_,_,_):check(actual==15)
            case (_,_,true,_,_):check(actual==2)
            case (_,_,_,true,false):check(actual==4)
            default:check(actual==10)
            }
        }
        for mask in 0..<16 {
            func flag(_ bit:Int) -> Bool {mask & (1 << bit) != 0}
            check(EnergyPolicy.passiveHome(visibleHome:flag(0),active:flag(1),quick:flag(2),expanded:flag(3)) == (mask==1))
            let route=EnergyPolicy.routeInterval(passive:flag(0),status:flag(1),automatic:flag(2),feedback:flag(3))
            switch (flag(3),flag(1),flag(0),flag(2)) {
            case (true,_,_,_):check(route==0.6)
            case (_,false,_,_):check(route==5)
            case (_,_,true,false):check(route==6)
            default:check(route==2)
            }
            let interval=EnergyPolicy.meterInterval(overview:true,menu:flag(0),island:false,
                                  reduced:flag(1),lowPower:flag(2),passive:flag(3))
            switch (flag(1),flag(3),flag(2),flag(0)) {
            case (true,_,_,_):check(interval==15)
            case (_,false,_,_):check(interval==2)
            case (_,_,true,_):check(interval==10)
            case (_,_,_,true):check(interval==4)
            default:check(interval==6)
            }
        }
        for mask in 0..<4 {
            check(EnergyPolicy.shouldRefreshWindow(shown:mask&1 != 0,occluded:mask&2 != 0) == (mask==1))
        }
        print("PASS Energy policy · \(count) checks")
    }
}
