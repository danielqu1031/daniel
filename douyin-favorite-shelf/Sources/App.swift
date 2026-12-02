import SwiftUI
import UserNotifications
import UniformTypeIdentifiers

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor let library = Library()
    @MainActor lazy var daily = DailySync(library: library)
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        daily.startClock()
        if !ProcessInfo.processInfo.arguments.contains("--daily-sync") { NSApp.activate(ignoringOtherApps: true) }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}

@MainActor final class Library: ObservableObject {
    @Published var items = [Favorite]()
    var listedItems: [Favorite] { items.filter { $0.excludedOwnCollection != true } }
    var ownIDs: Set<String> { Set(UserDefaults.standard.stringArray(forKey:"ownWorkIDs") ?? []) }
    func rememberOwnWorks(_ ids: Set<String>) -> Bool {
        var next = items
        Shelf.excludePrevious(ids, in:&next)
        guard next == items || commit(next) else { return false }
        UserDefaults.standard.set(Array(ids),forKey:"ownWorkIDs")
        return true
    }
    @Published var message = ""
    private(set) var ready = false
    @Published private(set) var demo = false
    @Published var processing: String?
    @Published var batchActive = false
    @Published var stopAfterCurrent = false
    private var database: URL { base.appendingPathComponent(demo ? "演示.json" : "收藏.json") }
    private let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("KuanggeFavoriteShelfShowcase")
    init() {
        do {
            guard let seed = Bundle.main.url(forResource: "Seed", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
            let stored = try Shelf.load(database, seed: seed)
            let organized = Shelf.organize(stored)
            if organized != stored { try Shelf.save(organized, to: database) }
            items = organized
            ready = true
        } catch { message = "收藏读取失败：" + error.localizedDescription }
    }
    func switchMode() {
        guard processing == nil, ready else { return }
        let destination = base.appendingPathComponent(demo ? "收藏.json" : "演示.json")
        do {
            let next = FileManager.default.fileExists(atPath:destination.path)
                ? try JSONDecoder().decode([Favorite].self, from:Data(contentsOf:destination))
                : (demo ? [] : Shelf.examples)
            let organized = Shelf.organize(next)
            if organized != next { try Shelf.save(organized, to: destination) }
            items = organized; demo.toggle()
        } catch { message = error.localizedDescription }
    }
    func exportNotes(knowledgeOnly: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = "导出到这里"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let folder = parent.appendingPathComponent("收藏笔记-" + UUID().uuidString.prefix(8))
        do { try Archive.write(knowledgeOnly ? listedItems.filter(\.inKnowledgeBase) : listedItems, into:folder); NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        catch { message = "导出失败：" + error.localizedDescription }
    }
    func transcribeMissing(_ selection: [Favorite]) {
        guard processing == nil else { return }
        let queue = selection.filter { !$0.isExample && $0.transcript == nil && !$0.id.contains("/note/") }
        guard !queue.isEmpty else { message = "当前列表没有待转写视频。"; return }
        let panel = NSOpenPanel(); panel.prompt = "选择模型并开始"; panel.message = "依次转写当前列表的 \(queue.count) 条视频。请选择 whisper.cpp 多语言模型（.bin）。"
        guard panel.runModal() == .OK, let model = panel.url else { return }
        batchActive = true; stopAfterCurrent = false; processing = queue.first?.id
        Task {
            var done = 0, failures = 0, detail = ""
            defer { batchActive = false; processing = nil }
            for item in queue {
                if stopAfterCurrent { break }
                processing = item.id
                do {
                    let text = try await Task.detached(priority:.utility) { try SpeechJob.run(link:item.id,media:nil,model:model) }.value
                    guard var current = items.first(where:{ $0.id == item.id }) else { continue }
                    current.transcript = text
                    guard update(current) else { return }
                    done += 1
                } catch {
                    failures += 1; detail = error.localizedDescription
                    if detail.hasPrefix("找不到") { break }
                }
            }
            message = "本轮转写成功 \(done) 条，失败 \(failures) 条。" + (detail.isEmpty ? "" : "最近一次错误：" + detail)
        }
    }

    func transcribe(_ item: Favorite, local: Bool) {
        guard processing == nil else { return }
        var media: URL?
        if local {
            let picker = NSOpenPanel(); picker.prompt = "选择音视频"; picker.allowedContentTypes = [.movie,.audio]
            guard picker.runModal() == .OK, let file = picker.url else { return }; media = file
        }
        let picker = NSOpenPanel(); picker.prompt = "选择本地 Whisper 模型"; picker.message = "选择 whisper.cpp 的多语言 ggml 模型文件（.bin）。"
        guard picker.runModal() == .OK, let model = picker.url else { return }
        processing = item.id
        let file = media
        Task {
            defer { processing = nil }
            do {
                let text = try await Task.detached(priority:.utility) { try SpeechJob.run(link:item.id,media:file,model:model) }.value
                guard var current = items.first(where:{ $0.id == item.id }) else { return }
                current.transcript = text; _ = update(current)
            } catch { message = error.localizedDescription }
        }
    }
    func commit(_ next: [Favorite]) -> Bool {
        guard ready else { return false }
        do { let organized = Shelf.organize(next); try Shelf.save(organized, to: database); items = organized; return true }
        catch { message = "保存失败：" + error.localizedDescription; return false }
    }
    func update(_ item: Favorite) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return false }
        var next = items; next[idx] = item
        next[idx].firstCollectionAt = items[idx].firstCollectionAt
        next[idx].excludedOwnCollection = items[idx].excludedOwnCollection
        next[idx].sources = items[idx].sources
        next[idx].transcript = item.transcript ?? items[idx].transcript
        return commit(next)
    }
    func setReminder(_ item: Favorite) async {
        guard let date = item.due, date > Date(), update(item) else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [item.id])
        do {
            guard try await center.requestAuthorization(options: [.alert,.sound]) else {
                message = "已加入提醒清单。要在桌面收到通知，请在系统设置中允许通知。"; return
            }
            guard items.first(where: { $0.id == item.id })?.due == date else { return }
            let content = UNMutableNotificationContent()
            content.title = item.reminderText.isEmpty ? "该用这条收藏了" : item.reminderText
            content.body = item.title; content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: date), repeats: false)
            try await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        } catch { message = "已加入提醒清单。系统通知未排入：" + error.localizedDescription }
    }
    func finish(_ item: Favorite) {
        var changed = item; changed.due = nil; changed.reminderText = ""
        if update(changed) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [item.id]) }
    }
}

