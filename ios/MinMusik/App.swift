// Musik – rigtig iPhone-app rundt om den samme side som web-versionen.
// Hvorfor: som web-app på hjemmeskærmen deler iPhone én proces med andre web-apps
// (låseskærmen åbnede Football Manager, og lukkes den, lukker Musik også).
// En rigtig app kører for sig selv og kan spille i baggrunden.
//
// Sikkerhed: siden serveres fra appens egne filer på en lille server, der KUN lytter på
// telefonens interne adresse (localhost). Det eneste, der hentes udefra, er podcasts.
import UIKit
import WebKit
import AVFoundation
import Network
import BackgroundTasks
import UserNotifications
import ImageIO
import CryptoKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Musik spiller videre med skærmen låst og i baggrunden
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        PodWatch.register()
        _ = BgLoader.shared
        return true
    }
    // iPhone vækker appen kort, når en hentning er færdig, mens telefonen var låst
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        BgLoader.shared.finished = completionHandler
    }
}

// v85: vinduet oprettes her. Apps bygget med iOS 27 lukkes af iPhone ved start, hvis de ikke bruger "scener"
// (se også UIApplicationSceneManifest i project.yml).
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.backgroundColor = .black
        w.rootViewController = WebViewController()
        w.makeKeyAndVisible()
        window = w
    }
    func sceneDidEnterBackground(_ scene: UIScene) { PodWatch.schedule() }
}

// Nye podcast-afsnit: iPhone vækker appen i baggrunden en gang imellem (iPhone bestemmer hvornår),
// og så tjekker den feeds for de podcasts, du abonnerer på. Er der et nyt afsnit, kommer en
// notifikation. Alt sker på telefonen: ingen server, ingen nøgler, intet sendes ud ud over at hente feedet.
enum PodWatch {
    static let id = "dk.drisko20.minmusik.podcasts"
    private static let key = "podWatch"   // [[url, titel, nyeste guid]]
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { t in
            schedule()
            let task = Task { await check(); t.setTaskCompleted(success: true) }
            t.expirationHandler = { task.cancel() }
        }
    }
    static func schedule() {
        guard !(UserDefaults.standard.array(forKey: key) ?? []).isEmpty else { return }
        let r = BGAppRefreshTaskRequest(identifier: id)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
    // Siden fortæller, hvilke podcasts du følger, og hvilket afsnit der er det nyeste, du har set
    static func update(_ shows: [[String: Any]]) {
        let list = shows.compactMap { d -> [String]? in
            guard let u = d["url"] as? String, u.hasPrefix("http") else { return nil }
            return [u, d["title"] as? String ?? "", d["last"] as? String ?? ""]
        }
        UserDefaults.standard.set(list, forKey: key)
        if !list.isEmpty {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            schedule()
        }
    }
    static func check() async {
        guard var list = UserDefaults.standard.array(forKey: key) as? [[String]] else { return }
        // v83: 6 ad gangen – iPhone giver kun ca. 30 sek. i baggrunden, og listen kan være lang
        await withTaskGroup(of: (Int, Newest.Ep?).self) { g in
            var todo = list.enumerated().filter { $0.element.count == 3 }.map { ($0.offset, $0.element[0]) }[...]
            for _ in 0..<6 { if let (i, u) = todo.popFirst() { g.addTask { (i, await newest(u)) } } }
            for await (i, ep) in g {
                if !Task.isCancelled, let (n, u) = todo.popFirst() { g.addTask { (n, await newest(u)) } }
                guard let ep, !ep.guid.isEmpty, ep.guid != list[i][2] else { continue }
                let first = list[i][2].isEmpty
                list[i][2] = ep.guid
                if first { continue }   // første gang: husk bare, hvad der er nyest
                let c = UNMutableNotificationContent()
                c.title = list[i][1].isEmpty ? "Nyt podcast-afsnit" : list[i][1]
                c.body = ep.title.isEmpty ? "Nyt afsnit" : ep.title
                c.sound = .default
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "ep-" + ep.guid, content: c, trigger: nil))
            }
        }
        UserDefaults.standard.set(list, forKey: key)
    }
    private static func newest(_ u: String) async -> Newest.Ep? {
        guard let url = URL(string: u) else { return nil }
        var rq = URLRequest(url: LocalServer.secure(url), timeoutInterval: 15)
        rq.setValue("MinMusik/1.0 (podcast-afspiller)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: rq) else { return nil }
        return Newest.find(data)
    }
}

