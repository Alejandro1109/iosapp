#if SCREENTIME
import DeviceActivity
import Foundation
import ManagedSettings

extension ManagedSettingsStore.Name {
    static let bloqueo = Self("bloqueo")
}

extension DeviceActivityName {
    static let descanso = Self("descanso")
    static let enfoque = Self("enfoque")
    static let emergencia = Self("emergencia")
    static let prueba = Self("prueba")
    /// weekday 0 = todos los dias con una sola actividad.
    static func libre(_ weekday: Int) -> Self { Self("libre.\(weekday)") }
    static func obligado(_ weekday: Int) -> Self { Self("obligado.\(weekday)") }
    static func limite(_ weekday: Int, _ segment: Int) -> Self { Self("limite.\(weekday).\(segment)") }
    static let allLibre = (0...7).map { libre($0) }
    static let allObligado = (0...7).map { obligado($0) }
    static let allLimite = (0...7).flatMap { day in (0...1).map { limite(day, $0) } }
    var isLibre: Bool { rawValue.hasPrefix("libre.") }
    var isObligado: Bool { rawValue.hasPrefix("obligado.") }
    var isLimite: Bool { rawValue.hasPrefix("limite.") }
}

extension DeviceActivityEvent.Name {
    static let seleccion = Self("seleccion")
    static let seleccionProtegida = Self("seleccion.protegida")
    static func uso(_ minutes: Int) -> Self { Self("uso.\(minutes)") }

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

/// Lo que la extension necesita saber de la app para decidir si bloquear.
struct BlockStatus: Equatable {
    /// -1: bloqueo apagado; 0: bloquear siempre; >0: minutos del limite diario.
    var mode: Int
    var focusEnd: Date?
    var emergencyEnd: Date?

    var code: String {
        "estado|\(mode)|\(Int(focusEnd?.timeIntervalSince1970 ?? 0))|\(Int(emergencyEnd?.timeIntervalSince1970 ?? 0))"
    }

    init(mode: Int, focusEnd: Date?, emergencyEnd: Date?) {
        self.mode = mode
        self.focusEnd = focusEnd
        self.emergencyEnd = emergencyEnd
    }

    init?(code: String) {
        let parts = code.split(separator: "|").map(String.init)
        guard parts.count == 4, parts[0] == "estado", let mode = Int(parts[1]),
              let focus = Double(parts[2]), let emergency = Double(parts[3]) else { return nil }
        self.mode = mode
        focusEnd = focus > 0 ? Date(timeIntervalSince1970: focus) : nil
        emergencyEnd = emergency > 0 ? Date(timeIntervalSince1970: emergency) : nil
    }
}

struct ActivityInfo {
    var tokens: ShieldTokens?
    var window: FreeWindow?
    var lockWindow: FreeWindow?
    var status: BlockStatus?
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

    /// `includingPast`: cuenta tambien el uso del tramo anterior a programar el aviso,
    /// asi coincide con el contador aunque se haya activado o reprogramado a mitad del dia.
    private static func event(_ tokens: ShieldTokens, minutes: Int, includingPast: Bool = false) -> DeviceActivityEvent {
        let threshold = DateComponents(hour: minutes / 60, minute: minutes % 60)
        if includingPast, #available(iOS 17.4, *) {
            return DeviceActivityEvent(
                applications: tokens.apps,
                categories: tokens.categories,
                webDomains: tokens.domains,
                threshold: threshold,
                includesPastActivity: true
            )
        }
        return DeviceActivityEvent(
            applications: tokens.apps,
            categories: tokens.categories,
            webDomains: tokens.domains,
            threshold: threshold
        )
    }

    /// La extension no puede leer los datos de la app, asi que se los pasamos en los eventos.
    static func events(_ tokens: ShieldTokens, window: FreeWindow, lockWindow: FreeWindow, status: BlockStatus)
        -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        let info = event(tokens, minutes: 23 * 60)
        return [
            tokens.preventRemoval ? .seleccionProtegida : .seleccion: info,
            DeviceActivityEvent.Name(window.code): info,
            DeviceActivityEvent.Name(lockWindow.code(prefix: "obl")): info,
            DeviceActivityEvent.Name(status.code): info,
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

    /// Para el diagnostico: avisa en cuanto haya 1 minuto de uso hoy.
    static func testEvents(_ tokens: ShieldTokens, window: FreeWindow, lockWindow: FreeWindow, status: BlockStatus)
        -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        var result = events(tokens, window: window, lockWindow: lockWindow, status: status)
        result[.uso(1)] = event(tokens, minutes: 1, includingPast: true)
        return result
    }

    static func limitEvents(_ tokens: ShieldTokens, window: FreeWindow, lockWindow: FreeWindow, status: BlockStatus)
        -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        var result = events(tokens, window: window, lockWindow: lockWindow, status: status)
        for minutes in usageThresholds(limit: max(status.mode, 1)) {
            result[.uso(minutes)] = event(tokens, minutes: minutes, includingPast: true)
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
            } else if let status = BlockStatus(code: name.rawValue) {
                info.status = status
            } else if let window = FreeWindow(code: name.rawValue) {
                info.window = window
            } else if let lock = FreeWindow(code: name.rawValue, prefix: "obl") {
                info.lockWindow = lock
            }
        }
        return info
    }
}
#endif
