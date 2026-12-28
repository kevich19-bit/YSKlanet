import SwiftUI
import AppKit

struct FirstProject {
    var name=""
    var first=""
    var kind:ProjectKind = .empty
    var material:Material?
    var origin:WorkProject
    var mayReplace=false

    func build(_ language:Language)->WorkProject? {
        let title=CleanInput.title(name)
        let task=CleanInput.title(first,max:240)
        guard !title.isEmpty,first.isEmpty || !task.isEmpty else {return nil}
        var project=WorkProject(title:title)
        if let material {
            guard material.kind == .file || material.kind == .folder,material.pinned else {return nil}
            project.shelf=[material]
        }
        project.use(kind,language)
        if !task.isEmpty {
            if project.steps.isEmpty {project.add(task)}
            else {project.steps[0].title=task}
        }
        return project.valid ? project:nil
    }
}

extension EdgeModel {
    func showWelcome() {
        guard deskSheet==nil,canUsePersonalUI,!projects.storageUnavailable else {return}
        openDesk(.welcome)
    }
    var emptyStarter:Bool {
        let p=project
        return projects.book.list.count==1 && !projects.hadSavedBook &&
            (p.title=="Мой проект" || p.title=="My project") && p==WorkProject(id:p.id,title:p.title)
    }
    func begin(_ request:FirstProject)->Bool {
        guard canUsePersonalUI,!projects.storageUnavailable,!projects.saveError,project==request.origin,
              var value=request.build(prefs.language) else {return false}
        let reuse=request.mayReplace && emptyStarter
        guard reuse || projects.book.list.count<32 else {return false}
        if reuse {value.id=project.id}
        editProjects { book in
            if reuse {book.list[0]=value}
            else {book.list.append(value);book.active=value.id}
        }
        guard project==value else {return false}
        projects.flush()
        guard !projects.saveError else {return false}
        finishWelcome()
        return true
    }
}

struct LanguageSwitch:View {
    @Bindable var model:EdgeModel
    var body:some View {
        Picker("Русский / English",selection:$model.prefs.language) {
            Text("Русский").tag(Language.ru)
            Text("English").tag(Language.en)
        }.pickerStyle(.segmented).labelsHidden().frame(width:182)
            .accessibilityLabel(model.l("Язык интерфейса","Interface language"))
    }
}

