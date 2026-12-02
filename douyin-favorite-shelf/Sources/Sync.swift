import SwiftUI
import WebKit

@MainActor final class ProfileReader: ObservableObject {
    let browser: WKWebView
    let ownProfile: WKWebView
    private func readOwnWorks() async throws -> Set<String> {
        guard let file = Bundle.main.url(forResource:"ownPosts",withExtension:"js") else { throw CocoaError(.fileNoSuchFile) }
        let code = try String(contentsOf:file,encoding:.utf8)
        ownProfile.load(URLRequest(url:URL(string:"https://www.douyin.com/user/self")!))
        var ids = Set<String>(), idle = 0
        var profileLoaded = false
        for _ in 0..<900 {
            try await Task.sleep(for:.milliseconds(650))
            guard !ownProfile.isLoading,
                  let page = try await ownProfile.evaluateJavaScript(code) as? [String:Any],
                  let batch = page["ids"] as? [String] else {
                idle += 1
                if idle > 35 { break }
                continue
            }
            profileLoaded = true
            let before = ids.count
            ids.formUnion(batch)
            let expected = page["expected"] as? Int ?? -1
            if expected == ids.count || page["ended"] as? Bool == true { return ids }
            idle = before == ids.count ? idle + 1 : 0
            if idle > 35 { break }
        }
        let reason = profileLoaded ? "作品列表没有加载完整" : "没有读到已登录账号的作品页"
        throw NSError(domain:"FavoriteShelf",code:1,userInfo:[NSLocalizedDescriptionKey:reason + "，请稍后重新同步收藏。"])
    }
    @Published var source = "收藏"
    @Published var status = "登录自己的抖音账号，进入个人主页，打开收藏或喜欢，再选对应的来源。"
    @Published var running = false
    private var task: Task<Void, Never>?

