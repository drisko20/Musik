// Musik – rigtig iPhone-app rundt om den samme side som web-versionen.
// Hvorfor: som web-app på hjemmeskærmen deler iPhone én proces med andre web-apps
// (låseskærmen åbnede Football Manager, og lukkes den, lukker Musik også).
// En rigtig app kører for sig selv og kan spille i baggrunden.
//
// Sikkerhed: siden serveres fra appens egne filer på en lille server, der KUN lytter på
// telefonens interne adresse (localhost). Intet hentes udefra, intet sendes ud.
import UIKit
import WebKit
import AVFoundation
import Network

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Musik spiller videre med skærmen låst og i baggrunden
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = .black
        w.rootViewController = WebViewController()
        w.makeKeyAndVisible()
        window = w
        return true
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
    }
    private func load() {
        web.load(URLRequest(url: URL(string: "http://localhost:\(LocalServer.port)/")!))
    }
    @objc private func foreground() { server.start() }

    // Beskeder fra siden: skift app-ikon
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any], d["t"] as? String == "icon",
              UIApplication.shared.supportsAlternateIcons else { return }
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
