import Foundation

/// Le carnet : un seul fichier, visible dans l'app Fichiers (Sur mon iPhone > Biscoto).
enum Carnet {
    private static let dossier = URL.documentsDirectory
    static let fichier = dossier.appending(path: "muscu.json")
    static let avant = dossier.appending(path: "muscu-avant.json")

    static func lire() -> String? {
        for f in [fichier, avant] {
            if let d = try? Data(contentsOf: f), (try? JSONSerialization.jsonObject(with: d)) is [String: Any] {
                return String(data: d, encoding: .utf8)
            }
        }
        return nil
    }

    /// Une copie de la dernière version lisible, faite à chaque ouverture.
    static func copier() {
        guard let d = try? Data(contentsOf: fichier), (try? JSONSerialization.jsonObject(with: d)) != nil else { return }
        try? d.write(to: avant, options: .atomic)
    }

    static func ecrire(_ json: String) throws {
        try Data(json.utf8).write(to: fichier, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func effacer() {
        for f in [fichier, avant] { try? FileManager.default.removeItem(at: f) }
    }
}
