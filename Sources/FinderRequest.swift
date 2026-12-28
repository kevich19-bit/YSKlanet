import SwiftUI
import Foundation

/// A Finder Service is an untrusted request, not a sandbox grant. Decode just
/// enough to show a review. No stat, bookmark creation or implicit opening.
struct FinderRequest:Equatable {
    enum Mode:String {case newFile,rename,move}
    let id=UUID()
    let mode:Mode
    let path:String
    let names:[String]
    private let received=ContinuousClock.now
    func valid(at now:ContinuousClock.Instant = .now)->Bool {
        now>=received && now<received.advanced(by:.seconds(120))
    }
    static func parse(_ links:[String],mode:Mode,user:String=NSUserName())->Self? {
        guard !user.isEmpty,(1...FileSeries.maximum).contains(links.count),
              mode != .newFile || links.count==1 else {return nil}
        var root:String?
        var files=[String]()
        var total=0
        for link in links {
            total+=link.utf8.count
            guard total<=65536,link.utf8.count<=4096,link.hasPrefix("file:///"),
                  !link.lowercased().contains("%2f"),!link.contains("%00"),
                  let c=URLComponents(string:link,encodingInvalidCharacters:false),c.scheme=="file",c.host?.isEmpty != false,
                  c.user==nil,c.password==nil,c.port==nil,c.query==nil,c.fragment==nil else {return nil}
            guard let decoded=c.percentEncodedPath.removingPercentEncoding,decoded==c.path else {return nil}
            let raw=decoded.precomposedStringWithCanonicalMapping
            guard !raw.contains("//"),raw.utf8.count<=1023 else {return nil}
            var parts=raw.split(separator:"/").map(String.init)
            guard parts.count>=3,parts[0]=="Users",parts[1]==user,
                  parts.allSatisfy({ part in
                      !part.hasPrefix(".") && !part.contains(":") && !part.contains("\\") &&
                      part==part.trimmingCharacters(in:.whitespacesAndNewlines) && part.utf8.count<=255 &&
                      part.rangeOfCharacter(from:.newlines)==nil &&
                      !part.unicodeScalars.contains(where:{$0.properties.generalCategory == .format ||
                                                         $0.properties.generalCategory == .control})
                  }) else {return nil}
            if mode != .newFile {
                guard !raw.hasSuffix("/"),parts.count>=4,let leaf=parts.popLast(),
                      StudioFile.component(leaf,allowed:FileMove.allowed),!files.contains(leaf) else {return nil}
                files.append(leaf)
            }
            guard !parts.dropFirst(2).contains(where:{ name in
                let s=name.lowercased()
                return s=="library" || ["app","framework","bundle","pkg","plugin","kext","xpc","photoslibrary"].contains((s as NSString).pathExtension)
            }) else {return nil}
            let path="/"+parts.joined(separator:"/")
            guard root==nil || root==path else {return nil}
            root=path
        }
        guard let root else {return nil}
        return Self(mode:mode,path:root,names:files)
    }
}

extension EdgeModel {
    func receiveFinder(_ request:FinderRequest)->Bool {
        guard request.valid(),canUsePersonalUI,deskSheet==nil,!mac.cleaning.active,!prefs.hideIslandContent,
              finderRequest==nil,!work.batch.locked,work.batch.inventory==nil else {return false}
        finderRequest=request
        follow(.batch)
        return true
    }
    func acceptFinder(_ request:FinderRequest,template:TextStarter?=nil) {
        guard canUsePersonalUI,deskSheet==nil,!mac.cleaning.active,!prefs.hideIslandContent,
              finderRequest==request,request.valid(),!work.batch.locked,work.batch.inventory==nil else {return}
        finderRequest=nil
        let target=URL(fileURLWithPath:request.path,isDirectory:true)
        if request.mode == .newFile {
            let name=l("Новый файл","New file")
            let text=template?.draft(name,ru:ru) ?? "\n"
            saveAs(Data(text.utf8),name:name,ext:template?.suffix ?? "txt",directory:target)
        } else {
            selectLocal(folder:true,directory:target) { [weak self] access in
                guard let self,request.valid(),!self.prefs.hideIslandContent,
                      self.finderRequest==nil,self.work.batch.inventory==nil,!self.work.batch.locked,
                      access.url.path.precomposedStringWithCanonicalMapping==request.path else {
                    access.close()
                    self?.flash(self?.l("Папка не совпадает или запрос истёк","Folder mismatch or expired request") ?? "")
                    return
                }
                self.work.batch.choose(access,requested:Set(request.names),move:request.mode == .move)
            }
        }
    }
}

struct FinderReview:View {
    let model:EdgeModel
    let request:FinderRequest
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var title:String {
        switch request.mode {
        case .newFile:l("Новый файл","New file")
        case .rename:l("Переименовать","Rename")
        case .move:l("Перенести","Move")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:10) {
                Image(systemName:"folder").font(.system(size:19)).foregroundStyle(model.skin.accent)
                Text(title).font(.planet(19,720))
                Text("Finder").font(.planet(13,570)).foregroundStyle(model.skin.muted)
                Spacer()
                FlatIcon(symbol:"xmark",label:l("Закрыть запрос","Dismiss request")){model.finderRequest=nil}
            }
            Text(request.path).font(.figures(13)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            if request.mode == .newFile {
                ToolHint(value:l("Укажите тип, имя и папку. Существующий файл не заменяется.",
                                 "Choose a format, name and folder. Existing files are never replaced."))
                LazyVGrid(columns:[.init(.flexible()),.init(.flexible())],alignment:.leading,spacing:9) {
                    starter(nil)
                    ForEach(TextStarter.allCases) {starter($0)}
                }
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(request.names,id:\.self) {name in
                            Label(name,systemImage:"doc").font(.planet(13,510)).lineLimit(1).truncationMode(.middle)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:min(152,CGFloat(request.names.count)*25))
                Text(l("Выбрано файлов","Selected files")+" · \(request.names.count)").font(.figures(12))
                ToolHint(value:l("Подтвердите исходную папку в системном окне. Проверьте имена и место назначения перед изменением оригиналов.",
                                 "Confirm the source folder in the system dialog. Review the names and destination before changing originals."))
                Button(l("Проверить папку…","Review folder…")){model.acceptFinder(request)}
                    .buttonStyle(EdgeButton(tint:model.skin.accent,large:true))
            }
            Text(l("Запрос действует 2 минуты.","Request expires in 2 minutes.")).font(.planet(12)).foregroundStyle(model.skin.muted)
        }.padding(17).background(model.skin.rail,in:RoundedRectangle(cornerRadius:12))
    }
    private func starter(_ template:TextStarter?)->some View {
        Button {model.acceptFinder(request,template:template)}
        label: {
            HStack {
                Text(template?.name(model.ru) ?? l("Обычный текст","Plain text")).lineLimit(1)
                Spacer()
                Text("."+(template?.suffix ?? "txt")).font(.figures(11)).foregroundStyle(model.skin.muted)
            }
        }.buttonStyle(EdgeButton())
    }
}
