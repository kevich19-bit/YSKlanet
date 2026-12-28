import SwiftUI

struct CodexChats: View {
    let model: EdgeModel
    let project: String
    let show: (AIJob) -> Void
    @State private var search = ""
    private var ai: AIHub { model.ai }
    private var chats: [CodexChat] {
        (ai.feed?.chats ?? []).filter {
            (project.isEmpty || $0.project == project) &&
            (search.isEmpty || $0.title.localizedStandardContains(search) || $0.project.localizedStandardContains(search))
        }.sorted { lhs, rhs in
            let active = lhs.state == .running
            if active != (rhs.state == .running) { return active }
            return lhs.updated == rhs.updated ? lhs.id < rhs.id : lhs.updated > rhs.updated
        }
    }

    var body: some View {
        VStack(spacing:0) {
            if let feed = ai.feed {
                HStack(spacing:8) {
                    Image(systemName:ai.observing ? "waveform" : "clock")
                        .foregroundStyle(ai.observing ? Color.ice : model.skin.muted)
                    Text(ai.observing ? model.l("Наблюдение","Live") : model.l("Снимок","Snapshot"))
                        .fontWeight(.semibold)
                    Text(Date(timeIntervalSince1970:feed.checked),format:.dateTime.day().month().hour().minute().second())
                        .foregroundStyle(model.skin.muted).monospacedDigit()
                    Spacer(minLength:6)
                    HStack(spacing:7) {
                        Image(systemName:"magnifyingglass").foregroundStyle(model.skin.muted)
                        TextField(model.l("Поиск по чатам","Search chats"),text:$search).textFieldStyle(.plain)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName:"xmark.circle.fill") }
                                .buttonStyle(.plain).accessibilityLabel(model.l("Сбросить","Clear"))
                        }
                    }.padding(.horizontal,10).frame(width:195,height:30)
                        .background(Color.white.opacity(0.07),in:RoundedRectangle(cornerRadius:8))
                }.font(.planet(12,500)).padding(.vertical,15)
                Color.line.frame(height:1)
                let rows = chats
                if rows.isEmpty {
                    ContentUnavailableView(model.l("Нет подходящих чатов","No matching chats"),systemImage:"magnifyingglass")
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(rows) { chat in
                                let match = ai.jobs.first { $0.threadKey == chat.id && $0.updated >= chat.started && chat.started > 0 }
                                    ?? ai.jobs.first { $0.id == chat.id }
                                if let match {
                                    Button { show(match) } label: { row(chat,job:match) }.buttonStyle(.plain)
                                        .help(model.l("Открыть задачу","View task"))
                                } else {
                                    row(chat,job:nil).textSelection(.enabled)
                                }
                                Color.line.frame(height:1)
                            }
                        }
                    }
                }
                HStack {
                    Text(model.l("Чатов","Chats") + "  \(rows.count)").fontWeight(.semibold)
                    Spacer()
                    Text(ai.observing ? model.l("Проверка каждые 4 секунды","Checked every 4 seconds") :
                            model.l("Статусы на момент снимка","Statuses at the time of capture"))
                }.font(.callout).foregroundStyle(model.skin.muted).padding(.vertical,16)
            } else {
                ContentUnavailableView(model.l("Чаты Codex","Codex chats"),systemImage:"bubble.left.and.bubble.right",
                    description:Text(model.l("Для загрузки списка запустите «Снимок Codex.command».",
                                             "Run the Codex snapshot command to load the list.")))
            }
        }.padding(.horizontal,25)
    }

    private func row(_ chat: CodexChat, job: AIJob?) -> some View {
        let stale = chat.state == .running && (ai.feed?.checked ?? 0)-chat.updated > 3600
        let label = stale ? model.l("Нет обновлений","No updates") : chat.state.label(model.prefs.language)
        let active = chat.state == .running && !stale
        let color:Color = chat.state == .failed ? AIState.failed.color : (active && ai.observing ? .ice : model.skin.muted)
        return HStack(spacing:12) {
            Image(systemName:active && ai.observing ? "waveform" : "bubble.left")
                .font(.system(size:15)).foregroundStyle(color).frame(width:30,height:30)
                .background(color.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
            VStack(alignment:.leading,spacing:4) {
                Text(chat.title).font(.planet(14,600)).lineLimit(1).truncationMode(.tail)
                Text(chat.project).font(.planet(12,500)).foregroundStyle(model.skin.muted).lineLimit(1)
            }
            Spacer(minLength:0)
            VStack(alignment:.trailing,spacing:4) {
                Text(label).foregroundStyle(color)
                Text(Date(timeIntervalSince1970:chat.updated),format:.dateTime.day().month().hour().minute())
                    .foregroundStyle(model.skin.muted).monospacedDigit()
            }.font(.planet(12,500))
            Image(systemName:"chevron.right").font(.caption).foregroundStyle(model.skin.muted).opacity(job == nil ? 0 : 1)
        }.padding(.vertical,11).contentShape(Rectangle()).help(chat.title)
    }
}
