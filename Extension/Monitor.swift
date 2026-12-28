import DeviceActivity
import Foundation
import ManagedSettings

/// Quita el bloqueo al empezar el horario libre y lo vuelve a poner al terminar
/// el horario libre o un descanso, aunque la app este cerrada.
final class Monitor: DeviceActivityMonitor {
    private let tokensKey = "rebloqueo.tokens"
    private let windowKey = "rebloqueo.horario"

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        let (tokens, window) = load(activity)
        if activity.isLibre, window?.contains(Date(), calendar: .current) ?? true {
            Shield.clear()
        }
        _ = tokens
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity == .descanso || activity.isLibre else { return }
        let (tokens, window) = load(activity)
        // Si un descanso termina dentro del horario libre, todo sigue libre.
        if window?.contains(Date(), calendar: .current) == true { return }
        guard let tokens else { return }
        Shield.apply(tokens)
    }

    /// Lee los datos de los eventos y guarda una copia por si luego no estan disponibles.
    private func load(_ activity: DeviceActivityName) -> (ShieldTokens?, FreeWindow?) {
        let defaults = UserDefaults.standard
        let decoded = Shield.decode(DeviceActivityCenter().events(for: activity))
        if let tokens = decoded.tokens, let data = try? JSONEncoder().encode(tokens) {
            defaults.set(data, forKey: tokensKey)
        }
        if let window = decoded.window {
            defaults.set(window.code, forKey: windowKey)
        }
        let tokens = decoded.tokens ?? defaults.data(forKey: tokensKey)
            .flatMap { try? JSONDecoder().decode(ShieldTokens.self, from: $0) }
        let window = decoded.window ?? defaults.string(forKey: windowKey).flatMap(FreeWindow.init(code:))
        return (tokens, window)
    }
}
