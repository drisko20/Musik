// Delt mellem appen og dens widgets (v94): det fælles lager, knapperne og selve udseendet.
// Alt bliver på telefonen: appen skriver en lille fil med "spiller nu", Dagens mix og podcasts, og widgets læser den.
import SwiftUI
import WidgetKit
import AppIntents

struct Stand: Codable {
    struct Nu: Codable { var name = "", artist = "", pic = "", playing = false, pos = 0.0, dur = 0.0, rate = 1.0, at = 0.0 }
    struct Afsnit: Codable { var title = "", show = "", pic = "", left = 0.0, frac = 0.0, date = 0.0 }
    var now: Nu?
    var mix = 0
    var cont: Afsnit?
    var news: [Afsnit] = []
    var newN = 0
    var tone: [String: [Double]] = [:]   // billedernes hovedfarve, til baggrunden
}

enum Lager {
    static let base = "group.dk.drisko20.minmusik.deling"
    // SideStore sætter D's eget hold-nummer bag på navnet, når appen signeres. Det rigtige navn står i appens profil
    static let mappe: URL? = {
        var names: [String] = []
        if let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
           let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8), in: a.lowerBound..<d.endIndex),
           let p = try? PropertyListSerialization.propertyList(from: d.subdata(in: a.lowerBound..<b.upperBound), format: nil) as? [String: Any],
           let e = p["Entitlements"] as? [String: Any], let g = e["com.apple.security.application-groups"] as? [String] {
            names += g.filter { $0.hasPrefix(base) } + g.filter { !$0.hasPrefix(base) }
        }
        names += (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []) + [base]
        for n in names { if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: n) { return u } }
        return nil
    }()
    static func fil(_ n: String) -> URL? { mappe?.appendingPathComponent(n) }
    static func laes() -> Stand {
        guard let u = fil("stand.json"), let d = try? Data(contentsOf: u) else { return Stand() }
        return (try? JSONDecoder().decode(Stand.self, from: d)) ?? Stand()
    }
    static func skriv(_ s: Stand) { if let u = fil("stand.json"), let d = try? JSONEncoder().encode(s) { try? d.write(to: u, options: .atomic) } }
    static func billede(_ n: String) -> UIImage? { n.isEmpty ? nil : fil(n + ".jpg").flatMap { UIImage(contentsOfFile: $0.path) } }
}

// Knapperne: iPhone kører dem i selve appen (ikke i widgetten), også når appen ikke er åben
@available(iOS 17.0, *)
struct MusikKnap: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Styr D's Musik"
    static var isDiscoverable = false
    static var openAppWhenRun = false
    @Parameter(title: "Handling") var what: String
    init() {}
    init(_ w: String) { what = w }
    @MainActor func perform() async throws -> some IntentResult { await Knap.run?(what); return .result() }
}
enum Knap { @MainActor static var run: ((String) async -> Void)? }

struct Tid: TimelineEntry { let date: Date; let s: Stand; var done = false }

@available(iOS 17.0, *)
struct Kilde: TimelineProvider {
    func placeholder(in c: Context) -> Tid { Tid(date: Date(), s: Stand()) }
    func getSnapshot(in c: Context, completion: @escaping (Tid) -> Void) { completion(Tid(date: Date(), s: Lager.laes())) }
    func getTimeline(in c: Context, completion: @escaping (Timeline<Tid>) -> Void) {
        let s = Lager.laes(), nu = Date(); var l = [Tid(date: nu, s: s)]
        if let n = s.now, n.playing, n.dur > 0 { let e = Vis.slut(n); if e > nu { l.append(Tid(date: e, s: s, done: true)) } else { l = [Tid(date: nu, s: s, done: true)] } }
        let midnat = Calendar.current.startOfDay(for: nu.addingTimeInterval(86400))
        completion(Timeline(entries: l, policy: .after(midnat)))   // "i dag" bliver til "i går"
    }
}

