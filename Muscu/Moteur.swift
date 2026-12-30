import Foundation
import llama

/// Le modèle de langue de Biscoto. Il tourne sur l'appareil avec llama.cpp, sans aucun appel réseau.
/// Tout le travail se fait sur une seule file : un modèle, une réponse à la fois.
final class Moteur: @unchecked Sendable {
    /// La façon dont chaque famille de modèles attend une conversation.
    enum Gabarit: String {
        case chatml, chatmlSansReflexion, gemma, mistral

        func ouverture(_ systeme: String) -> String {
            switch self {
            case .chatml, .chatmlSansReflexion: "<|im_start|>system\n\(systeme)<|im_end|>\n"
            case .gemma: "<|turn>system\n\(systeme)<turn|>\n"
            case .mistral: "[SYSTEM_PROMPT]\(systeme)[/SYSTEM_PROMPT]"
            }
        }
        func tour(_ t: Tour) -> String {
            switch self {
            case .chatml, .chatmlSansReflexion: "<|im_start|>\(t.moi ? "user" : "assistant")\n\(t.texte)<|im_end|>\n"
            case .gemma: "<|turn>\(t.moi ? "user" : "model")\n\(t.texte)<turn|>\n"
            case .mistral: t.moi ? "[INST]\(t.texte)[/INST]" : "\(t.texte)</s>"
            }
        }
        /// Ferme la réponse du modèle avant une nouvelle question.
        var fin: String {
            switch self {
            case .chatml, .chatmlSansReflexion: "<|im_end|>\n"
            case .gemma: "<turn|>\n"
            case .mistral: "</s>"
            }
        }
        var reponse: String {
            switch self {
            case .chatml: "<|im_start|>assistant\n"
            case .chatmlSansReflexion: "<|im_start|>assistant\n<think>\n\n</think>\n\n"
            case .gemma: "<|turn>model\n"
            case .mistral: ""
            }
        }
    }

    struct Tour { let moi: Bool; let texte: String }

    struct Mesure {
        var attente = 0.0       // secondes avant le premier mot
        var vitesse = 0.0       // jetons écrits par seconde
        var lus = 0             // jetons lus pour cette question
        var ecrits = 0
        var choix: Int?         // le changement désigné par le modèle, s'il y en a un
        var chargement = 0.0    // secondes pour ouvrir le modèle, 0 s'il l'était déjà
    }

    enum Souci: Error, CustomStringConvertible {
        case ouverture, tropLong, calcul(Int32), arrete, grammaire
        var description: String {
            switch self {
            case .ouverture: "Le modèle ne s'ouvre pas. Mémoire insuffisante ou fichier abîmé."
            case .tropLong: "La demande est trop longue pour ce modèle."
            case .calcul(let n): "Le calcul a échoué (code \(n))."
            case .arrete: "Arrêté."
            case .grammaire: "Choix impossibles à lire."
            }
        }
    }

    static let contexte: UInt32 = 6144
    private static let lot = 512

    private let file = DispatchQueue(label: "biscoto.moteur", qos: .userInitiated)
    private let verrou = NSLock()
    private var stop = false
    private var modele: OpaquePointer?
    private var ctx: OpaquePointer?
    private var ouvert = ""
    /// L'état du modèle juste après la consigne et le dossier : on le reprend au lieu de tout relire.
    private var socle: (jetons: [llama_token], etat: [UInt8])?
    private var dernier = Date.distantPast

    init() { llama_backend_init() }
    deinit { fermer() }

    // MARK: Commandes, depuis n'importe où

    func arreter() { verrou.withLock { stop = true } }
    private var arret: Bool { verrou.withLock { stop } }

    /// Rend la mémoire. À appeler quand l'app passe derrière ou que l'iPhone manque de place.
    func liberer(attendre: Bool = false) {
        arreter()
        if attendre { file.sync { fermer() } } else { file.async { self.fermer() } }
    }

    /// Rend la mémoire si personne n'a rien demandé depuis `s` secondes.
    func libererSiInactif(depuis s: TimeInterval) {
        file.async { if self.ctx != nil, Date().timeIntervalSince(self.dernier) >= s { self.fermer() } }
    }

    func repondre(chemin: String, gabarit: Gabarit, systeme: String, tours: [Tour], grammaire: String? = nil,
                  ensuite: (question: String, n: Int)? = nil, max: Int = 400, chaleur: Float = 0.3, flux: @escaping @Sendable (String) -> Void) async throws -> (String, Mesure) {
        verrou.withLock { stop = false }
        return try await withCheckedThrowingContinuation { c in
            file.async {
                c.resume(with: Result { try self.ecrire(chemin, gabarit, systeme, tours, grammaire, ensuite, max, chaleur, flux) })
                self.dernier = Date()
            }
        }
    }

