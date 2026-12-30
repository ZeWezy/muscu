import UserNotifications

/// Un rappel par semaine, posé sur l'iPhone. Rien ne passe par un serveur.
struct Rappel: Sendable {
    let id: String, titre: String, texte: String
    let jour: Int, h: Int, m: Int

    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let titre = d["titre"] as? String,
              let jour = d["jour"] as? Int, (1...7).contains(jour),
              let h = d["h"] as? Int, (0...23).contains(h),
              let m = d["m"] as? Int, (0...59).contains(m) else { return nil }
        self.id = id
        self.titre = titre
        self.texte = d["texte"] as? String ?? ""
        self.jour = jour
        self.h = h
        self.m = m
    }

    /// Remplace tous les rappels. Une liste vide les enlève sans rien demander.
    @MainActor static func programmer(_ l: [Rappel]) async -> Bool {
        let c = UNUserNotificationCenter.current()
        c.removeAllPendingNotificationRequests()
        if l.isEmpty { return true }
        guard (try? await c.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        for r in l {
            let n = UNMutableNotificationContent()
            n.title = r.titre
            n.body = r.texte
            n.sound = .default
            let quand = DateComponents(hour: r.h, minute: r.m, weekday: r.jour)
            do { try await c.add(UNNotificationRequest(identifier: r.id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: quand, repeats: true))) } catch { return false }
        }
        return true
    }
}
