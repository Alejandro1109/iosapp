import DeviceActivity
import Foundation
import ManagedSettings

/// Vuelve a bloquear las apps cuando termina el descanso, aunque la app este cerrada.
final class Monitor: DeviceActivityMonitor {
    private let key = "rebloqueo.tokens"

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        guard activity == .descanso, let tokens = tokensFromEvents(activity),
              let data = try? JSONEncoder().encode(tokens) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity == .descanso else { return }
        let saved = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(ShieldTokens.self, from: $0) }
        guard let tokens = tokensFromEvents(activity) ?? saved else { return }
        Shield.apply(tokens)
    }

    private func tokensFromEvents(_ activity: DeviceActivityName) -> ShieldTokens? {
        let events = DeviceActivityCenter().events(for: activity)
        if let event = events[.seleccionProtegida] {
            return ShieldTokens(apps: event.applications, categories: event.categories,
                                domains: event.webDomains, preventRemoval: true)
        }
        if let event = events[.seleccion] {
            return ShieldTokens(apps: event.applications, categories: event.categories,
                                domains: event.webDomains, preventRemoval: false)
        }
        return nil
    }
}
