import CryptoKit
import Foundation

/// Un modèle que Biscoto sait utiliser. L'adresse désigne une version figée, et l'empreinte vérifie le fichier reçu.
struct Fiche {
    let id: String, depot: String, version: String, fichier: String
    let taille: Int64, empreinte: String, gabarit: Moteur.Gabarit

    var adresse: URL { URL(string: "https://huggingface.co/\(depot)/resolve/\(version)/\(fichier)")! }

    static let toutes = [
        Fiche(id: "gemma", depot: "unsloth/gemma-4-E2B-it-qat-GGUF", version: "66a399f68ddd113b06dff02fca9523e55465d11d",
              fichier: "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf", taille: 2_620_370_976,
              empreinte: "e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889", gabarit: .gemma),
        Fiche(id: "qwen4", depot: "unsloth/Qwen3.5-4B-GGUF", version: "e87f176479d0855a907a41277aca2f8ee7a09523",
              fichier: "Qwen3.5-4B-Q4_K_M.gguf", taille: 2_740_937_888,
              empreinte: "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4", gabarit: .chatmlSansReflexion),
        Fiche(id: "qwen2", depot: "unsloth/Qwen3.5-2B-GGUF", version: "f6d5376be1edb4d416d56da11e5397a961aca8ae",
              fichier: "Qwen3.5-2B-Q4_K_M.gguf", taille: 1_280_835_840,
              empreinte: "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223", gabarit: .chatmlSansReflexion),
    ]
    static func de(_ id: String) -> Fiche? { toutes.first { $0.id == id } }
}

/// Télécharge, vérifie, garde et supprime les modèles. Le téléchargement continue quand l'app est fermée.
@MainActor
final class Modeles: NSObject {
    static let partage = Modeles()
    static let session = "perso.muscu.carnet.modeles"

    enum Etat: Equatable { case absent, cours, pause, verif, pret, erreur(String) }

    /// Prévient la page à chaque changement.
    var change: (() -> Void)?
    /// Rendu par iOS quand il réveille l'app pour finir un téléchargement.
    var fini: (() -> Void)?

