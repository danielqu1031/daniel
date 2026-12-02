import Foundation

enum SpeechJob {
    static func run(link: String, media: URL?, model: URL) throws -> String {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        let input: URL
        if let media { input = media } else {
            try execute("yt-dlp", ["--ignore-config","--no-playlist","--no-progress","--socket-timeout","20","-f","bestaudio/best","-o","source.%(ext)s","--",link], at: scratch)
            guard let download = try fm.contentsOfDirectory(at: scratch, includingPropertiesForKeys:nil).first(where: { $0.lastPathComponent.hasPrefix("source.") && $0.pathExtension != "part" }) else { throw problem("读取作品失败，请选择本机的音视频文件。") }
            input = download
        }
        try execute("ffmpeg", ["-nostdin","-loglevel","error","-i",input.path,"-vn","-ar","16000","-ac","1","-c:a","pcm_s16le","speech.wav"], at: scratch)
        try execute("whisper-cli", ["-m",model.path,"-l","auto","-f","speech.wav","-otxt","-of","transcript"], at: scratch)
        let text = try String(contentsOf:scratch.appendingPathComponent("transcript.txt"), encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { throw problem("这条作品没有识别出文字。") }
        return text
    }

    private static func problem(_ message: String) -> NSError {
        NSError(domain:"FavoriteShelf",code:1,userInfo:[NSLocalizedDescriptionKey:message])
    }
    private static func execute(_ name:String, _ args:[String], at directory:URL) throws {
        let paths = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path,"/opt/homebrew/bin","/usr/local/bin","/usr/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy:":")
        guard let tool = paths.map({ URL(fileURLWithPath:$0).appendingPathComponent(name) }).first(where:{ FileManager.default.isExecutableFile(atPath:$0.path) }) else { throw problem("找不到 \(name)。请按仓库 README 的离线转写说明安装。") }
        let p = Process()
        p.executableURL = tool; p.arguments = args; p.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = paths.joined(separator:":"); p.environment = environment
        let log = directory.appendingPathComponent("job.log")
        FileManager.default.createFile(atPath: log.path, contents:nil)
        let handle = try FileHandle(forWritingTo:log)
        defer { try? handle.close() }
        p.standardOutput = handle; p.standardError = handle
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let detail = (try? String(contentsOf:log,encoding:.utf8))?.split(separator:"\n").last.map { String($0.prefix(200)) } ?? ""
            throw problem("\(name) 执行失败。\(detail)")
        }
    }
}
