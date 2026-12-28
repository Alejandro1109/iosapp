#if SCREENTIME
import DeviceActivity
import ManagedSettings

extension ManagedSettingsStore.Name {
    static let bloqueo = Self("bloqueo")
}

extension DeviceActivityName {
    static let descanso = Self("descanso")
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
}
#endif