    // MARK: Sur la file du moteur

    private func fermer() {
        if let ctx { llama_free(ctx) }
        if let modele { llama_model_free(modele) }
        ctx = nil; modele = nil; ouvert = ""; socle = nil
    }

    private func ouvrir(_ chemin: String) throws {
        if ouvert == chemin, ctx != nil { return }
        fermer()
        var m = llama_model_default_params()
        #if targetEnvironment(simulator) || os(Linux)
        m.n_gpu_layers = 0
        #else
        m.n_gpu_layers = 999
        #endif
        guard let mod = llama_model_load_from_file(chemin, m) else { throw Souci.ouverture }
        var p = llama_context_default_params()
        p.n_ctx = Self.contexte
        p.n_batch = UInt32(Self.lot)
        p.n_ubatch = UInt32(Self.lot)
        p.n_seq_max = 1
        let n = Int32(Swift.max(2, Swift.min(4, ProcessInfo.processInfo.activeProcessorCount - 2)))
        p.n_threads = n
        p.n_threads_batch = n
        guard let c = llama_init_from_model(mod, p) else { llama_model_free(mod); throw Souci.ouverture }
        modele = mod; ctx = c; ouvert = chemin
    }

    /// Les textes du carnet ne doivent jamais pouvoir se faire passer pour des balises du modèle.
    static func sansBalises(_ t: String) -> String {
        t.replacingOccurrences(of: "<|", with: "< ").replacingOccurrences(of: "|>", with: " >")
            .replacingOccurrences(of: "</s>", with: "").replacingOccurrences(of: "<s>", with: "")
            .replacingOccurrences(of: "\\[/?(INST|SYSTEM_PROMPT)\\]", with: "", options: .regularExpression)
    }

    private func jetons(_ voc: OpaquePointer, _ t: String, debut: Bool) -> [llama_token] {
        let n = Int32(t.utf8.count)
        var out = [llama_token](repeating: 0, count: Int(n) + 8)
        let k = llama_tokenize(voc, t, n, &out, Int32(out.count), debut, true)
        return k > 0 ? Array(out.prefix(Int(k))) : []
    }

    /// Fait lire des jetons au modèle, par lots, en restant arrêtable.
    private func lire(_ ctx: OpaquePointer, _ j: [llama_token]) throws {
        var i = 0
        while i < j.count {
            if arret { throw Souci.arrete }
            var l = Array(j[i..<Swift.min(i + Self.lot, j.count)])
            let r = l.withUnsafeMutableBufferPointer { llama_decode(ctx, llama_batch_get_one($0.baseAddress, Int32($0.count))) }
            if r != 0 { throw Souci.calcul(r) }
            i += l.count
        }
    }

    private func ecrire(_ chemin: String, _ g: Gabarit, _ systeme: String, _ tours: [Tour], _ grammaire: String?,
                        _ ensuite: (question: String, n: Int)?, _ max: Int,
                        _ chaleur: Float, _ flux: @Sendable (String) -> Void) throws -> (String, Mesure) {
        var mes = Mesure()
        let t0 = Date()
        let dejaLa = ouvert == chemin && ctx != nil
        try ouvrir(chemin)
        guard let ctx, let modele, let voc = llama_model_get_vocab(modele) else { throw Souci.ouverture }
        if !dejaLa { mes.chargement = Date().timeIntervalSince(t0) }

        let base = jetons(voc, g.ouverture(Self.sansBalises(systeme)), debut: true)
        // Les plus vieux échanges tombent si la place manque.
        var gardes = tours.map { Tour(moi: $0.moi, texte: Self.sansBalises($0.texte)) }
        var suite: [llama_token] = []
        while true {
            suite = jetons(voc, gardes.map(g.tour).joined() + g.reponse, debut: false)
            if base.count + suite.count + max + (ensuite == nil ? 0 : 400) <= Int(llama_n_ctx(ctx)) { break }
            guard gardes.count > 2 else { throw Souci.tropLong }
            gardes.removeFirst(2)
        }

        let mem = llama_get_memory(ctx)
        llama_memory_clear(mem, true)
        var repris = false
        if let s = socle, s.jetons == base {
            repris = s.etat.withUnsafeBufferPointer { llama_state_seq_set_data(ctx, $0.baseAddress, $0.count, 0) } > 0
            if !repris { llama_memory_clear(mem, true) }
        }
        if !repris {
            socle = nil
            try lire(ctx, base)
            mes.lus += base.count
            var e = [UInt8](repeating: 0, count: llama_state_seq_get_size(ctx, 0))
            let n = e.withUnsafeMutableBufferPointer { llama_state_seq_get_data(ctx, $0.baseAddress, $0.count, 0) }
            if n == e.count, n > 0 { socle = (base, e) }
        }
        try lire(ctx, suite)
        mes.lus += suite.count

        // Le choix du mot suivant
        guard let choix = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw Souci.ouverture }
        defer { llama_sampler_free(choix) }
        if let grammaire {
            guard let r = llama_sampler_init_grammar(voc, grammaire, "root") else { throw Souci.grammaire }
            llama_sampler_chain_add(choix, r)
        }
        if chaleur <= 0 {
            llama_sampler_chain_add(choix, llama_sampler_init_greedy())
        } else {
            llama_sampler_chain_add(choix, llama_sampler_init_top_k(40))
            llama_sampler_chain_add(choix, llama_sampler_init_top_p(0.9, 1))
            llama_sampler_chain_add(choix, llama_sampler_init_temp(chaleur))
            llama_sampler_chain_add(choix, llama_sampler_init_dist(UInt32.random(in: 1..<UInt32.max)))
        }