@MainActor extension Library {
    func knowledgeFolder(chooseAgain: Bool = false) -> URL? {
        if !chooseAgain, let path = UserDefaults.standard.string(forKey:"knowledgeFolder") {
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath:path, isDirectory:&directory), directory.boolValue {
                return URL(fileURLWithPath:path,isDirectory:true)
            }
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "选择 Codex 做任务时会读取的个人知识库文件夹。"
        panel.prompt = "使用这个文件夹"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        UserDefaults.standard.set(url.path,forKey:"knowledgeFolder")
        return url
    }
    func openKnowledgeFolder(chooseAgain: Bool = false) {
        guard let url = knowledgeFolder(chooseAgain:chooseAgain) else { return }
        if !NSWorkspace.shared.open(url) { message = "访达无法打开这个文件夹。" }
    }
    func syncKnowledge(_ item: Favorite) {
        guard !demo, let current = listedItems.first(where:{ $0.id == item.id }),
              !ownIDs.contains(Shelf.workID(item.id) ?? ""), let folder = knowledgeFolder() else { return }
        var changed = current
        changed.note = item.note
        changed.taskHint = item.taskHint
        do {
            let file = try KnowledgeFile.save(changed,to:folder)
            changed.knowledgeMember = true
            if update(changed) { message = "已同步到 " + folder.lastPathComponent + "/" + file.lastPathComponent }
        } catch { message = "同步失败：" + error.localizedDescription }
    }
}

enum Editor: String, Identifiable { case add, info, remind, knowledge, proofread; var id: String { rawValue } }

