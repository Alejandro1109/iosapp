#if SCREENTIME
import DeviceActivity
import Foundation
import ManagedSettings

extension ManagedSettingsStore.Name {
    static let bloqueo = Self("bloqueo")
}

extension DeviceActivityName {
    static let descanso = Self("descanso")
    static let freePrefix = "libre."
    static func libre(_ weekday: Int) -> Self { Self("\(freePrefix)\(weekday)") }
    static let allLibre = (1...7).map { libre($0) }
    var isLibre: Bool { rawValue.hasPrefix(Self.freePrefix) }
}

extension DeviceActivityEvent.Name {
    static let seleccion = Self("seleccion")
    static let seleccionProtegida = Self("seleccion.protegida")
}

struct ShieldTokens: Codable {
    var apps: Set<ApplicationToken>
    var categories: Set<ActivityCategoryToken>
    var domains: Set<WebDomainToken>
    var preventRemoval: Bool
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

    /// La extension no puede leer los datos de la app, asi que se los pasamos en los eventos.
    static func events(_ tokens: ShieldTokens, window: FreeWindow)
        -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        let event = DeviceActivityEvent(
            applications: tokens.apps,
            categories: tokens.categories,
            webDomains: tokens.domains,
            threshold: DateComponents(hour: 23)
        )
        return [
            tokens.preventRemoval ? .seleccionProtegida : .seleccion: event,
            DeviceActivityEvent.Name(window.code): event,
        ]
    }

    static func decode(_ events: [DeviceActivityEvent.Name: DeviceActivityEvent])
        -> (tokens: ShieldTokens?, window: FreeWindow?) {
        var tokens: ShieldTokens?
        var window: FreeWindow?
        for (name, event) in events {
            if name == .seleccion || name == .seleccionProtegida {
                tokens = ShieldTokens(apps: event.applications, categories: event.categories,
                                      domains: event.webDomains,
                                      preventRemoval: name == .seleccionProtegida)
            } else if let decoded = FreeWindow(code: name.rawValue) {
                window = decoded
            }
        }
        return (tokens, window)
    }
}
#endif
