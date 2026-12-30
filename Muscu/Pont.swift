import UIKit
import UserNotifications
import WebKit

/// La page de Muscu, servie depuis l'app, et son pont vers l'iPhone.
final class PageController: UIViewController, WKScriptMessageHandlerWithReply, WKURLSchemeHandler, WKNavigationDelegate, WKUIDelegate {
    private var web: WKWebView!
    private let ia = IA()
    private let moteur = Moteur()
    private var repos: Task<Void, Never>?
    private var veille: Task<Void, Never>?
    private let dossier = Bundle.main.resourceURL!.appending(path: "www")

    private let nav: Navigation

    init(nav: Navigation) {
        self.nav = nav
        super.init(nibName: nil, bundle: nil)
        nav.ouvrir = { [weak self] in self?.appeler("onglet", $0.rawValue) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func loadView() {
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(self, forURLScheme: "muscu")
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "muscu")
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: c)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.showsVerticalScrollIndicator = false
        #if DEBUG
        web.isInspectable = true
        #endif
        view = web
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Carnet.copier()
        surveiller()
        web.load(URLRequest(url: URL(string: "muscu://app/index.html")!))
        NotificationCenter.default.addObserver(self, selector: #selector(retour), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Le modèle local rend sa mémoire quand l'app passe derrière, quand l'iPhone manque de place, ou après deux minutes sans question.
    private func surveiller() {
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(derriere), name: UIApplication.didEnterBackgroundNotification, object: nil)
        c.addObserver(self, selector: #selector(derriere), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        Modeles.partage.change = { [weak self] in self?.appeler("modMaj", Modeles.partage.json) }
    }

    @objc private func derriere() { moteur.liberer() }

    /// Le modèle local répond. La page donne la consigne, la conversation et les changements possibles.
    private func local(_ b: [String: Any], flux: Bool) async throws -> String {
        guard let id = b["modele"] as? String, let (u, g) = Modeles.partage.fichier(id) else { throw Moteur.Souci.ouverture }
        repos?.cancel()
        defer {
            repos = Task { [weak self] in
                try? await Task.sleep(for: .seconds(120))
                if !Task.isCancelled { self?.moteur.libererSiInactif(depuis: 115) }
            }
        }
        let tours = (b["messages"] as? [[String: String]] ?? []).map { Moteur.Tour(moi: $0["r"] == "user", texte: $0["t"] ?? "") }
        let cases = b["cases"] as? [[String]]
        let ensuite = (b["ensuite"] as? String).flatMap { q in (b["n"] as? Int).map { (question: q, n: $0) } }
        let (t, m) = try await moteur.repondre(chemin: u.path(percentEncoded: false), gabarit: g, systeme: b["systeme"] as? String ?? "", tours: tours,
                                               grammaire: cases.map(Moteur.grammaire), ensuite: ensuite, max: cases == nil ? 450 : 600, chaleur: 0.3) { [weak self] s in
            guard flux else { return }
            Task { @MainActor in self?.appeler("iaFlux", s) }
        }
        var d: [String: Any] = ["t": t, "attente": m.attente, "vitesse": m.vitesse, "ecrits": m.ecrits, "lus": m.lus, "chargement": m.chargement, "memoire": Self.memoire]
        if let c = m.choix { d["choix"] = c }
        if let cases {
            guard let e = Moteur.lignes(t, cases: cases) else { throw Moteur.Souci.grammaire }
            d["exos"] = e
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: d), as: UTF8.self)
    }

    /// Mémoire vraiment occupée par l'app, en octets.
    static var memoire: Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &i) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        return r == KERN_SUCCESS ? Int(i.phys_footprint) : 0
    }

    // Au démarrage, l'iPhone peut annoncer l'IA absente quelques secondes avant de la trouver.
    @objc private func retour() {
        veille?.cancel()
        veille = Task { [weak self] in
            for i in 0..<120 {
                self?.appeler("iaMaj", IA.etat)
                if IA.etat == "ok" && i > 2 { return }
                try? await Task.sleep(for: .seconds(i < 30 ? 1 : 10))
                if Task.isCancelled { return }
            }
        }
    }

    private func appeler(_ f: String, _ t: String) {
        web.callAsyncJavaScript("window[f]?.(t)", arguments: ["f": f, "t": t], in: nil, in: .page)
    }

    // MARK: Pont

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage, replyHandler rep: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard m.frameInfo.isMainFrame, m.frameInfo.securityOrigin.protocol == "muscu",
              let b = m.body as? [String: Any], let op = b["op"] as? String else { return rep(nil, "refus") }
        func t(_ k: String) -> String { b[k] as? String ?? "" }
        switch op {
        case "garder":
            do { try Carnet.ecrire(t("json")); rep(nil, nil) } catch { rep(nil, "\(error)") }
        case "eveil":
            UIApplication.shared.isIdleTimerDisabled = b["on"] as? Bool ?? false
            rep(nil, nil)
        case "haptique":
            (Vibration(rawValue: t("style")) ?? .moyen).jouer()
            rep(nil, nil)
        case "onglets":
            nav.maj(b)
            rep(nil, nil)
        case "theme":
            nav.couleurs(b)
            rep(nil, nil)
        case "copier":
            UIPasteboard.general.string = t("texte")
            rep(nil, nil)
        case "coller":
            rep(UIPasteboard.general.string ?? "", nil)
        case "stop":
            ia.stop()
            moteur.arreter()
            rep(nil, nil)
        case "scan":
            Task {
                guard await ScanController.autorise() else { return rep(nil, "refus") }
                present(ScanController { rep($0, nil) }, animated: true)
            }
        case "prog":
            guard let cases = b["cases"] as? [[String]] else { return rep(nil, "demande") }
            Task {
                do { rep(try await ia.programme(demande: t("demande"), cases: cases), nil) } catch { rep(nil, "\(error)") }
            }
        case "chat":
            Task {
                do { rep(try await ia.chat(demande: t("demande"), court: t("court")) { [weak self] in self?.appeler("iaFlux", $0) }, nil) } catch { rep(nil, "\(error)") }
            }
        case "local":
            Task {
                do { rep(try await local(b, flux: b["flux"] as? Bool ?? false), nil) } catch { rep(nil, "\(error)") }
            }
        case "modeles":
            rep(Modeles.partage.json, nil)
        case "modprendre":
            Modeles.partage.prendre(t("id"), mobile: b["mobile"] as? Bool ?? false)
            rep(nil, nil)
        case "modpause":
            Modeles.partage.pause(t("id"))
            rep(nil, nil)
        case "modsuppr":
            // Le fichier est peut-être ouvert : le moteur le lâche d'abord.
            moteur.liberer()
            Modeles.partage.supprimer(t("id"))
            rep(nil, nil)
        case "rappels":
            let liste = b["liste"] as? [[String: Any]] ?? []
            let r = liste.compactMap(Rappel.init)
            Task { await Rappel.programmer(r) ? rep(nil, nil) : rep(nil, "refus") }
        case "partager":
            // Le nom vient de la page : on n'en garde que la dernière partie.
            let f = FileManager.default.temporaryDirectory.appending(path: (t("nom") as NSString).lastPathComponent)
            do { try Data(t("texte").utf8).write(to: f, options: .atomic) } catch { return rep(nil, "\(error)") }
            let a = UIActivityViewController(activityItems: [f], applicationActivities: nil)
            a.popoverPresentationController?.sourceView = view
            a.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: f) }
            present(a, animated: true)
            rep(nil, nil)
        case "effacer":
            Carnet.effacer()
            rep(nil, nil)
        default:
            rep(nil, "inconnu")
        }
    }

    // MARK: Fichiers de la page

    func webView(_ w: WKWebView, start tache: any WKURLSchemeTask) {
        guard let u = tache.request.url else { return }
        let f = dossier.appending(path: u.path()).standardizedFileURL
        guard f.path().hasPrefix(dossier.standardizedFileURL.path()), var d = try? Data(contentsOf: f) else {
            tache.didReceive(HTTPURLResponse(url: u, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            return tache.didFinish()
        }
        if f.lastPathComponent == "index.html" { d = Data(preparer(String(decoding: d, as: UTF8.self)).utf8) }
        let type = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "json": "application/json", "woff2": "font/woff2", "webp": "image/webp"][f.pathExtension] ?? "application/octet-stream"
        tache.didReceive(HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": type, "Content-Length": "\(d.count)", "Cache-Control": f.pathExtension == "webp" ? "max-age=604800" : "no-store"])!)
        tache.didReceive(d)
        tache.didFinish()
    }

    func webView(_ w: WKWebView, stop tache: any WKURLSchemeTask) {}

    /// Le carnet est remis à la page à chaque chargement, donc aussi après un redémarrage de la page.
    private func preparer(_ html: String) -> String {
        func js(_ s: String?) -> String {
            guard let s, let d = try? JSONSerialization.data(withJSONObject: s, options: .fragmentsAllowed) else { return "null" }
            return String(decoding: d, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        }
        return html.replacingOccurrences(of: "<!--CARNET-->", with: "<script>window.__carnet=\(js(Carnet.lire()));window.__onglets=1;window.__ia=\(js(IA.etat));window.__mod=\(js(Modeles.partage.json))</script>")
    }

    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { nav.visible = false; w.load(URLRequest(url: URL(string: "muscu://app/index.html")!)) }

    // Les liens s'ouvrent dans Safari, jamais dans l'app.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let u = a.request.url, u.scheme != "muscu", u.scheme != "about", u.scheme != "blob" else { return d(.allow) }
        if u.scheme == "https", a.navigationType == .linkActivated { UIApplication.shared.open(u) }
        d(.cancel)
    }

    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url, u.scheme == "https" { UIApplication.shared.open(u) }
        return nil
    }

    #if DEBUG
    // Essai sur l'iPhone simulé : MUSCU_ESSAI=1 joue le parcours de essai.js et écrit le résultat.
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard let quoi = ProcessInfo.processInfo.environment["MUSCU_ESSAI"], let s = Bundle.main.url(forResource: quoi == "ia" ? "essai-ia" : "essai", withExtension: "js"), let code = try? String(contentsOf: s, encoding: .utf8) else { return }
        Task {
            if quoi == "ia" {
                try? await Task.sleep(for: .seconds(2))
                var l = ""
                do { l = try await w.callAsyncJavaScript(code, arguments: [:], in: nil, contentWorld: .page) as? String ?? "?" } catch { l = "ERREUR \(error)" }
                l += "\nmemoire de l'app avec le modele : \(Self.memoire / 1_000_000) Mo"
                moteur.liberer(attendre: true)
                try? await Task.sleep(for: .seconds(1))
                l += "\nmemoire apres liberation : \(Self.memoire / 1_000_000) Mo\nFIN\n"
                try? l.write(to: .documentsDirectory.appending(path: "essai.txt"), atomically: true, encoding: .utf8)
                return
            }
            var l = "etat IA au lancement : \(IA.etat)\n"
            for _ in 0..<60 where IA.etat != "ok" { try? await Task.sleep(for: .seconds(1)) }
            try? await Task.sleep(for: .seconds(2))
            l += "etat IA ensuite : \(IA.etat)\n"
            do { _ = try IA.schema(cases: [["A", "B"], ["C"]]); l += "cases de l'IA : ok\n" } catch { l += "cases de l'IA : ERREUR \(error)\n" }
            do { l += try await w.callAsyncJavaScript(code, arguments: [:], in: nil, contentWorld: .page) as? String ?? "?" } catch { l += "ERREUR \(error)" }
            if l.contains("carnet repris") {
                // la barre native commande bien la page
                for o in [Onglet.sport, .repas, .progres, .coach, .jour] {
                    nav.toucher(o)
                    try? await Task.sleep(for: .seconds(3.5))
                    let s = try? await w.callAsyncJavaScript("return document.querySelector('main h1')?.textContent+' | '+[...document.images].filter(i=>i.complete&&i.naturalWidth).length+' images'", arguments: [:], in: nil, contentWorld: .page) as? String
                    l += "\nbarre native, \(o.titre) : \(s ?? "ERREUR") | barre \(nav.visible ? "visible" : "ERREUR cachee")"
                }
            }
            let relu = Carnet.lire().map { $0.count } ?? 0
            l += "\ncarnet sur le disque : \(relu) signes\nFIN\n"
            try? l.write(to: .documentsDirectory.appending(path: "essai.txt"), atomically: true, encoding: .utf8)
        }
    }
    #endif
}