struct Dashboard: View {
    @ObservedObject var library: Library
    @ObservedObject var daily: DailySync
    @State private var scheduleOpen = false
    @State private var syncOpen = false
    @State private var group = "全部收藏"
    @State private var search = ""
    @State private var selected: String?
    @State private var editor: Editor?
    @State private var draft = Favorite(id: "", title: "")
    @State private var input = ""
    @State private var categoryText = ""
    @State private var time = Date()
    private let fixed = ["全部收藏","今日新增","使用提醒","喜欢"]
    @State private var expanded: Set<String> = ["工作"]
    var filtered: [Favorite] {
        let values = library.listedItems.filter { item in
            let match = group == "全部收藏" || (group == "使用提醒" && item.due != nil)
                || (group == "今日新增" && item.addedToCollection(on: daily.day))
                || (group == "喜欢" && (item.sources ?? []).contains("喜欢")) || item.category == group
            return match && (search.isEmpty || item.matchesText.localizedCaseInsensitiveContains(search))
        }
        if group == "今日新增" { return values.sorted { ($0.collectionDate ?? .distantPast) > ($1.collectionDate ?? .distantPast) } }
        return group == "使用提醒" ? values.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) } : values
    }
    func edit(_ mode: Editor, _ item: Favorite) {
        draft = item
        categoryText = item.category
        if mode == .info { draft.shortTitle = item.displayTitle }
        time = max(item.due ?? .distantPast, Date().addingTimeInterval(3600)); editor = mode
    }
    var body: some View {
        NavigationSplitView {
            List(selection: $group) {
                Section("我的收藏") {
                    ForEach(Array(fixed.enumerated()), id: \.offset) { i, value in
                        Label(value, systemImage: ["tray.full","calendar.badge.plus","bell","heart"][i])
                            .badge(value == "今日新增" ? library.listedItems.filter { $0.addedToCollection(on: daily.day) }.count : 0).tag(value)
                    }
                    Button { library.openKnowledgeFolder() } label: {
                        Label("个人知识库", systemImage:"folder")
                    }.buttonStyle(.plain)
                }
                Section("收藏分类") {
                    ForEach(Catalog.sections, id: \.name) { section in
                        DisclosureGroup(isExpanded:Binding(get:{ expanded.contains(section.name) },set:{ open in
                            if open { expanded.insert(section.name) } else { expanded.remove(section.name) }
                        })) {
                            ForEach(section.children, id: \.self) { child in
                                Text(child).badge(library.listedItems.filter { $0.category == child }.count).tag(child)
                            }
                        } label: { Text(section.name).fontWeight(.semibold) }
                    }
                    Text(Catalog.pending).badge(library.listedItems.filter { $0.category == Catalog.pending }.count).tag(Catalog.pending)
                }
            }.navigationSplitViewColumnWidth(min: 180, ideal: 205)
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                Text(library.demo ? "演示 · " + group : group).font(.title2.bold())
                TextField("搜索标题、用途、逐字稿或笔记", text: $search).textFieldStyle(.roundedBorder)
                Text("\(filtered.count) 条").font(.caption).foregroundStyle(.secondary)
                if group == "今日新增" && filtered.isEmpty && search.isEmpty {
                    Text("今天还没有新入库的收藏").foregroundStyle(.secondary).padding(.vertical)
                }
                List(filtered, selection: $selected) { item in
                    Text(item.displayTitle).lineLimit(1).help(item.displayTitle).padding(.vertical, 4).tag(item.id)
                }
            }.padding().navigationSplitViewColumnWidth(min: 230, ideal: 305)
        } detail: {
            if let item = filtered.first(where: { $0.id == selected }) {
                ScrollView { VStack(alignment: .leading, spacing: 18) {
                    Text(Catalog.path(item.category)).font(.caption).foregroundStyle(.secondary)
                    Text(item.displayTitle).font(.title.bold())
                    if !item.author.isEmpty { Text(item.author).foregroundStyle(.secondary) }
                    if !item.summary.isEmpty { Text(item.summary) }
                    if !item.isExample, let url = URL(string: item.id) { Link("打开抖音原作 ↗", destination: url) }
                    Divider()
                    HStack {
                        Button("调整分类") { edit(.info,item) }
                        Button("同步到个人知识库") { edit(.knowledge,item) }
                            .buttonStyle(.borderedProminent).disabled(library.demo)
                        Button(item.due == nil ? "设使用提醒" : "改提醒") { edit(.remind,item) }
                    }
                    if item.title != item.displayTitle { GroupBox("原作说明") { Text(item.title).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) } }
                    if let raw = item.transcript {
                        GroupBox("逐字稿 · 机器原稿") { Text(raw).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                        Button("校对逐字稿") { edit(.proofread,item); input = item.corrected ?? raw }
                    }
                    if let corrected = item.corrected { GroupBox("人工校对稿") { Text(corrected).textSelection(.enabled) } }
                    if !item.isExample {
                        HStack {
                            Button("转写原视频") { library.transcribe(item, local:false) }
                            Button("转写本机音视频") { library.transcribe(item, local:true) }
                        }.disabled(library.processing != nil)
                        if library.processing == item.id { ProgressView("正在本机转写") }
                    }
                    if let date = item.due {
                        GroupBox("使用提醒") { VStack(alignment: .leading) { Text(date.formatted()); Text(item.reminderText); Button("完成提醒") { library.finish(item) } }.frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    if !item.note.isEmpty { GroupBox("我的知识笔记") { Text(item.note).frame(maxWidth: .infinity,alignment: .leading).textSelection(.enabled) } }
                }.padding(28).frame(maxWidth: .infinity, alignment: .leading) }
            } else if library.items.isEmpty {
                ContentUnavailableView("把收藏带回电脑", systemImage:"bookmark", description:Text("点「同步抖音」读取自己的列表，或点「体验示例」试用三条虚构收藏。"))
            } else { ContentUnavailableView("选一条收藏", systemImage: "bookmark", description: Text("查看原作、安排提醒，或记下你想用的方法。")) }
        }
        .toolbar {
            Button(library.demo ? "返回我的收藏" : "体验示例") {
                library.switchMode(); group = fixed[0]; search = ""; selected = library.listedItems.first?.id
            }.disabled(library.processing != nil || !library.ready || daily.running)
            Button("同步抖音") { daily.manualSheetOpen = true; syncOpen = true }.disabled(library.demo || !library.ready || daily.running)
            Button("每日同步") { scheduleOpen.toggle() }
                .disabled(library.demo || !library.ready)
            Menu("更多") {
                Button("从已有索引补全短标题…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.init(filenameExtension:"md") ?? .plainText]
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    do {
                        var next = library.items
                        let count = Titles.applyIndex(try String(contentsOf:url,encoding:.utf8), to:&next)
                        if count == 0 || library.commit(next) { library.message = "已匹配并补全 " + String(count) + " 个短标题。" }
                    } catch { library.message = error.localizedDescription }
                }.disabled(library.demo)
                Button("更换个人知识库文件夹") { library.openKnowledgeFolder(chooseAgain:true) }
                Button("导出已选知识笔记") { library.exportNotes(knowledgeOnly:true) }
                    .disabled(!library.listedItems.contains(where: \.inKnowledgeBase))
                Button("批量转写当前列表") { library.transcribeMissing(filtered) }.disabled(library.demo || library.processing != nil || filtered.isEmpty)
                if library.batchActive { Button("当前条目完成后停止") { library.stopAfterCurrent = true } }
            }
            Button("导出笔记") { library.exportNotes(knowledgeOnly:false) }.disabled(library.listedItems.isEmpty)
            Button { input = ""; editor = .add } label: { Label("添加收藏",systemImage:"plus") }.disabled(library.demo || !library.ready)
        }
        .sheet(isPresented: $scheduleOpen) {
            VStack(alignment: .leading, spacing: 16) {
                Toggle("每日自动同步", isOn: Binding(get: { daily.enabled }, set: { daily.setEnabled($0) }))
                    .toggleStyle(.switch)
                Text("每天上午 9:00 同步抖音收藏。Mac 休眠时，唤醒后补同步。")
                    .font(.callout).foregroundStyle(.secondary)
                if !daily.status.isEmpty { Text(daily.status).font(.callout).textSelection(.enabled) }
                HStack {
                    Button(daily.running ? "正在同步…" : "立即同步一次") { daily.run() }.disabled(daily.running)
                    Spacer()
                    Button("完成") { scheduleOpen = false }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 360)
        }
        .sheet(isPresented:$syncOpen, onDismiss: { daily.manualSheetOpen = false }) { SyncSheet(library:library) }
        .sheet(item: $editor) { mode in
            VStack(alignment: .leading, spacing: 14) {
                switch mode {
                case .proofread:
                    Text("校对逐字稿").font(.title2.bold()); TextEditor(text:$input)
                case .add:
                    Text("添加抖音收藏").font(.title2.bold())
                    Text("每行粘贴一条抖音分享文案或作品链接。带标题的分享文案可按关键词初分用途。")
                    TextEditor(text: $input)
                case .info:
                    Text("调整分类").font(.title2.bold())
                    Picker("分类", selection:$categoryText) {
                        Text(Catalog.pending).tag(Catalog.pending)
                        ForEach(Catalog.sections,id:\.name) { section in
                            Section(section.name) {
                                ForEach(section.children,id:\.self) { Text($0).tag($0) }
                            }
                        }
                    }
                    TextField("短标题",text:Binding(get:{ draft.shortTitle ?? "" },set:{ draft.shortTitle = $0 }))
                    TextField("内容提要",text:$draft.summary,axis:.vertical)
                case .remind:
                    Text("什么时候用这条收藏？").font(.title2.bold())
                    Text(draft.title); DatePicker("提醒时间",selection:$time,in:Date()...,displayedComponents:[.date,.hourAndMinute]); TextField("到时候想做什么？",text:$draft.reminderText)
                case .knowledge:
                    Text("同步到个人知识库").font(.title2.bold())
                    Text(draft.displayTitle)
                    TextField("适合 Codex 在什么任务里参考？",text:Binding(get:{ draft.taskHint ?? "" },set:{ draft.taskHint = $0 }))
                    Text("方法与个人备注").font(.caption)
                    TextEditor(text:$draft.note)
                }
                HStack { Spacer(); Button("取消") { editor = nil }; Button(mode == .knowledge ? "同步到文件夹" : "保存") { save(mode) }.keyboardShortcut(.defaultAction).disabled((mode == .add && input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) || (mode == .remind && time <= Date()) || (mode == .info && (draft.shortTitle ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)) }
            }.padding(24).frame(width:520,height:mode == .info ? 420 : 300)
        }
        .alert("抖音收藏家",isPresented:Binding(get:{ !library.message.isEmpty },set:{ if !$0 { library.message = "" } })) { Button("好") { library.message = "" } } message: { Text(library.message) }
    }
    func save(_ mode: Editor) {
        switch mode {
        case .proofread:
            let clean = input.trimmingCharacters(in:.whitespacesAndNewlines)
            draft.corrected = clean.isEmpty ? nil : clean
            editor = nil; _ = library.update(draft)
        case .add:
            var next = library.items
            let result = Shelf.importLines(input, ownIDs:library.ownIDs, into: &next)
            editor = nil
            guard result.added == 0 || library.commit(next) else { return }
            if result.added > 0 { group = fixed[0]; search = ""; selected = next.last?.id }
            library.message = "已添加 \(result.added) 条，已有 \(result.duplicates) 条，跳过本人作品 \(result.excluded) 条，未识别 \(result.invalid) 行。"
        case .info:
            draft.primaryCategory = categoryText; draft.manualCategories = true
            editor = nil; _ = library.update(draft)
        case .knowledge:
            editor = nil; library.syncKnowledge(draft)
        case .remind:
            draft.due = time; let updated = draft; editor = nil; Task { await library.setReminder(updated) }
        }
    }
}

@main struct FavoriteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Window("抖音收藏家", id: "library") { Dashboard(library: delegate.library, daily: delegate.daily).frame(minWidth:880,minHeight:500) }.defaultSize(width: 1060,height:650) }
}
