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
import WidgetKit
import SwiftUI

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Musik spiller videre med skærmen låst og i baggrunden
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        PodWatch.register()
        _ = BgLoader.shared
        _ = FeedAlarm.shared
        Knap.run = { await WebViewController.shared.remote($0) }   // v94: tryk på en widget
        return true
    }
    // iPhone vækker appen kort, når en hentning er færdig, mens telefonen var låst
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        if identifier == FeedAlarm.id { FeedAlarm.shared.finished = completionHandler } else { BgLoader.shared.finished = completionHandler }
    }
}

// MARK: - Vågen på pause
// v94: siden holder selv afspilleren vågen på pause (holdOn i index.html), i den samme lydkanal som musikken.
// v93 brugte en lydkanal mere herfra. Den fik låseskærmen til at blive tom og Play til at starte uden lyd, så rør ikke lyden her.
final class Awake {
    static let shared = Awake()
    private(set) var systemPaused = false   // sat på pause af iPhone (opkald, en anden app), ikke af dig
    private var task = UIBackgroundTaskIdentifier.invalid
    func page(playing p: Bool, user: Bool, ready: Bool) { if p { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.remember() } }
        systemPaused = !p && !user && ready
        if systemPaused { waitForTalk() } else { talkWatch?.invalidate(); talked = nil }
    }
    // v97: musikken spillede, og en samtale tog lyden (høretelefonerne skiftede til samtale-lyd). Når de skifter tilbage, spiller musikken videre.
    // Sover appen inden da, sker det, når du åbner den, men kun inden for 15 minutter og på de samme høretelefoner
    var resume: () -> Void = {}
    private var talkWatch: Timer?, talked: Date?
    private func waitForTalk() {
        wake(); talkWatch?.invalidate(); var calm = 0
        talkWatch = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            guard let self, self.systemPaused else { return t.invalidate() }
            if self.talking { if self.talked == nil { Awake.log("samtale tog lyden") }; self.talked = Date(); calm = 0; return }
            guard self.talked != nil else { return }
            calm += 1; if calm >= 2 { t.invalidate(); self.goOn("samtale slut") }
        }
    }
    func opened() { if systemPaused, let t = talked, Date().timeIntervalSince(t) < 900, !talking { goOn("åbnet efter samtale") } }
    private func goOn(_ why: String) {
        guard systemPaused, now == out, out != .builtInSpeaker else { return }
        talkWatch?.invalidate(); talked = nil; Awake.log(why + ": spiller videre"); resume()
    }
    // En widget vækker appen: bed iPhone om et øjeblik mere, til musikken spiller
    func wake() {
        guard task == .invalid else { return }
        task = UIApplication.shared.beginBackgroundTask { [weak self] in self?.rest() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.rest() }
    }
    private func rest() { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
    // v95: iPhone stoppede lyden. Var det, fordi høretelefonerne blev lagt væk? (Kun kigget på, lyden røres ikke)
    private var out = AVAudioSession.Port.builtInSpeaker
    private var now: AVAudioSession.Port { AVAudioSession.sharedInstance().currentRoute.outputs.first?.portType ?? .builtInSpeaker }
    func remember() { out = now }
    // v96: taler du i telefon eller med en anden app, skifter høretelefonerne til samtale-lyd (HFP). Så skal siden slippe lyden
    private var watch: Timer?
    private var talking: Bool { [.bluetoothHFP, .builtInReceiver].contains(now) }
    func holds(_ taken: @escaping () -> Void) {
        watch?.invalidate()
        if talking { Awake.log("samtale i gang: " + now.rawValue); taken(); return }
        Awake.log("lyd ud: \(now.rawValue)\(AVAudioSession.sharedInstance().isOtherAudioPlaying ? ", andet spiller" : "")")
        // En anden app begynder at spille: også slip. Kun et skift fra stille til lyd tæller, for iPhone regner nogle gange musikkens egen lyd med (fejlen i v93)
        var quiet = false, heard = 0
        watch = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            if self.talking { t.invalidate(); Awake.log("samtale begyndt: " + self.now.rawValue); taken(); return }
            if AVAudioSession.sharedInstance().isOtherAudioPlaying { heard += quiet ? 1 : 0 } else { quiet = true; heard = 0 }
            if heard >= 2 { t.invalidate(); Awake.log("en anden app begyndte at spille"); taken() }
        }
        watch?.tolerance = 1
    }
    func holdsNoMore() { watch?.invalidate(); watch = nil }
    func lost(_ away: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
            let n = now, s = AVAudioSession.sharedInstance().isOtherAudioPlaying
            Awake.log("lyd ud: \(out.rawValue) → \(n.rawValue)\(s ? ", en anden app spiller" : "")")
            if out != .builtInSpeaker, n == .builtInSpeaker, !s { systemPaused = false; away() }
        }
    }
    // De sidste 60 hændelser, kun til fejlrapporten
    static func log(_ x: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        var l = UserDefaults.standard.stringArray(forKey: "vaagLog") ?? []
        l.append(f.string(from: Date()) + " " + x.prefix(80)); UserDefaults.standard.set(Array(l.suffix(60)), forKey: "vaagLog")
    }
}

