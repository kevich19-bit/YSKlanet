import Foundation

/// Deliberately separate from CI. This executable never mounts, ejects,
/// copies or launches anything. Only accept the script's fresh fixture.
@main
struct ImageFixture {
    static func main() {
        let args=CommandLine.arguments
        guard args.count==2,args[1].hasPrefix("YSK-SAMPLE-"),args[1].utf8.count==21,
              args[1].allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || $0=="-")}) else {exit(64)}
        let root=URL(fileURLWithPath:"/Volumes/"+args[1],isDirectory:true)
        guard (try? String(contentsOf:root.appendingPathComponent("fixture.txt"),encoding:.utf8))==args[1],
              let flags=try? root.resourceValues(forKeys:[.volumeURLKey,.volumeIsEjectableKey,.volumeIsLocalKey,.volumeIsReadOnlyKey]),
              flags.volume?.path==root.path,flags.volumeIsEjectable==true,flags.volumeIsLocal==true,flags.volumeIsReadOnly==true,
              let media=DiskImageID.identify(root),DiskImageID.identify(root)==media else {
            print("FAIL: fixture unavailable or not recognized as a read-only Apple disk image")
            exit(1)
        }
        print("PASS: matching identity on consecutive queries, local, read-only, ejectable Apple image")
    }
}
