import DeviceActivity
import Foundation
import ManagedSettings
import UserNotifications

/// Pone y quita el bloqueo aunque la app este cerrada: limite diario sumado,
/// horario libre, bloqueo inmediato y fin de desbloqueos (temporal o de emergencia).
final class Monitor: DeviceActivityMonitor {
    private let defaults = UserDefaults.standard
    private enum Keys {
        static let tokens = "rebloqueo.tokens"
        static let window = "rebloqueo.horario"
        static let lockWindow = "rebloqueo.obligado"
        static let mode = "rebloqueo.modo"
        static let focusEnd = "rebloqueo.enfoque"
        static let emergencyEnd = "rebloqueo.emergencia"
        static let day = "limite.dia"
        static let used = "limite.usado"
        static let hit = "limite.alcanzado"
        static let warned = "limite.avisado"
    }

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        let info = load(activity)
        if activity == .prueba {
            let count = info.tokens.map { $0.apps.count + $0.categories.count + $0.domains.count } ?? 0
            post(id: "prueba.inicio", title: "Prueba 1: la extensión funciona",
                 body: count > 0 ? "Recibió tus \(count) apps y webs elegidas."
                     : "Pero no recibió tus apps elegidas.")
            return
        }
        if activity.isLimite { resetIfNewDay() }
        // Al empezar un desbloqueo la app ya quito el bloqueo.
        guard activity != .descanso, activity != .emergencia else { return }
        update(info)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity != .prueba else { return }
        let info = load(activity)
        if activity.isLimite {
            // Termina un tramo que cuenta: empieza el horario libre o se acaba el dia.
            let now = Date()
            if !emergencyActive(now), focusActive(now) || inLockWindow(info, now) { return }
            Shield.clear()
            return
        }
        update(info)
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        if activity == .prueba {
            post(id: "prueba.uso", title: "Prueba 2: iOS detectó tu uso",
                 body: "El aviso de tiempo usado llega bien a la extensión.")
            return
        }
        guard activity.isLimite, let minutes = event.usageMinutes else { return }
        let info = load(activity)
        let limit = defaults.integer(forKey: Keys.mode)
        guard limit > 0 else { return }
        resetIfNewDay()

        var used = defaults.dictionary(forKey: Keys.used) as? [String: Int] ?? [:]
        used[activity.rawValue] = max(used[activity.rawValue] ?? 0, minutes)
        defaults.set(used, forKey: Keys.used)
        let total = used.values.reduce(0, +)

        if total >= limit {
            defaults.set(true, forKey: Keys.hit)
            update(info)
        } else if limit > 15, limit - total <= 15, !defaults.bool(forKey: Keys.warned) {
            defaults.set(true, forKey: Keys.warned)
            notify(remaining: limit - total)
        }
    }

    private func focusActive(_ now: Date) -> Bool {
        defaults.double(forKey: Keys.focusEnd) > now.timeIntervalSince1970
    }

    private func emergencyActive(_ now: Date) -> Bool {
        defaults.double(forKey: Keys.emergencyEnd) > now.timeIntervalSince1970
    }

    private func currentMode() -> Int {
        defaults.object(forKey: Keys.mode) == nil ? -1 : defaults.integer(forKey: Keys.mode)
    }

    /// Horario bloqueado si o si: solo cuenta con el bloqueo activado.
    private func inLockWindow(_ info: ActivityInfo, _ now: Date) -> Bool {
        currentMode() >= 0 && info.lockWindow?.contains(now, calendar: .current) == true
    }

    private func shouldBlock(_ info: ActivityInfo, now: Date) -> Bool {
        if emergencyActive(now) { return false }
        if focusActive(now) { return true }
        if inLockWindow(info, now) { return true }
        let mode = currentMode()
        guard mode >= 0 else { return false }
        if info.window?.contains(now, calendar: .current) == true { return false }
        if mode == 0 { return true }
        resetIfNewDay()
        return defaults.bool(forKey: Keys.hit)
    }

    private func update(_ info: ActivityInfo) {
        if shouldBlock(info, now: Date()), let tokens = info.tokens {
            Shield.apply(tokens)
        } else {
            Shield.clear()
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
        post(id: "limite.aviso", title: "Te quedan \(remaining) min",
             body: "Cuando se acaben, tus apps se bloquearán hasta mañana.")
    }

    private func post(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Lee los datos de los eventos y guarda una copia por si luego no estan disponibles.
    /// Se queda con el estado mas reciente que le haya mandado la app.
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
            info.window = defaults.string(forKey: Keys.window).flatMap { FreeWindow(code: $0) }
        }
        if let lock = info.lockWindow {
            defaults.set(lock.code(prefix: "obl"), forKey: Keys.lockWindow)
        } else {
            info.lockWindow = defaults.string(forKey: Keys.lockWindow).flatMap { FreeWindow(code: $0, prefix: "obl") }
        }
        if let status = info.status {
            defaults.set(status.mode, forKey: Keys.mode)
            if let end = status.focusEnd?.timeIntervalSince1970, end > defaults.double(forKey: Keys.focusEnd) {
                defaults.set(end, forKey: Keys.focusEnd)
            }
            if let end = status.emergencyEnd?.timeIntervalSince1970, end > defaults.double(forKey: Keys.emergencyEnd) {
                defaults.set(end, forKey: Keys.emergencyEnd)
            }
        }
        return info
    }
}