// MARK: - Det, som widgets viser
// Siden sender "spiller nu", Dagens mix og podcasts samt coverbillederne. Billederne gøres små her uden grafikkortet,
// for det må en app ikke bruge i baggrunden, og en widget må kun fylde lidt.
enum Billeder {
    private static let q = DispatchQueue(label: "widgets")
    private static var tone: [String: [Double]] = Lager.laes().tone   // kun på q
    static private(set) var status = "ikke brugt endnu"
    static func ventet() async { await withCheckedContinuation { c in q.async { c.resume() } } }

    static func modtag(_ d: [String: Any]) {
        guard let x = d["d"] as? [String: Any], let j = try? JSONSerialization.data(withJSONObject: x), var s = try? JSONDecoder().decode(Stand.self, from: j) else { return }
        let img = d["img"] as? [String: Any] ?? [:], kinds = (d["kinds"] as? [String] ?? []).filter { ["nu", "mix", "pod"].contains($0) }
        q.async {
            guard Lager.mappe != nil else { DispatchQueue.main.async { status = "intet fælles lager (blev widgets fjernet ved installationen?)" }; return }
            for (n, v) in img where n.range(of: "^[a-z]{2,4}[0-9]?$", options: .regularExpression) != nil {
                if let l = v as? [String] { mosaik(l.prefix(18).compactMap { Data(base64Encoded: $0) }, n) }
                else if let b = v as? String, !b.isEmpty, let g = Data(base64Encoded: b).flatMap({ lille($0, n == "nu" ? 480 : 220) }) { gem(g, n) }
                else { tone[n] = nil; if let u = Lager.fil(n + ".jpg") { try? FileManager.default.removeItem(at: u) } }
            }
            s.tone = tone; Lager.skriv(s)
            kinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) }
            WidgetCenter.shared.getCurrentConfigurations { r in
                let t: String; switch r { case .success(let l): t = "\(l.count) sat op"; case .failure(let e): t = "fejl \((e as NSError).code)" }
                DispatchQueue.main.async { status = t }
            }
        }
    }
    private static func lille(_ d: Data, _ px: Int) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: px] as CFDictionary)
    }
    private static func flade(_ b: Int, _ h: Int) -> CGContext? { CGContext(data: nil, width: b, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) }
    private static func gem(_ g: CGImage, _ n: String) {
        guard let c = flade(g.width, g.height), let u = Lager.fil(n + ".jpg") else { return }
        c.draw(g, in: CGRect(x: 0, y: 0, width: g.width, height: g.height))
        guard let f = c.makeImage(), let j = UIImage(cgImage: f).jpegData(compressionQuality: 0.85) else { return }
        try? j.write(to: u, options: .atomic)
        if let e = flade(1, 1) { e.interpolationQuality = .medium; e.draw(f, in: CGRect(x: 0, y: 0, width: 1, height: 1)); if let p = e.data?.assumingMemoryBound(to: UInt8.self) { tone[n] = (0..<3).map { Double(p[$0]) / 255 } } }
    }
    private static func mosaik(_ l: [Data], _ n: String) {
        let k = 160, i = l.compactMap { lille($0, k * 2) }; guard !i.isEmpty, let c = flade(k * 6, k * 3) else { return }
        for t in 0..<18 {
            let g = i[t % i.count], felt = CGRect(x: t % 6 * k, y: (2 - t / 6) * k, width: k, height: k), z = max(Double(k) / Double(g.width), Double(k) / Double(g.height))
            let b = Double(g.width) * z, h = Double(g.height) * z
            c.saveGState(); c.clip(to: felt); c.draw(g, in: CGRect(x: felt.midX - b / 2, y: felt.midY - h / 2, width: b, height: h)); c.restoreGState()
        }
        if let m = c.makeImage() { gem(m, n) }
    }
}