    private var etats: [String: Etat] = [:]
    private var recus: [String: Int64] = [:]
    private var taches: [String: URLSessionDownloadTask] = [:]
    private var dernierSignal = Date.distantPast
    private lazy var reseau: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: Self.session)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// Secours si iOS refuse le téléchargement en arrière-plan : il ne marche alors que Biscoto ouvert.
    private lazy var direct = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    private var enDirect = Set<String>()
    private var mobiles = Set<String>()

    nonisolated static let dossier: URL = {
        var d = URL.applicationSupportDirectory.appending(path: "modeles")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true   // un modèle se retélécharge, inutile de remplir iCloud
        try? d.setResourceValues(v)
        return d
    }()

    nonisolated static func chemin(_ f: Fiche) -> URL { dossier.appending(path: "\(f.id)-\(f.empreinte.prefix(8)).gguf") }
    nonisolated private static func recu(_ id: String) -> URL { dossier.appending(path: "\(id).recu") }
    nonisolated private static func reprise(_ id: String) -> URL { dossier.appending(path: "\(id).reprise") }
    nonisolated private static func taille(_ u: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: u.path(percentEncoded: false)))?[.size] as? Int64) ?? 0
    }

    private override init() {
        super.init()
        for f in Fiche.toutes {
            if Self.taille(Self.chemin(f)) == f.taille { etats[f.id] = .pret }
            else if FileManager.default.fileExists(atPath: Self.reprise(f.id).path(percentEncoded: false)) { etats[f.id] = .pause }
            recus[f.id] = Int64(UserDefaults.standard.integer(forKey: "recu.\(f.id)"))
        }
        // Un fichier reçu juste avant la fermeture de l'app reste à vérifier.
        for f in Fiche.toutes where etats[f.id] != .pret && Self.taille(Self.recu(f.id)) > 0 { verifier(f) }
        // Un téléchargement a pu continuer sans nous.
        reseau.getAllTasks { l in
            let l = l.compactMap { $0 as? URLSessionDownloadTask }
            Task { @MainActor in
                for t in l where t.state == .running || t.state == .suspended {
                    guard let id = t.taskDescription, Fiche.de(id) != nil, self.etats[id] != .pret else { t.cancel(); continue }
                    self.taches[id] = t
                    self.etats[id] = .cours
                    self.recus[id] = max(self.recus[id] ?? 0, t.countOfBytesReceived)
                }
                self.change?()
            }
        }
    }

    func fichier(_ id: String) -> (URL, Moteur.Gabarit)? {
        guard let f = Fiche.de(id), etats[id] == .pret, Self.taille(Self.chemin(f)) == f.taille else { return nil }
        return (Self.chemin(f), f.gabarit)
    }

    static var libre: Int64 {
        (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
    }

    var json: String {
        let l = Fiche.toutes.map { f -> [String: Any] in
            var d: [String: Any] = ["id": f.id, "total": f.taille, "recu": 0]
            switch etats[f.id] ?? .absent {
            case .absent: d["etat"] = "absent"
            case .cours: d["etat"] = "cours"; d["recu"] = recus[f.id] ?? 0; d["ouvert"] = enDirect.contains(f.id)
            case .pause: d["etat"] = "pause"; d["recu"] = recus[f.id] ?? 0
            case .verif: d["etat"] = "verif"; d["recu"] = f.taille
            case .pret: d["etat"] = "pret"; d["recu"] = f.taille
            case .erreur(let m): d["etat"] = "erreur"; d["err"] = m; d["recu"] = recus[f.id] ?? 0
            }
            return d
        }
        let d = try? JSONSerialization.data(withJSONObject: ["l": l, "libre": Self.libre])
        return d.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    // MARK: Commandes

    func prendre(_ id: String, mobile: Bool) {
        guard let f = Fiche.de(id), taches[id] == nil, etats[id] != .pret, etats[id] != .verif else { return }
        // Il faut la place du modèle, plus un peu d'air pour l'iPhone.
        guard Self.libre > f.taille - (recus[id] ?? 0) + 700_000_000 else {
            return poser(id, .erreur("Pas assez de place sur l’iPhone. Libère environ \(f.taille / 1_000_000_000 + 1) Go puis recommence."))
        }
        if mobile { mobiles.insert(id) }
        let reseau = enDirect.contains(id) ? direct : self.reseau
        let t: URLSessionDownloadTask
        if let r = try? Data(contentsOf: Self.reprise(id)) {
            t = reseau.downloadTask(withResumeData: r)
            try? FileManager.default.removeItem(at: Self.reprise(id))
        } else {
            var q = URLRequest(url: f.adresse)
            q.allowsCellularAccess = mobiles.contains(id)
            q.allowsExpensiveNetworkAccess = mobiles.contains(id)
            t = reseau.downloadTask(with: q)
            recus[id] = 0
        }
        t.taskDescription = id
        t.countOfBytesClientExpectsToReceive = f.taille
        taches[id] = t
        t.resume()
        poser(id, .cours)
    }

    func pause(_ id: String) {
        guard let t = taches.removeValue(forKey: id) else { return }
        poser(id, .pause)
        t.cancel { d in
            if let d { try? d.write(to: Self.reprise(id)) }
        }
    }

    func supprimer(_ id: String) {
        guard let f = Fiche.de(id) else { return }
        taches.removeValue(forKey: id)?.cancel()
        for u in [Self.chemin(f), Self.recu(id), Self.reprise(id)] { try? FileManager.default.removeItem(at: u) }
        recus[id] = 0
        poser(id, .absent)
    }

    private func poser(_ id: String, _ e: Etat) {
        etats[id] = e
        UserDefaults.standard.set(Int(recus[id] ?? 0), forKey: "recu.\(id)")
        change?()
    }

    /// L'empreinte du fichier doit être exactement celle du modèle choisi.
    private func verifier(_ f: Fiche) {
        poser(f.id, .verif)
        let id = f.id, attendu = f.empreinte, recu = Self.recu(id), final = Self.chemin(f)
        Task.detached(priority: .userInitiated) {
            let ok = Self.empreinte(recu) == attendu
            if ok {
                try? FileManager.default.removeItem(at: final)
                try? FileManager.default.moveItem(at: recu, to: final)
            } else { try? FileManager.default.removeItem(at: recu) }
            let la = FileManager.default.fileExists(atPath: final.path(percentEncoded: false))
            await MainActor.run {
                guard self.etats[id] == .verif else { try? FileManager.default.removeItem(at: final); return }
                if !(ok && la) { self.recus[id] = 0 }
                self.poser(id, ok && la ? .pret : .erreur("Le fichier reçu est abîmé, je l’ai supprimé. Relance le téléchargement."))
            }
        }
    }

    nonisolated private static func empreinte(_ u: URL) -> String {
        guard let h = try? FileHandle(forReadingFrom: u) else { return "" }
        defer { try? h.close() }
        var s = SHA256()
        while autoreleasepool(invoking: {
            guard let d = try? h.read(upToCount: 8 << 20), !d.isEmpty else { return false }
            s.update(data: d)
            return true
        }) {}
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension Modeles: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData n: Int64, totalBytesWritten recu: Int64, totalBytesExpectedToWrite total: Int64) {
        guard let id = t.taskDescription else { return }
        Task { @MainActor in
            guard self.taches[id] === t || self.taches[id] == nil && self.etats[id] == .cours else { return }
            self.recus[id] = recu
            if Date().timeIntervalSince(self.dernierSignal) > 0.5 { self.dernierSignal = Date(); self.poser(id, .cours) }
        }
    }

    // Le fichier disparaît dès le retour de cette fonction : on le range tout de suite.
    nonisolated func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo u: URL) {
        guard let id = t.taskDescription, let f = Fiche.de(id) else { return }
        let code = (t.response as? HTTPURLResponse)?.statusCode ?? 0
        let ok = (200..<300).contains(code)
        if ok {
            try? FileManager.default.removeItem(at: Self.recu(id))
            try? FileManager.default.moveItem(at: u, to: Self.recu(id))
        }
        Task { @MainActor in
            self.taches[id] = nil
            if ok { self.recus[id] = f.taille; self.verifier(f) } else { self.recus[id] = 0; self.poser(id, .erreur("Le téléchargement a été refusé (code \(code)). Réessaie plus tard.")) }
        }
    }

    nonisolated func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        guard let e = e as NSError?, let id = t.taskDescription else { return }
        if e.code == NSURLErrorCancelled { return }     // pause ou suppression demandée
        let d = e.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        if let d { try? d.write(to: Self.reprise(id)) }
        let recu = t.countOfBytesReceived
        Task { @MainActor in
            self.taches[id] = nil
            if recu == 0, d == nil, !self.enDirect.contains(id), [NSURLErrorUnknown, -996, -997].contains(e.code) {
                self.enDirect.insert(id)
                self.etats[id] = .absent
                return self.prendre(id, mobile: self.mobiles.contains(id))
            }
            if d == nil { self.recus[id] = 0 }
            self.poser(id, .erreur(e.code == NSURLErrorNotConnectedToInternet || e.code == NSURLErrorNetworkConnectionLost || e.code == NSURLErrorTimedOut
                ? "La connexion a été coupée. Touche Reprendre." : "Le téléchargement s’est arrêté (\(e.code)). Touche Reprendre."))
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) {
        Task { @MainActor in self.fini?(); self.fini = nil }
    }
}
