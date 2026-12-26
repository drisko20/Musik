// v98: iPhones egen afspiller. Lyden spilles af appen selv (AVPlayer) og ikke længere af siden.
// Hvorfor: iPhone lægger siden i dvale, når en anden app tager lyden. Så forsvandt sangen fra låseskærmen, og Play virkede ikke.
// Siden bestemmer stadig, hvad der spilles, og viser det. Den taler med afspilleren gennem NatAudio i index.html.
// De næste sange ligger klar her, så musikken går videre, selv om siden sover.
import UIKit
import AVFoundation
import MediaPlayer
import CryptoKit

// MARK: - Lydfiler, som afspilleren kan læse (sangene bor i sidens egen database, så den aktuelle og de næste lægges her)
enum LydLager {
    static let mappe: URL = {
        var d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("spil")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var r = URLResourceValues(); r.isExcludedFromBackup = true; try? d.setResourceValues(r)
        return d
    }()
    static func navn(_ key: String) -> String { SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() }
    static let typer = ["mp3", "m4a", "aac", "wav", "flac", "ogg", "caf", "aiff"]
    static func fil(_ key: String) -> URL? {
        let n = mappe.appendingPathComponent(navn(key))
        return typer.map { n.appendingPathExtension($0) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
    static func billede(_ key: String) -> URL { mappe.appendingPathComponent(navn(key)).appendingPathExtension("jpg") }
    static func brugt(_ u: URL) { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path) }
    // Afspilleren vælger efter filens navn, så se på indholdet i stedet for at stole på det, filen blev kaldt
    static func endelse(_ u: URL, _ mime: String) -> String {
        let h = try? FileHandle(forReadingFrom: u); defer { try? h?.close() }
        let b = [UInt8]((try? h?.read(upToCount: 12)) ?? Data()), t = String(decoding: b, as: UTF8.self)
        if t.hasPrefix("ID3") { return "mp3" }
        if t.hasPrefix("RIFF") { return "wav" }
        if t.hasPrefix("fLaC") { return "flac" }
        if t.hasPrefix("OggS") { return "ogg" }
        if t.hasPrefix("caff") { return "caf" }
        if t.hasPrefix("FORM") { return "aiff" }
        if b.count > 8, String(decoding: b[4..<8], as: UTF8.self) == "ftyp" { return "m4a" }
        if b.count > 1, b[0] == 0xFF, b[1] & 0xF6 == 0xF0 { return "aac" }
        if b.count > 1, b[0] == 0xFF, b[1] & 0xE0 == 0xE0 { return "mp3" }
        let m = mime.lowercased()
        return m.contains("mp4") || m.contains("m4a") ? "m4a" : m.contains("aac") ? "aac" : m.contains("wav") ? "wav" : m.contains("flac") ? "flac" : "mp3"
    }
    // Højst ca. 500 MB. De nyeste og dem, der er i brug, bliver altid
    static func ryd(_ iBrug: Set<String>) {
        let fm = FileManager.default, k: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let alle = ((try? fm.contentsOfDirectory(at: mappe, includingPropertiesForKeys: k)) ?? []).map { u -> (URL, Date, Int) in
            let v = try? u.resourceValues(forKeys: Set(k)); return (u, v?.contentModificationDate ?? .distantPast, v?.fileSize ?? 0) }.sorted { $0.1 > $1.1 }
        let brug = Set(iBrug.map(navn)); var sum = 0, nr = 0
        for (u, d, n) in alle {
            if u.pathExtension == "tmp" { if Date().timeIntervalSince(d) > 600 { try? fm.removeItem(at: u) }; continue }
            sum += n; nr += 1
            if nr > 10, sum > 500_000_000, !brug.contains(u.deletingPathExtension().lastPathComponent) { try? fm.removeItem(at: u) }
        }
    }
}

final class Afspiller: NSObject {
    static let shared = Afspiller()
    struct Spor: Codable { var key = "", url = "", navn = "", kunstner = "", album = "", ep = false, frem = 15.0, tilbage = 10.0, ikon = "" }
    struct Gemt: Codable { var nu: Spor, naeste: [Spor], pos: Double, hast: Float }

