import DiskArbitration
import Foundation

/// A virtual image identified by macOS, never by its user-facing name.
/// Some APFS and HFS+ images omit DeviceInternal entirely. Require the system
/// disk-image controller and independent read-only, ejectable and local signals.
struct DiskImageID:Equatable,Sendable {
    let name:String
    let registryPath:String

    static func allowed(protocolName:String,model:String,vendor:String,devicePath:String,
                        internalDrive:Bool?,writable:Bool,ejectable:Bool,network:Bool)->Bool {
        let prefix="IOService:/IOResources/IOHDIXController/IOHDIXHDDrive"
        guard internalDrive != true,!writable,ejectable,!network,
              model.trimmingCharacters(in:.whitespaces)=="Disk Image",
              vendor.trimmingCharacters(in:.whitespaces)=="Apple",
              ["Disk Image","Virtual Interface"].contains(protocolName.trimmingCharacters(in:.whitespaces)),
              devicePath.hasPrefix(prefix),devicePath.utf8.count<=512 else {return false}
        let parts=devicePath.dropFirst(prefix.count).split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count==2,["IODiskImageBlockStorageDeviceOutKernel","IODiskImageBlockStorageDeviceInKernel",
                               "IODiskImageBlockStorageDevice"].contains(String(parts[1])) else {return false}
        let address=parts[0].split(separator:"@",omittingEmptySubsequences:false)
        guard address.count==2,["OutKernel","InKernel",""].contains(String(address[0])),
              (1...16).contains(address[1].utf8.count) else {return false}
        return address[1].allSatisfy{$0.isASCII && $0.isHexDigit}
    }

    static func identify(_ root:URL)->Self? {
        guard root.isFileURL,(root.host ?? "").isEmpty,root.standardizedFileURL.path==root.path,
              root.pathComponents.count==3,root.pathComponents[1]=="Volumes",
              let session=DASessionCreate(nil),let disk=DADiskCreateFromVolumePath(nil,session,root as CFURL),
              let bsd=DADiskGetBSDName(disk),let attributes=DADiskCopyDescription(disk) as NSDictionary?,
              let model=attributes[kDADiskDescriptionDeviceModelKey] as? String,
              let vendor=attributes[kDADiskDescriptionDeviceVendorKey] as? String,
              let path=attributes[kDADiskDescriptionDevicePathKey] as? String,
              let connection=attributes[kDADiskDescriptionDeviceProtocolKey] as? String,
              let writable=attributes[kDADiskDescriptionMediaWritableKey] as? Bool,
              let ejectable=attributes[kDADiskDescriptionMediaEjectableKey] as? Bool,
              let network=attributes[kDADiskDescriptionVolumeNetworkKey] as? Bool,
              let diskPath=attributes[kDADiskDescriptionVolumePathKey] as? URL,diskPath.path==root.path else {return nil}
        let raw=attributes[kDADiskDescriptionDeviceInternalKey]
        guard raw==nil || raw is Bool,
              allowed(protocolName:connection,model:model,vendor:vendor,devicePath:path,
                      internalDrive:raw as? Bool,writable:writable,ejectable:ejectable,network:network)
        else {return nil}
        return Self(name:String(cString:bsd),registryPath:path)
    }
}