// v86: podcast-afsnit hentes af iPhone selv, så de bliver færdige med låst skærm eller med appen i baggrunden.
// Filen ligger kun i appens egen mappe, til siden har flyttet den ind mellem de andre hentede afsnit.
final class BgLoader: NSObject, URLSessionDownloadDelegate {
    static let shared = BgLoader()
    var finished: (() -> Void)?
    private struct Item { var got: Int64 = 0, total: Int64 = 0, err = "" }
    private var items: [String: Item] = [:]
    private let lock = NSLock()
    private var session: URLSession!
    private let dir: URL
    override init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("afsnit", isDirectory: true)
        super.init()
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var d = dir, v = URLResourceValues(); v.isExcludedFromBackup = true; try? d.setResourceValues(v)
        // ryd op efter hentninger, som siden aldrig fik brug for
        for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m < Date(timeIntervalSinceNow: -3 * 86400) { try? fm.removeItem(at: f) }
        }
        let c = URLSessionConfiguration.background(withIdentifier: "dk.drisko20.minmusik.hent")
        c.isDiscretionary = false; c.sessionSendsLaunchEvents = true; c.timeoutIntervalForResource = 86400
        c.httpAdditionalHeaders = ["User-Agent": "MinMusik/1.0 (podcast-afspiller)", "Accept-Encoding": "identity"]
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }
    func file(_ u: String) -> URL {
        dir.appendingPathComponent(SHA256.hash(data: Data(u.utf8)).map { String(format: "%02x", $0) }.joined() + ".lyd")
    }
    private func size(_ u: String) -> Int64? {
        ((try? FileManager.default.attributesOfItem(atPath: file(u).path))?[.size] as? NSNumber)?.int64Value
    }
    private func set(_ u: String, _ change: (inout Item) -> Void) { lock.lock(); var i = items[u] ?? Item(); change(&i); items[u] = i; lock.unlock() }
    func start(_ u: String, _ url: URL, _ done: @escaping () -> Void) {
        if size(u) != nil { done(); return }
        session.getAllTasks { all in
            if !all.contains(where: { $0.taskDescription == u && ($0.state == .running || $0.state == .suspended) }) {
                self.set(u) { $0 = Item() }
                let t = self.session.downloadTask(with: url); t.taskDescription = u; t.resume()
            }
            done()
        }
    }
    func status(_ u: String, _ done: @escaping ([String: Any]) -> Void) {
        if let n = size(u) { done(["s": "done", "got": n, "total": n]); return }
        session.getAllTasks { all in
            if let n = self.size(u) { done(["s": "done", "got": n, "total": n]); return }
            self.lock.lock(); let i = self.items[u]; self.lock.unlock()
            if let i, !i.err.isEmpty { done(["s": "err", "err": i.err]); return }
            if let t = all.first(where: { $0.taskDescription == u && ($0.state == .running || $0.state == .suspended) }) {
                done(["s": "run", "got": max(i?.got ?? 0, t.countOfBytesReceived), "total": max(0, t.countOfBytesExpectedToReceive)])
            } else { done(["s": i == nil ? "none" : "run", "got": i?.got ?? 0, "total": i?.total ?? 0]) }
        }
    }
    func drop(_ u: String, _ done: @escaping () -> Void) {
        session.getAllTasks { all in
            all.filter { $0.taskDescription == u }.forEach { $0.cancel() }
            self.lock.lock(); self.items[u] = nil; self.lock.unlock()
            try? FileManager.default.removeItem(at: self.file(u)); done()
        }
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData: Int64,
                    totalBytesWritten got: Int64, totalBytesExpectedToWrite total: Int64) {
        guard let u = t.taskDescription else { return }
        set(u) { $0.got = got; $0.total = max(0, total) }
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo tmp: URL) {
        guard let u = t.taskDescription else { return }
        let code = (t.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { set(u) { $0.err = "HTTP \(code)" }; return }
        let f = file(u); try? FileManager.default.removeItem(at: f)
        do { try FileManager.default.moveItem(at: tmp, to: f) } catch { set(u) { $0.err = "kunne ikke gemme" } }
    }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        guard let u = t.taskDescription, let e = e as NSError?, e.code != NSURLErrorCancelled else { return }
        let under = (e.userInfo[NSUnderlyingErrorKey] as? NSError)?.code
        let full = e.code == NSURLErrorCannotWriteToFile || e.code == NSFileWriteOutOfSpaceError || under == 28
        set(u) { $0.err = full ? "plads" : "net \(e.code)" }
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) {
        DispatchQueue.main.async { let f = self.finished; self.finished = nil; f?() }
    }
}