    var tilSiden: ([String: Any]) -> Void = { _ in }
    private let p = AVPlayer()
    private var nu: Spor?, naeste: [Spor] = []
    private var g = 0, n = 0, egen = 0          // hvilken sang og hvilken besked fra siden, vi er nået til
    private var vil = false                      // skal der være lyd?
    private var klar = false, slut = false, soeger = false
    private var maal: Double?                    // stedet, der skal hoppes til
    private var hast: Float = 1, laengde = 0.0
    private var viaServer = false, forsoeg = 0
    private var obs: [NSKeyValueObservation] = [], urObs: NSKeyValueObservation?
    private var ur: Timer?, slag = 0, sidstePos = -1.0, stille = 0
    private var sovKl = 0.0, sovUr: Timer?
    private var afbrudt: Date?, vejFoer = ""     // en samtale eller en anden app tog lyden, mens der blev spillet

    // MARK: Start
    func start() {
        p.allowsExternalPlayback = false
        urObs = p.observe(\.timeControlStatus) { [weak self] _, _ in DispatchQueue.main.async { self?.skiftet() } }
        let c = MPRemoteCommandCenter.shared()
        func paa(_ k: MPRemoteCommand, _ f: @escaping (MPRemoteCommandEvent) -> Void) { k.isEnabled = true; k.addTarget { e in DispatchQueue.main.async { f(e) }; return .success } }
        paa(c.playCommand) { [weak self] _ in self?.log("Play udefra"); self?.spil() }
        paa(c.pauseCommand) { [weak self] _ in self?.log("Pause udefra"); self?.pause() }
        paa(c.togglePlayPauseCommand) { [weak self] _ in guard let self else { return }; self.log("knap udefra: " + (self.vil ? "pause" : "play")); self.vil ? self.pause() : self.spil() }
        paa(c.nextTrackCommand) { [weak self] _ in self?.frem() }
        paa(c.previousTrackCommand) { [weak self] _ in self?.tilbage() }
        paa(c.skipForwardCommand) { [weak self] _ in self?.frem() }
        paa(c.skipBackwardCommand) { [weak self] _ in self?.tilbage() }
        paa(c.changePlaybackPositionCommand) { [weak self] e in if let e = e as? MPChangePlaybackPositionCommandEvent { self?.hop(e.positionTime) } }
        c.skipForwardCommand.isEnabled = false; c.skipBackwardCommand.isEnabled = false
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(afbrydelse(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(vejSkift(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(nulstillet), name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        nc.addObserver(self, selector: #selector(aabnet), name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(faerdig(_:)), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        nc.addObserver(self, selector: #selector(gikIStaa(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        nc.addObserver(self, selector: #selector(gem), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
    private func log(_ x: String) { Awake.log(x) }
    private var pos: Double { if let maal { return maal }; let t = p.currentTime().seconds; return t.isFinite ? max(0, t) : 0 }
    private var vej: String { AVAudioSession.sharedInstance().currentRoute.outputs.first?.portType.rawValue ?? "" }
    private var hoeretelefoner: Bool { !vej.isEmpty && vej != AVAudioSession.Port.builtInSpeaker.rawValue && vej != AVAudioSession.Port.builtInReceiver.rawValue }

    // MARK: Beskeder fra siden
    func besked(_ d: [String: Any]) {
        let c = d["c"] as? String ?? "", dg = d["g"] as? Int ?? 0, t = d["v"] as? Double ?? 0
        switch c {
        case "vent":   // siden finder en ny sang frem
            g = dg; vil = false; p.pause(); naeste = []; if UIApplication.shared.applicationState != .active { Awake.shared.wake() }; return
        case "hent":
            g = dg; n = d["n"] as? Int ?? n; naeste = []; forsoeg = 0; viaServer = false; afbrudt = nil
            var s = Spor(); s.key = d["key"] as? String ?? ""; s.url = d["url"] as? String ?? ""
            if let r = d["hast"] as? Double { hast = Float(min(3, max(0.5, r))) }
            nu = s; vil = false; saet(d["at"] as? Double ?? 0)
            if d["play"] as? Bool == true { spil() } else { fortael() }
            return
        case "stop":
            g = dg; vil = false; nu = nil; naeste = []; obs = []; klar = false; maal = nil; laengde = 0; p.replaceCurrentItem(with: nil); ur?.invalidate(); ur = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; UserDefaults.standard.removeObject(forKey: "spiller"); return
        case "sov": sovKl = t; saetSov(); return
        default: break
        }
        guard dg == g else { return }   // beskeden gælder en sang, vi er gået videre fra
        n = d["n"] as? Int ?? n
        switch c {
        case "play": spil()
        case "pause": pause()
        case "hop": hop(t)
        case "hast": hast = Float(min(3, max(0.5, t))); if #available(iOS 16, *) { p.defaultRate = hast }; if p.rate != 0 { p.rate = hast }; info(); fortael()
        case "tekst":
            guard var s = nu else { return }
            udfyld(&s, d); nu = s; info(); gem()
        case "naeste":
            naeste = (d["l"] as? [[String: Any]] ?? []).prefix(5).compactMap { x in
                var s = Spor(); s.key = x["key"] as? String ?? ""; guard !s.key.isEmpty, LydLager.fil(s.key) != nil else { return nil }
                udfyld(&s, x); return s }
            gem(); let b = Set(naeste.map(\.key) + [nu?.key ?? ""]); DispatchQueue.global(qos: .utility).async { LydLager.ryd(b) }
        default: break
        }
    }
    private func udfyld(_ s: inout Spor, _ d: [String: Any]) {
        s.navn = d["navn"] as? String ?? s.navn; s.kunstner = d["kunstner"] as? String ?? s.kunstner; s.album = d["album"] as? String ?? s.album
        s.ep = d["ep"] as? Bool ?? s.ep; s.frem = d["frem"] as? Double ?? s.frem; s.tilbage = d["tilbage"] as? Double ?? s.tilbage; s.ikon = d["ikon"] as? String ?? s.ikon
        if let b = d["billede"] as? String, let r = Data(base64Encoded: b), let lille = LocalServer.shrink(r, 600) { try? lille.write(to: LydLager.billede(s.key), options: .atomic) }
    }
    // MARK: Besked til siden: sådan står det til
    func stand(_ e: String = "", _ mere: [String: Any] = [:]) -> [String: Any] {
        var d: [String: Any] = ["e": e, "g": g, "n": n, "key": nu?.key ?? "", "pos": pos, "dur": laengde, "vil": vil, "koerer": p.timeControlStatus == .playing, "klar": klar, "soeger": maal != nil || soeger, "hast": Double(hast)]
        #if targetEnvironment(simulator)
        d["laas"] = laas
        #endif
        mere.forEach { d[$0] = $1 }; return d
    }
    private func fortael(_ e: String = "", _ mere: [String: Any] = [:]) { tilSiden(stand(e, mere)) }

    // MARK: Afspilning
    private func saet(_ at: Double) {
        guard let s = nu else { return }
        obs = []; klar = false; slut = false; soeger = false; laengde = 0; maal = at > 0.5 ? at : nil; sidstePos = -1; stille = 0
        var u: URL?, fil = false, lille = false
        if s.url.isEmpty { u = LydLager.fil(s.key); fil = true; if let u { LydLager.brugt(u); lille = ((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) < 40_000_000 } }
        else if viaServer { var c = URLComponents(string: "http://localhost:\(LocalServer.port)/p/audio")!; c.queryItems = [URLQueryItem(name: "u", value: s.url)]; u = c.url }
        else if let t = URL(string: s.url), ["http", "https"].contains(t.scheme?.lowercased() ?? "") { u = LocalServer.secure(t) }
        guard let u else { log("filen mangler: " + s.navn); fejl(fil ? 3 : 4); return }
        let i = AVPlayerItem(asset: AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: lille]))
        i.audioTimePitchAlgorithm = .timeDomain
        obs = [i.observe(\.status) { [weak self] i, _ in DispatchQueue.main.async { self?.statusSkift(i) } },
               i.observe(\.duration) { [weak self] i, _ in DispatchQueue.main.async { self?.laengdeSkift(i) } }]
        p.replaceCurrentItem(with: i); statusSkift(i)
    }
    private func laengdeSkift(_ i: AVPlayerItem) {
        guard i === p.currentItem, klar else { return }
        let d = i.duration.seconds; if d.isFinite, d > 0, abs(d - laengde) > 0.05 { laengde = d; info(); fortael() }
    }
    private func statusSkift(_ i: AVPlayerItem) {
        guard i === p.currentItem else { return }
        if i.status == .failed { log("fejl: \((i.error as NSError?)?.code ?? 0)"); fejl(nu?.url.isEmpty == false ? 2 : 3); return }
        guard i.status == .readyToPlay, !klar else { return }
        klar = true; let d = i.duration.seconds; laengde = d.isFinite && d > 0 ? d : 0
        if let m = maal { soeg(laengde > 0 ? min(m, max(0, laengde - 0.3)) : m) } else if vil { lyd() }
        info(); fortael()
    }
    private func soeg(_ t: Double) {
        maal = t; soeger = true
        p.seek(to: CMTime(seconds: t, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 0.3, preferredTimescale: 1000)) { [weak self] ok in
            DispatchQueue.main.async { guard let self, self.maal == t, ok || self.p.currentItem?.status == .readyToPlay else { return }
                self.maal = nil; self.soeger = false; self.slut = false; self.sidstePos = -1; if self.vil { self.lyd() }; self.info(); self.fortael(); self.gem() }
        }
    }
    func hop(_ t: Double) {
        guard nu != nil, t.isFinite else { return }
        let m = max(0, laengde > 0 ? min(t, laengde - 0.3) : t)
        if klar { soeg(m) } else { maal = m }
        info(); fortael()
    }
    private var aktiv = false   // har iPhone givet os lyden?
    private func lyd() { guard aktiv else { return }; if #available(iOS 16, *) { p.defaultRate = hast; p.play() } else { p.rate = hast } }
    // iPhone kan være et øjeblik om at give os lyden (fx mens AirPods skifter). Det sker derfor på et spor for sig, så skærmen aldrig fryser
    private let lydKoe = DispatchQueue(label: "musik.lyd"); private var beder = 0
    func spil(_ igen: Bool = true) {
        if nu == nil { genskab() }
        guard nu != nil else { log("intet at spille"); return }
        afbrudt = nil; vil = true; beder += 1; let nr = beder, foer = g
        if p.currentItem == nil || p.currentItem?.status == .failed { saet(pos) }
        info(); fortael()
        lydKoe.async {
            var kode: Int?
            #if !targetEnvironment(simulator)
            do { try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: []); try AVAudioSession.sharedInstance().setActive(true) } catch { kode = (error as NSError).code }
            #endif
            DispatchQueue.main.async { [self] in
                guard vil, nr == beder else { return }
                if let kode {
                    log("lyden er optaget: \(kode)")
                    if igen { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in if vil, g == foer, nr == beder { spil(false) } } } else { vil = false; info(); fortael() }
                    return
                }
                aktiv = true
                if slut { soeg(0) } else if klar, maal == nil { lyd() }
                vejFoer = vej; tik(); info(); fortael()
            }
        }
    }
    func pause() { vil = false; aktiv = false; afbrudt = nil; p.pause(); info(); fortael(); gem(); ur?.invalidate(); ur = nil }

    // Næste/forrige udefra. I en podcast spoles der; med sange tages den næste, der ligger klar, også når siden sover
    private func frem() {
        guard let s = nu else { genskab(); if nu != nil { frem() }; return }
        if s.ep { let foer = pos; hop(foer + s.frem); fortael("spolet", ["d": s.frem]) } else if !naeste.isEmpty { ryk(true) } else { spoergSiden("frem") }
    }
    private func tilbage() {
        guard let s = nu else { genskab(); if nu != nil { tilbage() }; return }
        if s.ep { hop(pos - s.tilbage) } else if pos > 3 { hop(0) } else { spoergSiden("tilbage") }
    }
    private func spoergSiden(_ e: String) { Awake.shared.wake(); fortael(e) }
    private func ryk(_ selv: Bool) {
        let s = naeste.removeFirst(); egen -= 1; g = egen; forsoeg = 0; viaServer = false; nu = s; saet(0); vil = true
        Awake.shared.wake(); fortael("ryk", ["selv": selv]); spil(); gem()
    }
    @objc private func faerdig(_ n: Notification) {
        DispatchQueue.main.async { [self] in
            guard let i = n.object as? AVPlayerItem, i === p.currentItem else { return }
            if vil, !naeste.isEmpty { ryk(false); return }
            slut = true; vil = false; ur?.invalidate(); ur = nil; info(); Awake.shared.wake(); fortael("slut")
        }
    }
    @objc private func gikIStaa(_ n: Notification) { DispatchQueue.main.async { [self] in if let i = n.object as? AVPlayerItem, i === p.currentItem { log("stoppede undervejs"); fejl(2) } } }
    // Gik det galt: prøv igen fra samme sted. En podcast over nettet hentes anden gang gennem appens egen server
    private func fejl(_ kode: Int) {
        let t = pos; forsoeg += 1
        if forsoeg <= 2, let s = nu, s.url.isEmpty ? LydLager.fil(s.key) != nil : true {
            if !s.url.isEmpty { viaServer = true }
            let foer = g; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 * Double(forsoeg)) { [self] in guard g == foer, nu != nil else { return }; saet(t); if vil { spil() } }; return
        }
        vil = false; info(); fortael("fejl", ["kode": kode]); gem()
    }
    // iPhone stoppede eller startede lyden
    private func skiftet() {
        info(); fortael()
        guard vil, aktiv, klar, !slut, maal == nil, p.timeControlStatus == .paused, afbrudt == nil else { return }
        let foer = g
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
            guard g == foer, vil, aktiv, klar, !slut, maal == nil, afbrudt == nil, p.timeControlStatus == .paused else { return }
            log("stoppet af iPhone"); pause()
        }
    }
    // Hvert sekund, mens der spilles: fortæl siden stedet, og hold øje med, at sangen ikke står stille
    private func tik() {
        guard ur == nil else { return }
        let u = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.vil, self.aktiv else { return }
            self.slag += 1; let t = self.pos
            if self.slag % 10 == 0 { self.gem() }
            if UIApplication.shared.applicationState == .active || self.slag % 5 == 0 { self.fortael() }
            self.stille = t == self.sidstePos && self.nu?.url.isEmpty == true ? self.stille + 1 : 0; self.sidstePos = t
            if self.stille == 4 { self.log("står stille ved \(Int(t)): prøver igen"); self.fejl(3) }
            if t > 20, self.forsoeg > 0, self.stille == 0, self.slag % 20 == 0 { self.forsoeg = 0 }
        }
        u.tolerance = 0.2; RunLoop.main.add(u, forMode: .common); ur = u
    }
    private func saetSov() {
        sovUr?.invalidate(); sovUr = nil; let om = sovKl / 1000 - Date().timeIntervalSince1970; guard sovKl > 0, om > 0 else { return }
        let u = Timer(timeInterval: om, repeats: false) { [weak self] _ in self?.sovKl = 0; if self?.vil == true { self?.log("sove-timer"); self?.pause() } }
        RunLoop.main.add(u, forMode: .common); sovUr = u
    }

    // MARK: Opkald, samtaler, andre apps og høretelefoner
    @objc private func afbrydelse(_ m: Notification) {
        DispatchQueue.main.async { [self] in
            let i = m.userInfo ?? [:], start = (i[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            if start {
                if #available(iOS 17, *), (i[AVAudioSessionInterruptionReasonKey] as? UInt) == AVAudioSession.InterruptionReason.routeDisconnected.rawValue { log("høretelefoner væk"); if vil { pause() }; return }
                log("en anden app tog lyden" + (vil ? "" : " (på pause)")); guard vil else { ventNr += 1; return }
                ventNr += 1; if let s = selvStart, Date().timeIntervalSince(s) < 60 { ikkeSelv = Date() }; selvStart = nil   // vi startede for tidligt: så ikke igen af os selv
                vejFoer = vejFoer.isEmpty ? vej : vejFoer; vil = false; aktiv = false; p.pause(); afbrudt = Date(); info(); fortael(); gem(); ur?.invalidate(); ur = nil; return
            }
            let maa = AVAudioSession.InterruptionOptions(rawValue: i[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            log("lyden er fri igen" + (maa ? "" : " (uden besked)"))
            if maa, afbrudt != nil { fortsaet("efter afbrydelse") } else { self.vent() }
        }
    }
    // Ikke alle apps siger til, når de er færdige (samtalen med Claude gør ikke altid). Så spilles der kun videre på de samme høretelefoner, inden for
    // et kvarter, og kun når ingen anden app har lyd
    private var ventNr = 0, selvStart: Date?, ikkeSelv: Date?
    // I en samtale slippes lyden kort mellem svarene (D's rapport 26/12). Derfor skal der være helt stille i fem sekunder i træk først
    private func vent() {
        ventNr += 1; let nr = ventNr; var bg = UIBackgroundTaskIdentifier.invalid
        let slut = { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg); bg = .invalid } }
        bg = UIApplication.shared.beginBackgroundTask(withName: "vent") { slut() }
        func se(_ n: Int) {
            guard nr == ventNr, maaske else { slut(); return }
            if n == 0 { selvStart = Date(); fortsaet("samme høretelefoner"); slut(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { se(n - 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { se(5) }
    }
    private var maaske: Bool {
        guard let a = afbrudt, Date().timeIntervalSince(a) < 900, hoeretelefoner, vej == vejFoer else { return false }
        if let i = ikkeSelv, Date().timeIntervalSince(i) < 900 { return false }
        let l = AVAudioSession.sharedInstance(); return !l.secondaryAudioShouldBeSilencedHint && !l.isOtherAudioPlaying
    }
    private func fortsaet(_ hvorfor: String) { afbrudt = nil; log("spiller videre: " + hvorfor); spil() }
    @objc private func aabnet() { if afbrudt != nil { vent() } }
    @objc private func vejSkift(_ m: Notification) {
        let grund = m.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        DispatchQueue.main.async { [self] in
            if grund == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue, vil { log("høretelefoner væk: pause"); pause() }   // aldrig ud af højttaleren
            else if vil { vejFoer = vej }
        }
    }
    @objc private func nulstillet() { DispatchQueue.main.async { [self] in log("lydsystemet startede forfra"); let t = pos, v = vil; if nu != nil { saet(t); if v { spil() } } } }

    // MARK: Låseskærm, kontrolcenter og bil
    private func info() {
        guard let s = nu, !s.navn.isEmpty else { return }
        var d: [String: Any] = [MPMediaItemPropertyTitle: s.navn, MPMediaItemPropertyArtist: s.kunstner, MPMediaItemPropertyAlbumTitle: s.album,
                                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue, MPNowPlayingInfoPropertyElapsedPlaybackTime: pos,
                                MPNowPlayingInfoPropertyPlaybackRate: p.timeControlStatus == .playing ? Double(hast) : 0.0, MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(hast)]
        if laengde > 0 { d[MPMediaItemPropertyPlaybackDuration] = laengde }
        if let b = billede(s) { d[MPMediaItemPropertyArtwork] = let m = min(b.size.width, b.size.height); d[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: CGSize(width: m, height: m)) { Self.kvadrat(b, $0) } }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = d
        let c = MPRemoteCommandCenter.shared()
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: s.frem)]; c.skipBackwardCommand.preferredIntervals = [NSNumber(value: s.tilbage)]
        if c.skipForwardCommand.isEnabled != s.ep { c.skipForwardCommand.isEnabled = s.ep; c.skipBackwardCommand.isEnabled = s.ep }
    }
    // Bilradioer og låseskærm beder om billedet i en bestemt størrelse. Det skal være firkantet, uden gennemsigtighed og præcis så stort, ellers viser nogle biler intet
    private static func kvadrat(_ b: UIImage, _ s: CGSize) -> UIImage {
        let side = max(1, min(s.width, s.height)), k = max(side / b.size.width, side / b.size.height), w = b.size.width * k, h = b.size.height * k
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { _ in b.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h)) }
    }
    private var bNavn = "", bBillede: UIImage?
    private func billede(_ s: Spor) -> UIImage? {
        let f = LydLager.billede(s.key), tid = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date, id = "\(f.path)|\(tid?.timeIntervalSince1970 ?? 0)|\(s.ikon)"
        if id != bNavn { bNavn = id
            let ikon = s.ikon.range(of: "^(icons/ikon-[0-9]{1,2}|icon-512)\\.png$", options: .regularExpression) != nil ? s.ikon : "icon-512.png"
            bBillede = UIImage(contentsOfFile: f.path) ?? UIImage(contentsOfFile: Bundle.main.resourceURL!.appendingPathComponent("web/" + ikon).path) }
        return bBillede
    }
    #if targetEnvironment(simulator)
    // Kun i prøven på en simuleret iPhone: lad som om der trykkes udefra, eller en anden app tager lyden
    func proev(_ c: String) {
        let post = { (i: [String: Any]) in NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: i) }
        switch c {
        case "play": spil()
        case "pause": pause()
        case "frem": frem()
        case "afbryd": post([AVAudioSessionInterruptionTypeKey: UInt(1)])
        case "fri": post([AVAudioSessionInterruptionTypeKey: UInt(0), AVAudioSessionInterruptionOptionKey: UInt(1)])
        case "friuden": post([AVAudioSessionInterruptionTypeKey: UInt(0), AVAudioSessionInterruptionOptionKey: UInt(0)])
        default: break
        }
    }
    func proevLukket() {
        guard ProcessInfo.processInfo.environment["MUSIK_SPIL"] != nil else { return }
        spil(); DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [self] in
            try? "\(p.timeControlStatus == .playing ? "OK" : "FEJL") \(nu?.navn ?? "INTET") ved \(pos), naeste \(naeste.count)\n\(UserDefaults.standard.stringArray(forKey: "vaagLog")?.suffix(6) ?? [])".write(toFile: "/tmp/spil.svar", atomically: true, encoding: .utf8) }
    }
    var laas: String { let d = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]; return "\(d[MPMediaItemPropertyTitle] ?? "-") · \(d[MPMediaItemPropertyArtist] ?? "-") · billede \(d[MPMediaItemPropertyArtwork] != nil) · længde \(d[MPMediaItemPropertyPlaybackDuration] ?? 0) · fart \(d[MPNowPlayingInfoPropertyPlaybackRate] ?? 0)" }
    #endif
    // MARK: Husk sangen, så Play også virker, hvis iPhone har lukket appen
    @objc private func gem() {
        guard let s = nu, !s.key.isEmpty, let j = try? JSONEncoder().encode(Gemt(nu: s, naeste: naeste, pos: pos, hast: hast)) else { return }
        UserDefaults.standard.set(j, forKey: "spiller")
    }
    private func genskab() {
        guard let j = UserDefaults.standard.data(forKey: "spiller"), let s = try? JSONDecoder().decode(Gemt.self, from: j), !s.nu.url.isEmpty || LydLager.fil(s.nu.key) != nil else { return }
        egen -= 1; g = egen; nu = s.nu; naeste = s.naeste.filter { LydLager.fil($0.key) != nil }; hast = s.hast; log("genskabt: " + s.nu.navn); saet(s.pos)
    }
}