#if targetEnvironment(simulator)
// Kun i prøven på en simuleret iPhone: alle widgets i rigtig størrelse på ét billede
@available(iOS 17.0, *)
struct Proeve: View {
    let e = Tid(date: Date(), s: Lager.laes())
    func f<V: View>(_ b: CGFloat, _ h: CGFloat, _ t: String?, _ v: V) -> some View { v.frame(width: b, height: h).background { Vis.bund(t.flatMap { e.s.tone[$0] }) }.clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)) }
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) { f(140, 140, "nu", NuView(e: e, small: true)); f(140, 140, "mix", MixView(e: e, small: true)) }
            f(338, 158, e.s.now?.pic, NuView(e: e, small: false)); f(338, 100, "mix", MixView(e: e))
            f(338, 300, e.s.cont?.pic, PodView(e: e))
            HStack(spacing: 10) { LaasMix().frame(width: 62, height: 62).clipShape(Circle()); LaasNye(e: e).frame(width: 62, height: 62).clipShape(Circle()); LaasPod(e: e).frame(width: 160, height: 62) }
        }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(red: 0.16, green: 0.2, blue: 0.34))
    }
}
#endif

// v85: vinduet oprettes her. Apps bygget med iOS 27 lukkes af iPhone ved start, hvis de ikke bruger "scener"
// (se også UIApplicationSceneManifest i project.yml).
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.backgroundColor = .black
        #if targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        if #available(iOS 17.0, *), env["MUSIK_WIDGETS"] != nil { w.rootViewController = UIHostingController(rootView: Proeve()); w.makeKeyAndVisible(); window = w; return }
        if let k = env["MUSIK_KNAP"] {   // som når iPhone starter appen i baggrunden på grund af et tryk på en widget: intet vindue
            Task { await Knap.run?(k); let n = Lager.laes().now; try? "\(k): \(n?.name ?? "INTET") spiller=\(n?.playing ?? false) log=\(UserDefaults.standard.stringArray(forKey: "vaagLog") ?? [])".write(toFile: "/tmp/knap.svar", atomically: true, encoding: .utf8) }
            return
        }
        #endif
        w.rootViewController = WebViewController.shared
        w.makeKeyAndVisible()
        window = w
        if let u = options.urlContexts.first?.url { WebViewController.shared.open(u) }
    }
    // Tryk på selve widgetten åbner appen det rigtige sted. Adressen er ikke registreret, så andre apps kan ikke bruge den
    func scene(_ scene: UIScene, openURLContexts c: Set<UIOpenURLContext>) { if let u = c.first?.url { WebViewController.shared.open(u) } }
    func sceneDidEnterBackground(_ scene: UIScene) { PodWatch.schedule() }
}