// v86: en hentet fil gives til siden bid for bid, så selv meget store afsnit aldrig ligger i hukommelsen
final class FilePipe {
    static func send(_ c: NWConnection, _ f: URL, _ range: String?) {
        guard let h = try? FileHandle(forReadingFrom: f), let end = try? h.seekToEnd() else {
            c.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in c.cancel() }); return }
        var from: UInt64 = 0
        if let r = range?.lowercased(), r.hasPrefix("bytes="), let a = UInt64(r.dropFirst(6).prefix(while: { $0.isNumber })), a < end { from = a }
        try? h.seek(toOffset: from)
        var o = "HTTP/1.1 \(range == nil ? "200 OK" : "206 Partial Content")\r\nContent-Type: application/octet-stream\r\nContent-Length: \(end - from)\r\n"
        if range != nil { o += "Content-Range: bytes \(from)-\(max(end, 1) - 1)/\(end)\r\n" }
        o += "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        func next() {
            guard let d = try? h.read(upToCount: 512 * 1024), !d.isEmpty else {
                try? h.close()
                c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() }); return }
            c.send(content: d, completion: .contentProcessed { e in if e == nil { next() } else { try? h.close(); c.cancel() } })
        }
        c.send(content: Data(o.utf8), completion: .contentProcessed { e in if e == nil { next() } else { try? h.close(); c.cancel() } })
    }
}

