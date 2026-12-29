import DeviceActivity
import Foundation
import ManagedSettings
import UserNotifications

/// Pone y quita el bloqueo aunque la app este cerrada:
/// - Limite diario: suma el uso de las apps elegidas y las bloquea al llegar al limite.
/// - Horario libre y fin de los desbloqueos temporales.
final class Monitor: DeviceActivityMonitor {
    private let defaults = UserDefaults.standard
    private enum Keys {
        static let tokens = "rebloqueo.tokens"
        static let window = "rebloqueo.horario"
        static let limit = "rebloqueo.limite"
        static let day = "limite.dia"
        static let used = "limite.usado"
        static let hit = "limite.alcanzado"
        static let warned = "limite.avisado"
    }

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        let info = load(activity)
        if activity.isLibre {
            if info.window?.contains(Date(), calendar: .current) ?? true { Shield.clear() }
        } else if activity.isLimite {
            resetIfNewDay()
            if defaults.bool(forKey: Keys.hit), let tokens = info.tokens {
                Shield.apply(tokens)
            } else {
                Shield.clear()
            }
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        let info = load(activity)
        if activity.isLimite {
            // Termina el tramo que cuenta: empieza el horario libre o se acaba el dia.
            Shield.clear()
            return
        }
        guard activity == .descanso || activity.isLibre else { return }
        if info.window?.contains(Date(), calendar: .current) == true { return }
        if (info.limit ?? 0) > 0 {
            resetIfNewDay()
            guard defaults.bool(forKey: Keys.hit) else { return }
        }
        guard let tokens = info.tokens else { return }
        Shield.apply(tokens)
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard activity.isLimite, let minutes = event.usageMinutes else { return }
        let info = load(activity)
        guard let limit = info.limit, limit > 0 else { return }
        resetIfNewDay()

        var used = defaults.dictionary(forKey: Keys.used) as? [String: Int] ?? [:]
        used[activity.rawValue] = max(used[activity.rawValue] ?? 0, minutes)
        defaults.set(used, forKey: Keys.used)
        let total = used.values.reduce(0, +)

        if total >= limit {
            defaults.set(true, forKey: Keys.hit)
            if let tokens = info.tokens { Shield.apply(tokens) }
        } else if limit > 15, limit - total <= 15, !defaults.bool(forKey: Keys.warned) {
            defaults.set(true, forKey: Keys.warned)
            notify(remaining: limit - total)
        }
    }

    private func resetIfNewDay() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        guard defaults.string(forKey: Keys.day) != today else { return }
        defaults.set(today, forKey: Keys.day)
        defaults.removeObject(forKey: Keys.used)
        defaults.set(false, forKey: Keys.hit)
        defaults.set(false, forKey: Keys.warned)
    }

    private func notify(remaining: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Te quedan \(remaining) min"
        content.body = "Cuando se acaben, tus apps se bloquearán hasta mañana."
        content.sound = .default
        UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: "limite.aviso", content: content, trigger: nil))
    }

    /// Lee los datos de los eventos y guarda una copia por si luego no estan disponibles.
    private func load(_ activity: DeviceActivityName) -> ActivityInfo {
        var info = Shield.decode(DeviceActivityCenter().events(for: activity))
        if let tokens = info.tokens, let data = try? JSONEncoder().encode(tokens) {
            defaults.set(data, forKey: Keys.tokens)
        } else {
            info.tokens = defaults.data(forKey: Keys.tokens)
                .flatMap { try? JSONDecoder().decode(ShieldTokens.self, from: $0) }
        }
        if let window = info.window {
            defaults.set(window.code, forKey: Keys.window)
        } else {
            info.window = defaults.string(forKey: Keys.window).flatMap(FreeWindow.init(code:))
        }
        if let limit = info.limit {
            defaults.set(limit, forKey: Keys.limit)
        } else if defaults.object(forKey: Keys.limit) != nil {
            info.limit = defaults.integer(forKey: Keys.limit)
        }
        return info
    }
}