    init(automatic: Bool = false) {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.inactiveSchedulingPolicy = .none
        let frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        browser = WKWebView(frame: frame, configuration: configuration)
        ownProfile = WKWebView(frame: frame, configuration: configuration)
        if automatic { return }
        browser.load(URLRequest(url: URL(string: "https://www.douyin.com/user/self")!))
    }
    func selectList() async {
        guard browser.url?.host == "www.douyin.com", browser.url?.path.hasPrefix("/user/") == true else {
            status = "请先在抖音网页中打开个人主页。"; return
        }
        let code = """
        if (window.shelfPick) document.removeEventListener('click', window.shelfPick, true);
        window.shelfList = null;
        window.shelfPick = event => {
          event.preventDefault(); event.stopImmediatePropagation();
          const link = event.target.closest('a[href]');
          if (!link || !/^\\/(video|note)\\/\\d+/.test(link.pathname)) return;
          let root = link.closest('ul,[role=list]');
          if (!root) {
            root = link.parentElement;
            while (root && root !== document.body && root.querySelectorAll('a[href*="/video/"],a[href*="/note/"]').length < 2) root = root.parentElement;
          }
          if (!root || ['MAIN','BODY','HTML'].includes(root.tagName)) return;
          window.shelfList = root; window.shelfConfirmedSource = '\(source)';
          root.style.outline = '3px solid #2bba91';
          document.removeEventListener('click', window.shelfPick, true);
        };
        document.addEventListener('click',window.shelfPick,true); true;
        """
        do { _ = try await browser.evaluateJavaScript(code); status = "点一个作品封面。看到绿色边框圈住正确的列表后，点「开始同步」。" }
        catch { status = error.localizedDescription }
    }
    func start(_ library: Library) {
        guard !running else { return }
        let label = source
        running = true
        task = Task {
            defer { running = false }
            do { _ = try await collect(library, label: label) }
            catch { status = Task.isCancelled ? "同步已停止，已保存的条目可以查看。" : error.localizedDescription }
        }
    }
    private func failure(_ message: String) -> NSError {
        NSError(domain: "FavoriteShelf", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
    }
    func automaticSync(_ library: Library) async throws -> Int {
        let url = URL(string: "https://www.douyin.com/user/self?showTab=favorite_collection")!
        browser.load(URLRequest(url: url))
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(500))
            let ready = try? await browser.evaluateJavaScript("""
                location.hostname === 'www.douyin.com' && location.pathname === '/user/self'
                  && [...document.querySelectorAll('[role=tab][aria-selected=true]')]
                       .some(tab => tab.textContent.trim() === '收藏')
                  && [...document.querySelectorAll('[data-e2e="user-favorite-list"],[data-e2e="user-collect-list"],[data-e2e="user-collect-video-list"]')]
                       .some(list => list.getClientRects().length > 0)
                """) as? Bool
            if ready == true { return try await collect(library, label: "收藏", automatic: true) }
        }
        throw failure("没有读到已登录的收藏视频列表。请在「同步抖音」检查登录状态。")
    }
    private func collect(_ library: Library, label: String, automatic: Bool = false) async throws -> Int {
        guard let file = Bundle.main.url(forResource: "scan", withExtension: "js") else { throw CocoaError(.fileNoSuchFile) }
        let scan = try String(contentsOf: file, encoding: .utf8)
        var seen = Set<String>(), previous = -1, idle = 0, added = 0
        var ownIDs = Set<String>(), skipped = Set<String>()
        if label == "收藏" {
            status = "正在核对本人发布的作品……"
            ownIDs = try await readOwnWorks()
            try Task.checkCancellation()
            guard library.rememberOwnWorks(ownIDs) else { throw failure("保存筛选结果失败，请重试。") }
        }
        for _ in 0..<500 {
            try Task.checkCancellation()
            let value = try await browser.evaluateJavaScript("window.shelfSource = '\(label)';\n" + scan)
            try Task.checkCancellation()
            guard let page = value as? [String: Any] else { throw failure("网页暂未返回作品列表。") }
            if let error = page["error"] as? String { throw failure(error) }
            let data = try JSONSerialization.data(withJSONObject: page["rows"] ?? [])
            let rows = try JSONDecoder().decode([WebWork].self, from: data)
            let before = seen.count
            seen.formUnion(rows.map(\.url))
            var next = library.items
            for row in rows {
                if let id = Shelf.workID(row.url), ownIDs.contains(id) { skipped.insert(id) }
            }
            added += Shelf.merge(rows, source: label, ownIDs: ownIDs, into: &next)
            if next != library.items && !library.commit(next) { throw failure("本批保存失败，请检查磁盘后重试。") }
            let position = page["position"] as? Int ?? -1
            idle = before == seen.count && previous == position ? idle + 1 : 0
            previous = position
            status = "已读 \(seen.count) 条，跳过本人作品 \(skipped.count) 条，新增 \(added) 条。"
            if idle >= 6 {
                if automatic && seen.isEmpty && page["empty"] as? Bool != true { throw failure("收藏页尚未显示任何作品，请稍后重试。") }
                return added
            }
            try await Task.sleep(for: .milliseconds(850))
        }
        throw failure("本轮读取达到滚动上限，已保存读到的作品。")
    }
    func stop() { task?.cancel() }
}
struct ProfilePage: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
struct SyncSheet: View {
    @StateObject private var reader = ProfileReader()
    @ObservedObject var library: Library
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("当前网页列表", selection: $reader.source) { Text("收藏").tag("收藏"); Text("喜欢").tag("喜欢") }.frame(width:180).disabled(reader.running)
                Button("选定列表") { Task { await reader.selectList() } }.disabled(reader.running)
                Button(reader.running ? "停止同步" : "开始同步") { if reader.running { reader.stop() } else { reader.start(library) } }
                Spacer()
                Button("完成") { reader.stop(); dismiss() }
            }
            Text(reader.status).font(.callout).textSelection(.enabled)
            ProfilePage(view: reader.browser).background { ProfilePage(view:reader.ownProfile).allowsHitTesting(false).accessibilityHidden(true) }
        }.padding().frame(minWidth:820,minHeight:580).onDisappear { reader.stop() }
    }
}