// v86: lyd fra internettet direkte videre til afspilleren, bid for bid. Stopper af sig selv, når der spoles eller lukkes.
final class AudioPipe: NSObject, URLSessionDataDelegate {
    private let c: NWConnection, queue: DispatchQueue
    private var task: URLSessionDataTask?, pending = 0, paused = false, started = false, closed = false
    init(_ c: NWConnection, _ queue: DispatchQueue) { self.c = c; self.queue = queue }
    func start(_ r: URLRequest) {
        let q = OperationQueue(); q.maxConcurrentOperationCount = 1; q.underlyingQueue = queue
        let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: q)   // holder selv fast i dette objekt, til den er færdig
        task = s.dataTask(with: r); task?.resume(); s.finishTasksAndInvalidate()
        watch()
    }
    private func watch() {   // afspilleren lukker forbindelsen, når den vil et andet sted hen
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] _, _, done, err in
            guard let self, !self.closed else { return }
            if done || err != nil { self.stop() } else { self.watch() }
        }
    }
    private func stop() { guard !closed else { return }; closed = true; task?.cancel(); c.cancel() }
    private func push(_ d: Data) {
        pending += d.count
        c.send(content: d, completion: .contentProcessed { [weak self] err in
            guard let self, !self.closed else { return }
            if err != nil { self.stop(); return }
            self.pending -= d.count
            if self.paused && self.pending < 512 * 1024 { self.paused = false; self.task?.resume() }
        })
        if !paused && pending > 2 * 1024 * 1024 { paused = true; task?.suspend() }   // hent ikke mere, end afspilleren kan nå
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        var n = newRequest; if let u = n.url { n.url = LocalServer.secure(u) }
        if let range = task.originalRequest?.value(forHTTPHeaderField: "Range") { n.setValue(range, forHTTPHeaderField: "Range") }
        completionHandler(n)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive resp: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard !closed, let h = resp as? HTTPURLResponse else { completionHandler(.cancel); return }
        var type = (h.value(forHTTPHeaderField: "Content-Type") ?? "").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        if !type.lowercased().hasPrefix("audio/") && !type.lowercased().hasPrefix("video/") {
            type = ["m4a", "mp4", "aac"].contains(h.url?.pathExtension.lowercased() ?? "") ? "audio/mp4" : "audio/mpeg"
        }
        let line = h.statusCode == 200 ? "200 OK" : h.statusCode == 206 ? "206 Partial Content" : "\(h.statusCode) Fejl"
        var o = "HTTP/1.1 \(line)\r\nContent-Type: \(type)\r\n"
        if h.expectedContentLength >= 0 { o += "Content-Length: \(h.expectedContentLength)\r\n" }
        if let cr = h.value(forHTTPHeaderField: "Content-Range") { o += "Content-Range: \(cr)\r\n" }
        o += "Accept-Ranges: bytes\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        started = true; push(Data(o.utf8)); completionHandler(.allow)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { if !closed { push(data) } }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !closed else { return }
        closed = true
        let last = started ? nil : Data("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        let c = self.c
        c.send(content: last, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }
}

// Finder det nyeste afsnit i et podcast-feed (efter dato, ligesom siden gør)
final class Newest: NSObject, XMLParserDelegate {
    struct Ep { var guid = "", title = "", url = "", date = Date.distantPast }
    private var cur: Ep?, text = "", best: Ep?
    private static let df: [DateFormatter] = ["EEE, dd MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss Z",
                                              "EEE, dd MMM yyyy HH:mm Z", "EEE, dd MMM yyyy HH:mm:ss zzz"].map {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = $0; return f }
    static func find(_ d: Data) -> Ep? {
        let n = Newest(), p = XMLParser(data: d); p.delegate = n; p.parse()
        guard var e = n.best else { return nil }
        if e.guid.isEmpty { e.guid = e.url }
        return e
    }
    func parser(_ p: XMLParser, didStartElement el: String, namespaceURI: String?, qualifiedName: String?,
                attributes a: [String: String] = [:]) {
        text = ""
        if el == "item" { cur = Ep() }
        if el == "enclosure", let u = a["url"] { cur?.url = u }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ p: XMLParser, foundCDATA d: Data) { text += String(decoding: d, as: UTF8.self) }
    func parser(_ p: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch el {
        case "guid": cur?.guid = t
        case "title": cur?.title = t
        case "pubDate": if let d = Newest.df.lazy.compactMap({ $0.date(from: t) }).first { cur?.date = d }
        case "item":
            if let c = cur, !c.url.isEmpty, best == nil || c.date > best!.date { best = c }
            cur = nil
        default: break
        }
    }
}

// Lille server på localhost, så siden har en fast adresse (sange, playlister og
// indstillinger bliver gemt på telefonen ligesom i web-versionen)
final class LocalServer {
    static let port: UInt16 = 51707
    private var listener: NWListener?
    private var ready = false
    private let root: URL
    private let queue = DispatchQueue(label: "musik.server")
    var onReady: (() -> Void)?

    init(root: URL) { self.root = root.standardizedFileURL }

    func start() {
        queue.async { self.startOnQueue() }
    }
    private func startOnQueue() {
        if listener != nil && ready { return }
        listener?.cancel()
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback       // kun telefonen selv kan nå serveren
        p.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: LocalServer.port),
              let l = try? NWListener(using: p, on: port) else { return }
        l.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready:
                self.ready = true
                let cb = self.onReady; self.onReady = nil
                if let cb { DispatchQueue.main.async(execute: cb) }
            case .failed, .cancelled:
                self.ready = false
                if self.listener === l {
                    self.listener = nil
                    self.queue.asyncAfter(deadline: .now() + 0.3) { self.startOnQueue() }
                }
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.handle(c) }
        listener = l
        l.start(queue: queue)
    }

    private func handle(_ c: NWConnection) {
        c.start(queue: queue)
        receive(c, Data())
    }
    private func receive(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            guard let self else { c.cancel(); return }
            var b = buf
            if let data { b.append(data) }
            if let r = b.range(of: Data("\r\n\r\n".utf8)) {
                self.respond(c, String(decoding: b[..<r.lowerBound], as: UTF8.self))
            } else if done || err != nil || b.count > 65536 {
                c.cancel()
            } else {
                self.receive(c, b)
            }
        }
    }
    private func respond(_ c: NWConnection, _ head: String) {
        let first = head.components(separatedBy: "\r\n").first ?? ""
        let parts = first.split(separator: " ")
        let method = parts.first.map(String.init) ?? ""
        var path = parts.count > 1 ? String(parts[1]) : "/"
        if path.hasPrefix("/p/") { proxy(c, path, head); return }
        if let q = path.firstIndex(where: { $0 == "?" || $0 == "#" }) { path = String(path[..<q]) }
        path = path.removingPercentEncoding ?? path
        if path.hasSuffix("/") { path += "index.html" }
        let file = root.appendingPathComponent(String(path.drop(while: { $0 == "/" }))).standardizedFileURL
        var status = "404 Not Found", type = "text/plain; charset=utf-8", body = Data("Ikke fundet".utf8)
        // kun appens egne filer – aldrig noget uden for mappen
        if method == "GET" || method == "HEAD", file.path.hasPrefix(root.path + "/"),
           let d = try? Data(contentsOf: file) {
            status = "200 OK"; type = LocalServer.mime(file.pathExtension); body = d
        }
        let h = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n" +
                "Cache-Control: no-cache\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        var out = Data(h.utf8)
        if method != "HEAD" { out.append(body) }
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }
    // v83: nogle podcast-lister bruger gamle http-adresser; iPhone tillader kun krypteret forbindelse, så brug https
    static func secure(_ u: URL) -> URL {
        guard u.scheme?.lowercased() == "http", var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return u }
        c.scheme = "https"; if c.port == 80 { c.port = nil }
        return c.url ?? u
    }
    // v81: podcasts – feeds, søgning, billeder og lyd hentes her (siden må kun tale med sin egen adresse).
    // Listen over podcasts ligger kun på telefonen. Kun podcast-billeder gemmes (på telefonen); intet logges.
    // v86: billeder gøres små (600 px) og gemmes, så de vises med det samme og ikke fylder skærmens arbejde op
    private static let coverDir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("covers")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private static func coverFile(_ u: URL, _ w: Int) -> URL {
        let h = SHA256.hash(data: Data("\(w)|\(u.absoluteString)".utf8)).map { String(format: "%02x", $0) }.joined()
        return coverDir.appendingPathComponent(h + ".jpg")
    }
    private static func shrink(_ d: Data, _ w: Int) -> Data? {
        guard let src = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: w] as CFDictionary) else { return nil }
        return UIImage(cgImage: img).jpegData(compressionQuality: 0.85)
    }
    private func proxy(_ c: NWConnection, _ full: String, _ head: String) {
        let comps = URLComponents(string: "http://localhost" + full)
        let kind = comps?.path.replacingOccurrences(of: "/p/", with: "") ?? ""
        let u = comps?.queryItems?.first(where: { $0.name == "u" })?.value ?? ""
        if kind == "hent" {   // start/følg/slet en hentning. Kræver en header, som kun appens egen side kan sende
            let lines = head.components(separatedBy: "\r\n")
            func hd(_ n: String) -> String? { lines.first(where: { $0.lowercased().hasPrefix(n + ":") }).map { String($0.dropFirst(n.count + 1)).trimmingCharacters(in: .whitespaces) } }
            guard hd("x-musik") == "1", let t = URL(string: u), let sch = t.scheme?.lowercased(), sch == "https" || sch == "http" else {
                send(c, "403 Forbidden", "text/plain", Data()); return }
            let b = BgLoader.shared, json = { (d: [String: Any]) in
                self.send(c, "200 OK", "application/json", (try? JSONSerialization.data(withJSONObject: d)) ?? Data("{}".utf8)) }
            switch comps?.queryItems?.first(where: { $0.name == "a" })?.value ?? "" {
            case "start": b.start(u, Self.secure(t)) { b.status(u, json) }
            case "drop": b.drop(u) { json(["s": "none"]) }
            case "fil": FilePipe.send(c, b.file(u), hd("range"))
            default: b.status(u, json)
            }
            return
        }
        var target: URL?
        if kind == "search" {
            var q = URLComponents(string: "https://itunes.apple.com/search")!
            q.queryItems = [URLQueryItem(name: "media", value: "podcast"), URLQueryItem(name: "limit", value: "25"),
                            URLQueryItem(name: "term", value: String(u.prefix(100)))]
            target = q.url
        } else if ["feed", "img", "audio"].contains(kind), let t = URL(string: u),
                  let sch = t.scheme?.lowercased(), sch == "https" || sch == "http" {
            target = Self.secure(t)
        }
        guard let url = target else { send(c, "400 Bad Request", "text/plain", Data("Ugyldig".utf8)); return }
        let width = min(1200, max(60, Int(comps?.queryItems?.first(where: { $0.name == "w" })?.value ?? "") ?? 600))
        let keep = "max-age=604800", file = kind == "img" ? Self.coverFile(url, width) : nil
        if let file, let d = try? Data(contentsOf: file) { send(c, "200 OK", "image/jpeg", d, cache: keep); return }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: kind == "audio" ? 120 : 30)
        r.setValue("MinMusik/1.0 (podcast-afspiller)", forHTTPHeaderField: "User-Agent")
        if kind == "audio", let range = head.components(separatedBy: "\r\n")
            .first(where: { $0.lowercased().hasPrefix("range:") })?.dropFirst(6).trimmingCharacters(in: .whitespaces) {
            r.setValue(range, forHTTPHeaderField: "Range")
        }
        if kind == "audio" {   // v86: lyden sendes videre, mens den hentes (før skulle hele filen hentes først, så man ikke kunne spole)
            r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            AudioPipe(c, queue).start(r); return
        }
        URLSession.shared.dataTask(with: r) { [weak self] data, resp, _ in
            guard let self else { c.cancel(); return }
            guard let h = resp as? HTTPURLResponse, let data else {
                self.send(c, "502 Bad Gateway", "text/plain", Data("Kunne ikke hentes".utf8)); return }
            var type = h.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            if kind == "feed" { type = "text/xml; charset=utf-8" }
            if kind == "search" { type = "application/json" }
            if let file, h.statusCode == 200, let small = Self.shrink(data, width) {   // også når serveren kalder billedet noget forkert
                try? small.write(to: file, options: .atomic)
                self.send(c, "200 OK", "image/jpeg", small, cache: keep); return
            }
            if kind == "img" && !type.lowercased().hasPrefix("image/") {
                self.send(c, "415 Unsupported Media Type", "text/plain", Data()); return }
            var extra = ""
            if let cr = h.value(forHTTPHeaderField: "Content-Range") { extra += "Content-Range: \(cr)\r\n" }
            let reason = h.statusCode == 206 ? "206 Partial Content" : h.statusCode == 200 ? "200 OK" : "\(h.statusCode) Fejl"
            self.send(c, reason, type, data, extra)
        }.resume()
    }
    private func send(_ c: NWConnection, _ status: String, _ type: String, _ body: Data, _ extra: String = "",
                      cache: String = "no-store") {
        let h = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n\(extra)" +
                "Cache-Control: \(cache)\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        var out = Data(h.utf8); out.append(body)
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }
    static func mime(_ e: String) -> String {
        switch e.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js": return "text/javascript; charset=utf-8"
        case "json": return "application/json"
        case "webmanifest": return "application/manifest+json"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "css": return "text/css; charset=utf-8"
        default: return "application/octet-stream"
        }
    }
}

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate,
                               WKScriptMessageHandler, WKDownloadDelegate {
    private var web: WKWebView!
    private let server = LocalServer(root: Bundle.main.resourceURL!.appendingPathComponent("web"))
    private var downloadURL: URL?
    private let bg = UIColor(red: 5/255, green: 5/255, blue: 7/255, alpha: 1)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []   // Play fra låseskærm/bil virker
        cfg.websiteDataStore = .default()
        let uc = WKUserContentController()
        uc.addUserScript(WKUserScript(source: "window.MinMusikApp = true;",
                                      injectionTime: .atDocumentStart, forMainFrameOnly: true))
        uc.add(self, name: "app")
        cfg.userContentController = uc
        web = WKWebView(frame: view.bounds, configuration: cfg)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isOpaque = false
        web.backgroundColor = bg
        web.scrollView.backgroundColor = bg
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self
        web.uiDelegate = self
        view.addSubview(web)
        server.onReady = { [weak self] in self?.load() }
        server.start()
        NotificationCenter.default.addObserver(self, selector: #selector(foreground),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }
    private func load() {
        web.load(URLRequest(url: URL(string: "http://localhost:\(LocalServer.port)/")!))
    }
    @objc private func foreground() { server.start() }
    #if targetEnvironment(simulator)
    // Kun i prøven på en simuleret iPhone (findes ikke i den rigtige app): kør et lille testprogram og skriv svaret
    func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) {
        guard let f = ProcessInfo.processInfo.environment["MUSIK_TEST"], let js = try? String(contentsOfFile: f, encoding: .utf8) else { return }
        w.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { r in
            var t = ""
            switch r { case .success(let v): t = "\(v)"; case .failure(let e): t = "FEJL \(e)" }
            try? t.write(toFile: f + ".svar", atomically: true, encoding: .utf8)
        }
    }
    #endif
    // Efter et opkald (eller Siri, alarm osv.) spiller musikken videre af sig selv, når iPhone siger, den må
    @objc private func interrupted(_ n: Notification) {
        guard let i = n.userInfo, (i[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue,
              let o = i[AVAudioSessionInterruptionOptionKey] as? UInt,
              AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        web.evaluateJavaScript("typeof audio !== 'undefined' && audio.src && audio.play().catch(() => {})", completionHandler: nil)
    }

    // Beskeder fra siden: skift app-ikon, eller hvilke podcasts der skal holdes øje med
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if d["t"] as? String == "pods", let shows = d["shows"] as? [[String: Any]] { PodWatch.update(shows); return }
        guard d["t"] as? String == "icon", UIApplication.shared.supportsAlternateIcons else { return }
        let n = d["n"] as? String ?? ""
        UIApplication.shared.setAlternateIconName(n.isEmpty ? nil : "Ikon\(n)") { _ in }
    }

    // Links ud af appen åbnes i Safari. Backup-filer gemmes via Del-menuen.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if a.shouldPerformDownload { decisionHandler(.download); return }
        if let u = a.request.url, let s = u.scheme?.lowercased(),
           ["http", "https", "mailto", "tel"].contains(s), u.host != "localhost" {
            UIApplication.shared.open(u)
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(r.canShowMIMEType ? .allow : .download)
    }
    func webView(_ w: WKWebView, navigationAction: WKNavigationAction, didBecome d: WKDownload) { d.delegate = self }
    func webView(_ w: WKWebView, navigationResponse: WKNavigationResponse, didBecome d: WKDownload) { d.delegate = self }
    func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename name: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        downloadURL = url
        completionHandler(url)
    }
    func downloadDidFinish(_ d: WKDownload) {
        guard let url = downloadURL else { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = view
        present(vc, animated: true)
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url, u.host != "localhost" { UIApplication.shared.open(u) }
        return nil
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { load() }
}
