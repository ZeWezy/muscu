import Foundation
import FoundationModels

/// Le modèle d'Apple, sur l'appareil. Aucun appel réseau.
@MainActor
final class IA {
    private var tache: Task<String, Error>?
    private let consigne = "The person's locale is fr_FR. Tu es un coach de musculation. Réponds toujours en français."

    static var etat: String {
        let m = SystemLanguageModel.default
        switch m.availability {
        case .available:
            return m.supportsLocale(Locale(identifier: "fr_FR")) ? "ok" : "langue"
        case .unavailable(let raison):
            switch raison {
            case .appleIntelligenceNotEnabled: return "off"
            case .modelNotReady: return "charge"
            case .deviceNotEligible: return "non"
            @unknown default: return "autre"
            }
        }
    }

    func stop() { tache?.cancel(); tache = nil }

    private func lancer(_ f: @escaping @MainActor () async throws -> String) async throws -> String {
        stop()
        let t = Task { try await f() }
        tache = t
        return try await t.value
    }

    /// Une séance : le modèle ne peut répondre que par les choix proposés.
    static func schema(cases: [[String]], reps: [String], repos: [String]) throws -> GenerationSchema {
        typealias D = DynamicGenerationSchema
        var props: [D.Property] = []
        for (i, choix) in cases.enumerated() {
            let exo = D(name: "Exercice\(i + 1)", properties: [
                .init(name: "exercice", schema: D(name: "Choix\(i + 1)", anyOf: choix)),
                .init(name: "series", schema: D(name: "Series\(i + 1)", anyOf: ["2", "3", "4", "5"])),
                .init(name: "reps", schema: D(name: "Reps\(i + 1)", anyOf: reps)),
                .init(name: "repos", description: "secondes", schema: D(name: "Repos\(i + 1)", anyOf: repos)),
            ])
            props.append(.init(name: "exo\(i + 1)", schema: exo))
        }
        props.append(.init(name: "pourquoi", description: "Une phrase courte en français, en tutoyant", schema: D(type: String.self)))
        return try GenerationSchema(root: D(name: "Seance", properties: props), dependencies: [])
    }

    func programme(demande: String, cases: [[String]], reps: [String], repos: [String]) async throws -> String {
        let schema = try Self.schema(cases: cases, reps: reps, repos: repos)
        return try await lancer { [consigne] in
            let s = LanguageModelSession(instructions: consigne)
            let c = try await s.respond(to: demande, schema: schema, options: GenerationOptions(temperature: 0.4)).content
            var exos: [[String: String]] = []
            for i in cases.indices {
                let e = try c.value(GeneratedContent.self, forProperty: "exo\(i + 1)")
                var o: [String: String] = [:]
                for k in ["exercice", "series", "reps", "repos"] { o[k] = try e.value(String.self, forProperty: k) }
                exos.append(o)
            }
            let r: [String: Any] = ["exos": exos, "pourquoi": try c.value(String.self, forProperty: "pourquoi")]
            return String(decoding: try JSONSerialization.data(withJSONObject: r), as: UTF8.self)
        }
    }

    /// Une question au coach, écrite au fil de l'eau. Si la demande est trop longue, la version courte prend le relais.
    func chat(demande: String, court: String, flux: @escaping @MainActor (String) -> Void) async throws -> String {
        try await lancer { [consigne] in
            func un(_ d: String) async throws -> String {
                let s = LanguageModelSession(instructions: consigne)
                var t = ""
                for try await x in s.streamResponse(to: d, options: GenerationOptions(temperature: 0.5, maximumResponseTokens: 400)) {
                    try Task.checkCancellation()
                    t = x.content
                    await flux(t)
                }
                return t
            }
            do { return try await un(demande) } catch is CancellationError { throw CancellationError() } catch {
                try Task.checkCancellation()
                return try await un(court)
            }
        }
    }
}
