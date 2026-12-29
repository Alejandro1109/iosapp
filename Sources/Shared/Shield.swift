#if SCREENTIME
import DeviceActivity
import Foundation
import ManagedSettings

extension ManagedSettingsStore.Name {
    static let bloqueo = Self("bloqueo")
}

extension DeviceActivityName {
    static let descanso = Self("descanso")
    static func libre(_ weekday: Int) -> Self { Self("libre.\(weekday)") }
    static func limite(_ weekday: Int, _ segment: Int) -> Self { Self("limite.\(weekday).\(segment)") }
    static let allLibre = (1...7).map { libre($0) }
    static let allLimite = (1...7).flatMap { day in (0...1).map { limite(day, $0) } }
    var isLibre: Bool { rawValue.hasPrefix("libre.") }
    var isLimite: Bool { rawValue.hasPrefix("limite.") }
}

extension DeviceActivityEvent.Name {
    static let seleccion = Self("seleccion")
    static let seleccionProtegida = Self("seleccion.protegida")
    static func uso(_ minutes: Int) -> Self { Self("uso.\(minutes)") }
    static func modo(_ limit: Int) -> Self { Self("modo|\(limit)") }

    var usageMinutes: Int? {
        rawValue.hasPrefix("uso.") ? Int(rawValue.dropFirst(4)) : nil
    }
}

struct ShieldTokens: Codable {
    var apps: Set<ApplicationToken>
    var categories: Set<ActivityCategoryToken>
    var domains: Set<WebDomainToken>
    var preventRemoval: Bool
}

struct ActivityInfo {
    var tokens: ShieldTokens?
    var window: FreeWindow?
    /// Minutos del limite diario; 0 en el modo "bloquear siempre".
    var limit: Int?
}

/// Lo usan la app y la extension, que comparten el mismo almacen con nombre.
enum Shield {
    static func apply(_ tokens: ShieldTokens) {
        let store = ManagedSettingsStore(named: .bloqueo)
        store.shield.applications = tokens.apps.isEmpty ? nil : tokens.apps
        store.shield.applicationCategories = tokens.categories.isEmpty ? nil : .specific(tokens.categories)
        store.shield.webDomains = tokens.domains.isEmpty ? nil : tokens.domains
        store.shield.webDomainCategories = tokens.categories.isEmpty ? nil : .specific(tokens.categories)
        store.application.denyAppRemoval = tokens.preventRemoval ? true : nil
    }

    static func clear() {
        ManagedSettingsStore(named: .bloqueo).clearAllSettings()
    }

    static var isApplied: Bool {
        let shield = ManagedSettingsStore(named: .bloqueo).shield
        return shield.applications != nil || shield.applicationCategories != nil || shield.webDomains != nil
    }

    private static func event(_ tokens: ShieldTokens, minutes: Int) -> DeviceActivityEvent {
        DeviceActivityEvent(
            applications: tokens.apps,
            categories: tokens.categories,
            webDomains: tokens.domains,
            threshold: DateComponents(hour: minutes / 60, minute: minutes % 60)
        )
    }

    /// La extension no puede leer los datos de la app, asi que se los pasamos en los eventos.
    static func events(_ tokens: ShieldTokens, window: FreeWindow, limit: Int)
        -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        let info = event(tokens, minutes: 23 * 60)
        return [
            tokens.preventRemoval ? .seleccionProtegida : .seleccion: info,
            DeviceActivityEvent.Name(window.code): info,
            .modo(limit): info,
        ]
    }

    /// Umbrales de uso sumado. Hay varios para poder sumar tramos separados por el horario libre.
    static func usageThresholds(limit: Int) -> [Int] {
        let step = limit <= 120 ? 5 : ((limit / 30 + 4) / 5) * 5
        var values = Set(stride(from: step, to: limit, by: step))
        values.insert(limit)
        if limit > 15 { values.insert(limit - 15) }
        return values.sorted()
    }

    static func limitEvents(_ tokens: ShieldTokens, window: FreeWindow, limit: Int)
        -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        var result = events(tokens, window: window, limit: limit)
        for minutes in usageThresholds(limit: limit) {
            result[.uso(minutes)] = event(tokens, minutes: minutes)
        }
        return result
    }

    static func decode(_ events: [DeviceActivityEvent.Name: DeviceActivityEvent]) -> ActivityInfo {
        var info = ActivityInfo()
        for (name, event) in events {
            if name == .seleccion || name == .seleccionProtegida {
                info.tokens = ShieldTokens(apps: event.applications, categories: event.categories,
                                           domains: event.webDomains,
                                           preventRemoval: name == .seleccionProtegida)
            } else if name.rawValue.hasPrefix("modo|") {
                info.limit = Int(name.rawValue.dropFirst(5))
            } else if let window = FreeWindow(code: name.rawValue) {
                info.window = window
            }
        }
        return info
    }
}
#endif