/// A real, reversible first project. Nothing from this form enters the book
/// until Create. Replaying the tour never replaces an existing project.
struct WelcomeDesk:View {
    let model:EdgeModel
    @Environment(\.dismiss) private var dismiss
    @State private var request:FirstProject
    @State private var failed=false
    @State private var epoch:UUID
    @State private var invalidFile=false
    private var skin:StudioSkin {model.skin}
    init(model:EdgeModel) {
        self.model=model
        _request=State(initialValue:FirstProject(origin:model.project,mayReplace:model.emptyStarter && model.offerWelcome))
        _epoch=State(initialValue:model.fileSession)
    }
    private func l(_ r:String,_ e:String)->String {model.l(r,e)}
    private var full:Bool {model.projects.book.list.count>=32 && !request.mayReplace}
    private var available:Bool {epoch==model.fileSession && model.canUsePersonalUI}
    private var starter:String {request.kind.steps(model.prefs.language).first ?? l("Например, выбрать обложку","For example, pick a cover")}
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text("YSKlanet").font(.wordmark(18,675))
                Spacer()
                LanguageSwitch(model:model)
            }.padding(.horizontal,26).frame(height:57)
            Divider()
            HStack(spacing:0) {
                fields.frame(width:394)
                Divider()
                preview.background(skin.rail)
            }
            Divider()
            HStack(spacing:12) {
                Button(l("Пропустить","Skip")){model.finishWelcome();dismiss()}
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                Spacer()
                if full {Text(l("Достигнут предел проектов","Project limit reached")).foregroundStyle(skin.accent)}
                Button(l("Создать проект","Create project")) {
                    guard available,model.begin(request) else {failed=true;return}
                    dismiss()
                }.buttonStyle(EdgeButton(tint:skin.accent,large:true)).keyboardShortcut(.defaultAction)
                    .disabled(full || !available || request.build(model.prefs.language)==nil || model.projects.saveError)
            }.padding(.horizontal,25).frame(height:68)
        }.frame(width:696,height:486).background(skin.background)
            .onChange(of:model.suspended){_,value in if value {request.material=nil;dismiss()}}
            .alert(l("Не удалось создать проект","Unable to create project"),isPresented:$failed) {
                Button("OK"){}
            } message: {Text(l("Проверьте доступ к проектам, введённый текст и свободное место.","Check project access, text and available space."))}
            .alert(l("Выберите другой материал","Choose a different item"),isPresented:$invalidFile) {
                Button("OK"){}
            } message: {Text(l("Подойдёт обычный локальный файл или папка. Ярлыки и программы исключены.",
                               "Choose a regular local file or folder. Aliases and apps are excluded."))}
    }
    private var fields:some View {
        VStack(alignment:.leading,spacing:11) {
            Text(l("Над чем работаете?","What are you working on?")).font(.planet(22,725)).tracking(-0.4)
                .fixedSize(horizontal:false,vertical:true)
            TextField(l("Название проекта","Project name"),text:$request.name).textFieldStyle(.roundedBorder)
                .controlSize(.large).onChange(of:request.name){_,s in if s.count>80 || s.utf8.count>640 {request.name=CleanInput.title(s)}}
            Picker(l("План","Plan"),selection:$request.kind) {
                ForEach(ProjectKind.allCases,id:\.self){kind in Text(kind.name(model.prefs.language)).tag(kind)}
            }.frame(maxWidth:.infinity)
            Text(l("С чего начнёте?","Where will you start?")).font(.planet(14,650)).padding(.top,4)
            TextField(starter,text:$request.first).textFieldStyle(.roundedBorder)
                .onChange(of:request.first){_,s in if s.count>240 || s.utf8.count>1920 {request.first=CleanInput.title(s,max:240)}}
            Divider().padding(.vertical,4)
            if let item=request.material {
                HStack {
                    Label(item.title,systemImage:"pin.fill").lineLimit(1).truncationMode(.middle).foregroundStyle(skin.accent)
                    Spacer(minLength:0)
                    FlatIcon(symbol:"xmark",label:l("Открепить","Unpin")){request.material=nil}
                }
            } else {
                Button(action:pick) {Label(l("Закрепить файл или папку…","Pin a file or folder…"),systemImage:"pin")}
                    .buttonStyle(EdgeButton())
            }
            Text(l("По желанию. В проекте сохранится ссылка на выбранный материал. Оригинал останется на месте.",
                   "Optional. The project keeps a reference to this item. Your original stays where it is."))
                .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(.horizontal,25).frame(maxHeight:.infinity,alignment:.center)
    }
    private var preview:some View {
        var lines=request.kind.steps(model.prefs.language)
        let userTask=CleanInput.title(request.first,max:240)
        if !userTask.isEmpty {
            if lines.isEmpty {lines=[userTask]} else {lines[0]=userTask}
        }
        let name=CleanInput.title(request.name)
        return VStack(alignment:.leading,spacing:11) {
            Label(l("Продолжить работу","Resume work"),systemImage:"arrow.uturn.right").font(.planet(13,650)).foregroundStyle(skin.accent)
            Text(name.isEmpty ? l("Мой проект","My project"):name).lineLimit(2).font(.planet(20,725)).truncationMode(.middle)
            if lines.isEmpty {
                Text(l("Здесь будет ваш следующий шаг.","Your next task will appear here.")).foregroundStyle(skin.muted)
            }
            ForEach(lines.indices.prefix(3),id:\.self){i in
                HStack(spacing:8) {
                    Image(systemName:"circle").font(.caption).foregroundStyle(skin.muted)
                    Text(lines[i]).lineLimit(1)
                }
            }
            Divider()
            Label(request.material == nil ? l("Собрать набор","Build a set"):l("Открыть набор","Open set"),
                  systemImage:"square.stack").font(.planet(14,650))
            Text(l("Закрепите до шести материалов. Команда «Открыть набор» покажет список перед запуском.",
                   "Pin up to six items. Choose Open set to review them before opening."))
                .font(.planet(12.5)).foregroundStyle(skin.muted).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            HStack {
                Text("⌘R").font(.figures(13,650)).foregroundStyle(skin.accent)
                Text(l("Вернуться к проекту","Resume this project")).font(.planet(12.5))
            }
        }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private func pick() {
        guard available else {return}
        let panel=model.filePicker()
        panel.allowsMultipleSelection=false
        panel.prompt=l("Закрепить","Pin")
        guard panel.runModal() == .OK,available,model.deskSheet == .welcome,let url=panel.url else {return}
        guard var item=ShelfAccess.make(url) else {invalidFile=true;return}
        item.pinned=true
        request.material=item
    }
}
