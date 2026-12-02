import AppKit
import SwiftUI

// launchd opens the same app even if the user quit it. The in-process check also
// catches up on login, wake or a late launch, using the local calendar.
@MainActor final class DailySync: ObservableObject {
    private let library: Library
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var job: Task<Void, Never>?
    private var readerWindow: NSWindow?
    var manualSheetOpen = false
    @Published private(set) var enabled: Bool
    @Published private(set) var running = false
    @Published private(set) var day = Date()
    @Published private(set) var status: String
    private static let label = "com.kuangge.FavoriteShelf.daily"
    private let agentFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/" + DailySync.label + ".plist")

    init(library: Library) {
        self.library = library
        enabled = defaults.bool(forKey: "dailyEnabled")
        status = defaults.string(forKey: "dailyStatus") ?? ""
    }
    func startClock() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }
    func tick(now: Date = Date()) {
        if !Calendar.current.isDate(day, inSameDayAs: now) { day = now }
        guard enabled, Calendar.current.component(.hour, from: now) >= 9 else { return }
        if let success = defaults.object(forKey: "dailySuccess") as? Date,
           Calendar.current.isDate(success, inSameDayAs: now) { return }
        if let attempt = defaults.object(forKey: "dailyAttempt") as? Date,
           now.timeIntervalSince(attempt) >= 0, now.timeIntervalSince(attempt) < 3600 { return }
        run()
    }
    private func launchctl(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let reason = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw NSError(domain: "DailySync", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: reason.trimmingCharacters(in: .whitespacesAndNewlines)])
        }
    }
    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        let domain = "gui/" + String(getuid())
        do {
            if value {
                let plist: [String: Any] = [
                    "Label": Self.label,
                    "ProgramArguments": ["/usr/bin/open", "-gj", "-a", Bundle.main.bundlePath, "--args", "--daily-sync"],
                    "StartCalendarInterval": ["Hour": 9, "Minute": 0],
                    "RunAtLoad": true
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try FileManager.default.createDirectory(at: agentFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: agentFile, options: .atomic)
                if (try? launchctl(["print", domain + "/" + Self.label])) != nil {
                    try launchctl(["bootout", domain + "/" + Self.label])
                }
                do { try launchctl(["bootstrap", domain, agentFile.path]) }
                catch { try? FileManager.default.removeItem(at: agentFile); throw error }
            } else {
                if (try? launchctl(["print", domain + "/" + Self.label])) != nil {
                    try launchctl(["bootout", domain + "/" + Self.label])
                }
                if FileManager.default.fileExists(atPath: agentFile.path) { try FileManager.default.removeItem(at: agentFile) }
                job?.cancel()
            }
            enabled = value
            defaults.set(value, forKey: "dailyEnabled")
            defaults.removeObject(forKey: "dailyAttempt")
            tick()
        } catch { library.message = "更改每日同步失败：" + error.localizedDescription }
    }
    func run() {
        guard !running, !manualSheetOpen, !library.demo, library.ready else { return }
        running = true
        defaults.set(Date(), forKey: "dailyAttempt")
        status = "正在读取抖音收藏…"
        let reader = ProfileReader(automatic: true)
        // Keep both pages laid out at a real desktop size for the virtualized lists.
        let frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let container = NSView(frame: frame)
        container.addSubview(reader.ownProfile)
        container.addSubview(reader.browser)
        window.contentView = container
        readerWindow = window
        job = Task {
            defer { readerWindow = nil; running = false; job = nil }
            do {
                let added = try await reader.automaticSync(library)
                try Task.checkCancellation()
                defaults.set(Date(), forKey: "dailySuccess")
                status = Date.now.formatted(date: .abbreviated, time: .shortened) + " 同步完成，本次新入库 " + String(added) + " 条。"
            } catch {
                status = Task.isCancelled ? "已停止自动同步。" : "同步未完成：" + error.localizedDescription
            }
            defaults.set(status, forKey: "dailyStatus")
        }
    }
}