        var octets: [UInt8] = [], texte = "", t1: Date?, envoi = Date.distantPast
        var morceau = [CChar](repeating: 0, count: 256)
        for _ in 0..<max {
            if arret { throw Souci.arrete }
            var j = llama_sampler_sample(choix, ctx, -1)
            if t1 == nil { t1 = Date(); mes.attente = Date().timeIntervalSince(t0) }
            if llama_vocab_is_eog(voc, j) { break }
            mes.ecrits += 1
            let n = llama_token_to_piece(voc, j, &morceau, Int32(morceau.count), 0, false)
            if n > 0 { octets += morceau.prefix(Int(n)).map(UInt8.init(bitPattern:)) }
            // Un accent peut arriver en deux morceaux : on n'affiche que du texte complet.
            if let s = String(bytes: octets, encoding: .utf8) {
                texte = s
                if Date().timeIntervalSince(envoi) > 0.06 { envoi = Date(); flux(texte) }
            }
            let r = withUnsafeMutablePointer(to: &j) { llama_decode(ctx, llama_batch_get_one($0, 1)) }
            if r != 0 { throw Souci.calcul(r) }
            // iPhone chaud : on écrit un peu moins vite au lieu de le pousser.
            #if os(iOS)
            switch ProcessInfo.processInfo.thermalState {
            case .serious: Thread.sleep(forTimeInterval: 0.03)
            case .critical: Thread.sleep(forTimeInterval: 0.12)
            default: break
            }
            #endif
        }
        if let t1, mes.ecrits > 1 { mes.vitesse = Double(mes.ecrits - 1) / Swift.max(0.001, Date().timeIntervalSince(t1)) }
        flux(texte)
        // Le modèle dit lui-même quel changement il vient de conseiller. Il ne peut répondre que par un numéro.
        if let e = ensuite, e.n > 0, e.n < 10, !texte.isEmpty {
            try lire(ctx, jetons(voc, g.fin + g.tour(Tour(moi: true, texte: Self.sansBalises(e.question))) + g.reponse, debut: false))
            guard let un = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { throw Souci.ouverture }
            defer { llama_sampler_free(un) }
            guard let r = llama_sampler_init_grammar(voc, "root ::= [0-\(e.n)]", "root") else { throw Souci.grammaire }
            llama_sampler_chain_add(un, r)
            llama_sampler_chain_add(un, llama_sampler_init_greedy())
            let j = llama_sampler_sample(un, ctx, -1)
            let n = llama_token_to_piece(voc, j, &morceau, Int32(morceau.count), 0, false)
            if n > 0, let k = Int(String(decoding: morceau.prefix(Int(n)).map(UInt8.init(bitPattern:)), as: UTF8.self)), k > 0 { mes.choix = k }
        }
        return (texte.trimmingCharacters(in: .whitespacesAndNewlines), mes)
    }

    // MARK: Choix imposés

    /// Une ligne par case, avec un seul des choix proposés. Le modèle ne peut rien écrire d'autre.
    static func grammaire(cases: [[String]]) -> String {
        func lit(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: " ") + "\""
        }
        let racine = "root ::= " + cases.indices.map { "\"\($0 + 1). \" c\($0 + 1) \"\\n\"" }.joined(separator: " ")
        return ([racine] + cases.enumerated().map { "c\($0 + 1) ::= " + $1.map(lit).joined(separator: " | ") }).joined(separator: "\n")
    }

    static func lignes(_ t: String, cases: [[String]]) -> [String]? {
        let l = t.split(separator: "\n").map(String.init)
        guard l.count >= cases.count else { return nil }
        var out: [String] = []
        for (i, c) in cases.enumerated() {
            let v = String(l[i].dropFirst("\(i + 1). ".count))
            guard c.contains(v) else { return nil }
            out.append(v)
        }
        return out
    }
}