// Nye podcast-afsnit: iPhone vækker appen i baggrunden en gang imellem (iPhone bestemmer hvornår),
// og så tjekker den feeds for de podcasts, du abonnerer på. Er der et nyt afsnit, kommer en
// notifikation. Alt sker på telefonen: ingen server, ingen nøgler, intet sendes ud ud over at hente feedet.
// v89: iPhone vækker kun appen, når den selv vil. Derfor er der nu fire veje ind (den, der kommer først, tjekker):
// "kort" = iPhones korte opdatering, "nat" = når telefonen lader, "hentning" = en lille hentning iPhone selv laver, "afspiller" = mens der lyttes.
enum PodWatch {
    // SideStore giver appen et nyt navn og retter navnene i Info.plist, så de skal læses derfra. Faste navne blev afvist (3) til og med v94
    private static let names: (day: String, night: String) = {
        let a = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        var d = "dk.drisko20.minmusik.podcasts", n = d + ".nat"
        for x in a { if x.hasSuffix(".nat") { n = x } else { d = x } }
        return (d, n)
    }()
    static var id: String { names.day }
    static var nightId: String { names.night }
    private static var registered = Set<String>()
    private static let key = "podWatch", logKey = "podLog", timeKey = "podTime"   // [[url, titel, nyeste guid]]
    private static let lock = NSLock()
    private static var busy = false
    private static var timer: DispatchSourceTimer?
    static var list: [[String]] { (UserDefaults.standard.array(forKey: key) as? [[String]] ?? []).filter { $0.count == 3 } }