@available(iOS 17.0, *)
enum Vis {
    static func start(_ n: Stand.Nu) -> Date { Date(timeIntervalSince1970: n.at / 1000).addingTimeInterval(-n.pos / max(n.rate, 0.1)) }
    static func slut(_ n: Stand.Nu) -> Date { start(n).addingTimeInterval(n.dur / max(n.rate, 0.1)) }
    static func min(_ s: Double) -> String { let m = Swift.max(1, Int((s / 60).rounded())); return m < 60 ? "\(m) min tilbage" : "\(m / 60) t \(m % 60) min tilbage" }
    static func dag(_ ms: Double) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000), c = Calendar.current
        if c.isDateInToday(d) { return "i dag" }; if c.isDateInYesterday(d) { return "i går" }
        let f = DateFormatter(); f.locale = Locale(identifier: "da_DK"); f.dateFormat = "d. MMM"; return f.string(from: d)
    }
    static func bund(_ t: [Double]?) -> some View {
        var c = t?.count == 3 ? t! : [0.20, 0.22, 0.28]
        let m = (c[0] + c[1] + c[2]) / 3; c = c.map { Swift.min(1, Swift.max(0, m + ($0 - m) * 2.4)) }   // mere af coverets farve
        func f(_ k: Double, _ plus: Double) -> Color { Color(red: Swift.min(1, c[0] * k + plus), green: Swift.min(1, c[1] * k + plus), blue: Swift.min(1, c[2] * k + plus)) }
        return LinearGradient(colors: [f(0.62, 0.10), f(0.30, 0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

@available(iOS 17.0, *)
struct Cover: View {
    let pic: String; var r: CGFloat = 0
    var body: some View {
        Color.clear.overlay { billede.scaledToFill() }.clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
    }
    @ViewBuilder private var billede: some View {
        if let u = Lager.billede(pic) {
            if #available(iOS 18.0, *) { Image(uiImage: u).resizable().widgetAccentedRenderingMode(.fullColor) } else { Image(uiImage: u).resizable() }
        } else {
            LinearGradient(colors: [Color(white: 0.34), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
                .overlay { Image(systemName: "music.note").font(.title2).foregroundStyle(.white.opacity(0.6)) }
        }
    }
}

@available(iOS 17.0, *)
struct Rund: View {
    let what: String, icon: String, size: CGFloat, name: String
    var body: some View {
        Button(intent: MusikKnap(what)) {
            Image(systemName: icon).font(.system(size: size * 0.40, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size).background(Circle().fill(.white.opacity(0.17))).overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1))
                .contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(name)
    }
}

@available(iOS 17.0, *)
struct Streg: View {
    let v: Double
    var body: some View {
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.24)); Capsule().fill(.white).frame(width: g.size.width * Swift.min(1, Swift.max(0, v))) } }.frame(height: 4)
    }
}

// A: Spiller nu
@available(iOS 17.0, *)
struct NuView: View {
    let e: Tid, small: Bool
    var body: some View {
        if let n = e.s.now { let p = n.playing && !e.done; if small { lille(n, p) } else { mellem(n, p) } }
        else {
            VStack(spacing: 8) { Image(systemName: "music.note").font(.title); Text("Åbn appen, og vælg noget musik").font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center) }
                .foregroundStyle(.white.opacity(0.8)).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func knap(_ p: Bool, _ s: CGFloat) -> some View { Rund(what: p ? "pause" : "play", icon: p ? "pause.fill" : "play.fill", size: s, name: p ? "Pause" : "Afspil") }
    private func lille(_ n: Stand.Nu, _ p: Bool) -> some View {
        ZStack(alignment: .bottom) {
            Cover(pic: n.pic)
            LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.82)], startPoint: .init(x: 0.5, y: 0.35), endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(n.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    Text(n.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                knap(p, 38)
            }.padding(13)
        }
    }
    private func mellem(_ n: Stand.Nu, _ p: Bool) -> some View {
        HStack(spacing: 16) {
            Cover(pic: n.pic, r: 16).aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 0) {
                Text(n.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(n.artist).font(.system(size: 14)).foregroundStyle(.white.opacity(0.7)).lineLimit(1).padding(.top, 2)
                Spacer(minLength: 4)
                if p && n.dur > 0 {
                    ProgressView(timerInterval: Vis.start(n)...Vis.slut(n), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(.white)
                } else { Streg(v: n.dur > 0 ? n.pos / n.dur : 0) }
                Spacer(minLength: 4)
                HStack { Rund(what: "prev", icon: "backward.fill", size: 40, name: "Tilbage"); Spacer(); knap(p, 48); Spacer(); Rund(what: "next", icon: "forward.fill", size: 40, name: "Næste") }
            }.padding(.vertical, 3)
        }.padding(16)
    }
}

// B: Dagens mix
@available(iOS 17.0, *)
struct MixView: View {
    let e: Tid; var small = false
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Cover(pic: "mix")
            LinearGradient(colors: [.black.opacity(0.10), .black.opacity(0.84)], startPoint: .top, endPoint: .bottom)
            let l = small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9)) : AnyLayout(HStackLayout(spacing: 12))
            l {
                Rund(what: "mix", icon: "play.fill", size: small ? 42 : 48, name: "Afspil Dagens mix")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dagens mix").font(.system(size: small ? 16 : 19, weight: .semibold)).foregroundStyle(.white)
                    Text(e.s.mix == 1 ? "1 sang" : "\(e.s.mix) sange").font(.system(size: small ? 12.5 : 14)).foregroundStyle(.white.opacity(0.78))
                }.lineLimit(1)
            }.padding(small ? 13 : 15)
        }
    }
}