    static func register() {
        for (i, name) in [(id, "kort"), (nightId, "nat")] {
            #if targetEnvironment(simulator)
            print("BG: \(name) \(i) kendt=\(registered.contains(i))"); fflush(stdout)
            #endif
            guard registered.insert(i).inserted else { continue }   // samme navn to gange lukker appen
            BGTaskScheduler.shared.register(forTaskWithIdentifier: i, using: nil) { t in
                schedule()
                let task = Task { await check(name); t.setTaskCompleted(success: true) }
                t.expirationHandler = { task.cancel() }
            }
        }
        // Kører kun, når appen er vågen i forvejen, dvs. mens der spilles lyd med låst skærm
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + 1800, repeating: 1800, leeway: .seconds(60))
        t.setEventHandler { Task { await check("afspiller") } }
        t.resume(); timer = t
    }
    static func schedule() {
        guard !list.isEmpty else { return }
        let r = BGAppRefreshTaskRequest(identifier: id)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        do { try BGTaskScheduler.shared.submit(r) } catch { note("kort afvist (\((error as NSError).code))") }
        let n = BGProcessingTaskRequest(identifier: nightId)
        n.requiresNetworkConnectivity = true; n.requiresExternalPower = true
        n.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        do { try BGTaskScheduler.shared.submit(n) } catch { note("nat afvist (\((error as NSError).code))") }
        FeedAlarm.shared.set()
    }
    // De seneste 12 gange appen blev vækket. Ligger kun på telefonen og vises i fejlrapporten
    static func note(_ t: String) {
        lock.lock(); defer { lock.unlock() }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "dd/MM HH:mm"
        var l = UserDefaults.standard.stringArray(forKey: logKey) ?? []
        if let last = l.last, last.hasSuffix(t), t.contains("afvist") { return }
        l.append(f.string(from: Date()) + " " + t)
        UserDefaults.standard.set(Array(l.suffix(12)), forKey: logKey)
    }
    static func report(_ done: @escaping ([String: Any]) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { n in
            DispatchQueue.main.async {
                let b = UIApplication.shared.backgroundRefreshStatus
                done(["log": UserDefaults.standard.stringArray(forKey: logKey) ?? [], "vaag": UserDefaults.standard.stringArray(forKey: "vaagLog") ?? [], "widgets": Billeder.status, "podcasts": list.count,
                      "besked": n.authorizationStatus == .authorized, "baggrund": b == .available,
                      "spare": ProcessInfo.processInfo.isLowPowerModeEnabled])
            }
        }
    }
    // Siden fortæller, hvilke podcasts du følger, og hvilket afsnit der er det nyeste, du har set
    static func update(_ shows: [[String: Any]]) {
        let new = shows.compactMap { d -> [String]? in
            guard let u = d["url"] as? String, u.hasPrefix("http") else { return nil }
            return [u, d["title"] as? String ?? "", d["last"] as? String ?? ""]
        }
        lock.lock(); UserDefaults.standard.set(new, forKey: key); lock.unlock()
        if !new.isEmpty {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            schedule()
        }
    }
    static func check(_ why: String) async {
        lock.lock()
        let last = UserDefaults.standard.double(forKey: timeKey), now = Date().timeIntervalSince1970
        if busy || (now - last < 600 && now >= last) { lock.unlock(); return }   // højst hvert 10. minut
        busy = true; lock.unlock()
        defer { lock.lock(); busy = false; lock.unlock() }
        let shows = list; guard !shows.isEmpty else { return }
        var ok = 0, found = 0
        // v83: 6 ad gangen – iPhone giver kun ca. 30 sek. i baggrunden, og listen kan være lang
        await withTaskGroup(of: (Int, Answer).self) { g in
            let tag = tags()   // kun når vi allerede ved, hvad der er nyest
            var todo = shows.enumerated().map { ($0.offset, $0.element[0], $0.element[2].isEmpty ? nil : tag[$0.element[0]]) }[...]
            for _ in 0..<6 { if let (i, u, t) = todo.popFirst() { g.addTask { (i, await newest(u, t)) } } }
            for await (i, answer) in g {
                if !Task.isCancelled, let (n, u, t) = todo.popFirst() { g.addTask { (n, await newest(u, t)) } }
                if case .same = answer { ok += 1 }
                guard case .ep(let ep, let t) = answer else { continue }
                ok += 1; keepTag(shows[i][0], t)
                let was = shows[i][2]
                guard ep.guid != was, seen(shows[i][0], was, ep.guid), !was.isEmpty else { continue }   // første gang: husk bare, hvad der er nyest
                found += 1
                let c = UNMutableNotificationContent()
                c.title = shows[i][1].isEmpty ? "Nyt podcast-afsnit" : shows[i][1]
                c.body = ep.title.isEmpty ? "Nyt afsnit" : ep.title
                c.sound = .default
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "ep-" + ep.guid, content: c, trigger: nil))
            }
        }
        if ok > 0 { UserDefaults.standard.set(now, forKey: timeKey) }
        note("\(why): \(ok) af \(shows.count) tjekket, \(found) nye")
    }
    // Skriv kun, hvis siden ikke selv har ændret listen imens
    private static func seen(_ u: String, _ was: String, _ guid: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var l = list
        guard let i = l.firstIndex(where: { $0[0] == u && $0[2] == was }) else { return false }
        l[i][2] = guid; UserDefaults.standard.set(l, forKey: key); return true
    }
    // Er listen ikke ændret siden sidst (304), hentes den ikke igen: det sparer mobildata og strøm
    private enum Answer { case none, same, ep(Newest.Ep, [String: String]) }
    private static let tagKey = "podTag"
    private static func tags() -> [String: [String: String]] {
        lock.lock(); defer { lock.unlock() }
        return UserDefaults.standard.dictionary(forKey: tagKey) as? [String: [String: String]] ?? [:]
    }
    private static func keepTag(_ u: String, _ t: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        let mine = Set(list.map { $0[0] })
        var d = (UserDefaults.standard.dictionary(forKey: tagKey) as? [String: [String: String]] ?? [:]).filter { mine.contains($0.key) }
        d[u] = t; UserDefaults.standard.set(d, forKey: tagKey)
    }
    // Den korteste liste bruges som vækkeur
    static var smallest: String? {
        let t = tags(); return list.map { $0[0] }.min { (Int(t[$0]?["size"] ?? "") ?? .max) < (Int(t[$1]?["size"] ?? "") ?? .max) }
    }
    private static func newest(_ u: String, _ tag: [String: String]?) async -> Answer {
        guard let url = URL(string: u) else { return .none }
        var rq = URLRequest(url: LocalServer.secure(url), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        rq.setValue("MinMusik/1.0 (podcast-afspiller)", forHTTPHeaderField: "User-Agent")
        if let e = tag?["etag"] { rq.setValue(e, forHTTPHeaderField: "If-None-Match") }
        if let m = tag?["mod"] { rq.setValue(m, forHTTPHeaderField: "If-Modified-Since") }
        guard let (data, resp) = try? await URLSession.shared.data(for: rq), let h = resp as? HTTPURLResponse else { return .none }
        if h.statusCode == 304 { return .same }
        guard h.statusCode == 200, let ep = Newest.find(data), !ep.guid.isEmpty else { return .none }
        var t = ["size": String(data.count)]
        t["etag"] = h.value(forHTTPHeaderField: "ETag"); t["mod"] = h.value(forHTTPHeaderField: "Last-Modified")
        return .ep(ep, t)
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

// v89: en lille hentning, som iPhone selv laver tidligst om 45 min., også når appen sover. Når den er færdig, vækkes appen og tjekker alle lister
final class FeedAlarm: NSObject, URLSessionDownloadDelegate {
    static let id = "dk.drisko20.minmusik.tjek", shared = FeedAlarm()
    var finished: (() -> Void)?
    static var delay: TimeInterval = 45 * 60
    private var session: URLSession!
    private var work: Task<Void, Never>?
    override init() {
        super.init()
        let c = URLSessionConfiguration.background(withIdentifier: Self.id)
        c.sessionSendsLaunchEvents = true; c.isDiscretionary = false; c.timeoutIntervalForResource = 6 * 3600
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }
    func set() {
        session.getAllTasks { all in
            guard !all.contains(where: { $0.state == .running || $0.state == .suspended }), let u = PodWatch.smallest.flatMap({ URL(string: $0) }) else { return }
            var r = URLRequest(url: LocalServer.secure(u)); r.setValue("MinMusik/1.0 (podcast-afspiller)", forHTTPHeaderField: "User-Agent")
            let t = self.session.downloadTask(with: r)
            t.earliestBeginDate = Date(timeIntervalSinceNow: Self.delay); t.resume()
        }
    }
    #if targetEnvironment(simulator)
    func fakeSoon() { Self.delay = 2; session.getAllTasks { all in all.isEmpty ? self.set() : all.forEach { $0.cancel() } } }   // annulleret = sættes igen
    #endif
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo tmp: URL) {}
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        work = Task { if e == nil { await PodWatch.check("hentning") }; PodWatch.schedule() }
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) {
        let w = work
        Task { @MainActor in await w?.value; let f = self.finished; self.finished = nil; f?() }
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
    // v89: når telefonen har sovet længe, lukker iPhone forbindelsen, uden at appen får det at vide: serveren så klar ud, men svarede ikke
    // ("Load failed"). Derfor prøves den nu af: svarer den ikke inden for et sekund, startes den forfra. Så siger den til, når den er klar.
    private var checking = false, waiting: [() -> Void] = []
    func ensure(_ done: (() -> Void)? = nil) {
        queue.async {
            if let done { self.waiting.append(done) }
            if self.checking { return }
            self.checking = true
            self.alive { ok in
                self.checking = false
                if ok { self.tellWaiting() } else { self.ready = false; self.startOnQueue() }
            }
        }
    }
    private func tellWaiting() { let w = waiting; waiting = []; w.forEach { DispatchQueue.main.async(execute: $0) } }
    private func alive(_ done: @escaping (Bool) -> Void) {
        guard listener != nil, ready else { done(false); return }
        let c = NWConnection(host: "localhost", port: NWEndpoint.Port(rawValue: Self.port)!, using: .tcp)
        var over = false
        let end = { (ok: Bool) in if over { return }; over = true; c.cancel(); done(ok) }
        c.stateUpdateHandler = { s in
            switch s {
            case .ready:
                c.send(content: Data("HEAD /manifest.webmanifest HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                c.receive(minimumIncompleteLength: 1, maximumLength: 64) { d, _, _, _ in end((d?.count ?? 0) > 0) }
            case .failed, .waiting: end(false)
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 1) { end(false) }
    }
    #if targetEnvironment(simulator)
    // Kun i prøven: lav præcis den fejl, som en nat i dvale giver (lukket, men appen tror, den kører)
    func fakeSleep() { queue.async { self.listener?.stateUpdateHandler = nil; self.listener?.cancel(); self.ready = true } }
    #endif
    private func startOnQueue() {
        if listener != nil && ready { return }
        listener?.stateUpdateHandler = nil   // den gamle må ikke forstyrre den nye
        listener?.cancel(); listener = nil
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback       // kun telefonen selv kan nå serveren
        p.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: LocalServer.port),
              let l = try? NWListener(using: p, on: port) else { queue.asyncAfter(deadline: .now() + 0.3) { self.startOnQueue() }; return }
        l.stateUpdateHandler = { [weak self, weak l] s in
            guard let self, let l, self.listener === l else { return }
            switch s {
            case .ready:
                self.ready = true
                let cb = self.onReady; self.onReady = nil
                if let cb { DispatchQueue.main.async(execute: cb) }
                self.tellWaiting()
            case .failed, .cancelled:
                self.ready = false
                self.listener = nil
                self.queue.asyncAfter(deadline: .now() + 0.3) { self.startOnQueue() }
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
            case "log": PodWatch.report(json)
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
        if url.host == "www.youtube.com" {   // v90: svar "afvis alle" til YouTubes cookie-spørgsmål, og gem ingen cookies
            r.httpShouldHandleCookies = false; r.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie"); r.setValue("da,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        }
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
    static let shared = WebViewController()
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
        cfg.preferences.isElementFullscreenEnabled = true   // v90: fuld skærm på YouTube-videoer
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
        Awake.shared.resume = { [weak self] in self?.web.evaluateJavaScript("typeof remotePlay === 'function' && audio.paused && audio.getAttribute('src') && remotePlay(); 0", completionHandler: nil) }
        NotificationCenter.default.addObserver(self, selector: #selector(foreground),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(route(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }
    private func load() {
        web.load(URLRequest(url: URL(string: "http://localhost:\(LocalServer.port)/")!))
    }
    @objc private func foreground() { server.ensure(); Awake.shared.opened() }
    // AirPods lagt væk eller Bluetooth slukket: siden må gerne holde sig vågen, så Play virker, når de er på igen
    @objc private func route(_ n: Notification) {
        guard (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        DispatchQueue.main.async { self.away() }
    }
    private func away() { web.evaluateJavaScript("typeof routeLost === 'function' && routeLost(); 0", completionHandler: nil) }
    // MARK: Widgets (v94)
    func open(_ u: URL) {
        guard u.scheme == "dsmusik", let h = u.host, h.range(of: "^[a-z]{2,10}[0-9]?$", options: .regularExpression) != nil else { return }
        Task { await remote("aabn:" + h) }
    }
    // Et tryk på en widget. iPhone kan have startet appen i baggrunden kun for det, så siden hentes først, hvis den ikke er klar
    func remote(_ what: String) async {
        let oppe = isViewLoaded; loadViewIfNeeded()
        if UIApplication.shared.applicationState != .active { Awake.shared.wake() }
        if oppe { server.ensure() }
        var klar = false
        for _ in 0..<75 { klar = await js("return typeof widReady !== 'undefined' && widReady ? 'ja' : 'nej'", [:], 3) == "ja"; if klar { break }; try? await Task.sleep(nanoseconds: 200_000_000) }
        let svar = klar ? await js("return await widgetDo(w)", ["w": what], 12) : "siden blev ikke klar"
        Awake.log("widget \(what): \(svar)")
        await Billeder.ventet()
    }
    private func js(_ kode: String, _ a: [String: Any], _ sek: Double) async -> String {
        await withCheckedContinuation { c in
            var faerdig = false   // kun på hovedtråden
            let slut: (String) -> Void = { if !faerdig { faerdig = true; c.resume(returning: $0) } }
            web.callAsyncJavaScript(kode, arguments: a, in: nil, in: .page) { r in
                switch r { case .success(let v): slut(v as? String ?? "\(v)"); case .failure(let e): slut("fejl \((e as NSError).code)") }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + sek) { slut("intet svar") }
        }
    }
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
        Awake.log("afbrydelse: \(n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 9) \(n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 9)")
        guard let i = n.userInfo, (i[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue,
              let o = i[AVAudioSessionInterruptionOptionKey] as? UInt,
              AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume),
              Awake.shared.systemPaused else { return }   // v93: har du selv sat på pause, bliver den på pause
        try? AVAudioSession.sharedInstance().setActive(true)
        web.evaluateJavaScript("typeof audio !== 'undefined' && audio.src && audio.play().catch(() => {})", completionHandler: nil)
    }

    // Beskeder fra siden: skift app-ikon, eller hvilke podcasts der skal holdes øje med
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, m.frameInfo.securityOrigin.host == "localhost",   // v90: kun appens egen side, aldrig YouTubes afspiller
              let d = m.body as? [String: Any] else { return }
        if d["t"] as? String == "wake" { server.ensure(); return }
        if d["t"] as? String == "lyd" { Awake.shared.page(playing: d["on"] as? Bool ?? false, user: d["user"] as? Bool ?? true, ready: d["ready"] as? Bool ?? false); return }
        if d["t"] as? String == "vejnu" {
            Awake.shared.remember()
            Awake.shared.holds { [weak self] in self?.web.evaluateJavaScript("typeof soundTaken === 'function' && soundTaken('samtale i gang'); 0", completionHandler: nil) }
            return
        }
        if d["t"] as? String == "slip" { Awake.shared.holdsNoMore(); return }
        if d["t"] as? String == "vej" { Awake.shared.lost { [weak self] in self?.away() }; return }
        if d["t"] as? String == "widget" { Billeder.modtag(d); return }
        if d["t"] as? String == "vaag", let x = d["x"] as? String { Awake.log(x); return }
        #if targetEnvironment(simulator)
        if d["t"] as? String == "trin", let f = ProcessInfo.processInfo.environment["MUSIK_TEST"], let x = d["x"] as? String {   // hvert trin med det samme
            let u = URL(fileURLWithPath: f + ".trin"), h = try? FileHandle(forWritingTo: u)
            if let h { h.seekToEndOfFile(); h.write(Data((x + "\n").utf8)); try? h.close() } else { try? Data((x + "\n").utf8).write(to: u) }
            return
        }
        if d["t"] as? String == "fakeSleep" { server.fakeSleep(); return }
        if d["t"] as? String == "fakeAlarm" { UserDefaults.standard.set(0.0, forKey: "podTime"); FeedAlarm.shared.fakeSoon(); return }
        #endif
        if d["t"] as? String == "pods", let shows = d["shows"] as? [[String: Any]] { PodWatch.update(shows); return }
        guard d["t"] as? String == "icon", UIApplication.shared.supportsAlternateIcons else { return }
        let n = d["n"] as? String ?? ""
        UIApplication.shared.setAlternateIconName(n.isEmpty ? nil : "Ikon\(n)") { _ in }
    }

    // Links ud af appen åbnes i Safari. Backup-filer gemmes via Del-menuen.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // v90: YouTubes afspiller ligger i en ramme inde i siden. Siden selv kan aldrig føres væk fra appen
        if let f = a.targetFrame, !f.isMainFrame {
            let s = a.request.url?.scheme?.lowercased() ?? ""
            decisionHandler(s == "https" || s == "about" || s == "blob" || s == "data" ? .allow : .cancel); return
        }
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
        if let u = a.request.url, u.scheme?.lowercased() == "https" { UIApplication.shared.open(u) }
        return nil
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { server.ensure { [weak self] in self?.load() } }
    // v89: kunne siden ikke hentes, så væk serveren, og prøv igen (før blev skærmen tom)
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let c = (e as NSError).code
        guard c == NSURLErrorCannotConnectToHost || c == NSURLErrorNetworkConnectionLost || c == NSURLErrorTimedOut || c == NSURLErrorCannotFindHost else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.server.ensure { self?.load() } }
    }
}