// C: Podcasts
@available(iOS 17.0, *)
struct PodView: View {
    let e: Tid
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let c = e.s.cont {
                HStack(spacing: 13) {
                    Cover(pic: c.pic, r: 14).frame(width: 74, height: 74)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.frac > 0 ? "Fortsæt" : "Nyt afsnit").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                        Text(c.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(c.left > 0 ? Vis.min(c.left) : c.show).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        Streg(v: c.frac).padding(.top, 5)
                    }
                    Rund(what: "pod", icon: "play.fill", size: 48, name: "Afspil")
                }
                Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.vertical, 13)
            }
            if e.s.news.isEmpty {
                Spacer(); Text("Ingen nye afsnit lige nu").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity); Spacer()
            } else {
                ForEach(Array(e.s.news.prefix(3).enumerated()), id: \.offset) { i, a in
                    Link(destination: URL(string: "dsmusik://nyt\(i)")!) {
                        HStack(spacing: 12) {
                            Cover(pic: a.pic, r: 10).frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(a.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                Text("\(a.show) · \(Vis.dag(a.date))").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.68))
                            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Circle().fill(Color(red: 1, green: 0.27, blue: 0.23)).frame(width: 8, height: 8)
                        }
                    }.frame(maxHeight: .infinity)
                }
                if e.s.news.count < 3 { Spacer(minLength: 0) }
            }
        }.padding(17)
    }
}

// D: Låseskærm
@available(iOS 17.0, *)
struct LaasMix: View {
    var body: some View {
        Button(intent: MusikKnap("mix")) {
            ZStack { AccessoryWidgetBackground(); VStack(spacing: 1) { Image(systemName: "play.fill").font(.system(size: 20, weight: .semibold)); Text("Mix").font(.system(size: 11, weight: .semibold)) } }
        }.buttonStyle(.plain).accessibilityLabel("Afspil Dagens mix")
    }
}
@available(iOS 17.0, *)
struct LaasNye: View {
    let e: Tid
    var body: some View {
        ZStack { AccessoryWidgetBackground(); VStack(spacing: 1) { Image(systemName: "antenna.radiowaves.left.and.right").font(.system(size: 17, weight: .semibold)); Text(e.s.newN == 1 ? "1 ny" : "\(e.s.newN) nye").font(.system(size: 11, weight: .semibold)) } }
    }
}
@available(iOS 17.0, *)
struct LaasPod: View {
    let e: Tid
    var body: some View {
        if let c = e.s.cont {
            Button(intent: MusikKnap("pod")) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) { Image(systemName: "play.fill").font(.system(size: 11)); Text(c.title).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                    Text(c.left > 0 ? Vis.min(c.left) : c.show).font(.system(size: 13)).lineLimit(1).opacity(0.8)
                    Streg(v: c.frac)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain).accessibilityLabel("Fortsæt \(c.title)")
        } else { Text("Ingen podcast i gang").font(.system(size: 13)) }
    }
}
