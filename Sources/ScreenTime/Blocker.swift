#if SCREENTIME
import Combine
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

@MainActor
final class Blocker: ObservableObject {
    @Published private(set) var authorized = false
    @Published var errorMessage: String?
    @Published private(set) var selection: FamilyActivitySelection
    @Published var state: StrictState {
        didSet { if state != oldValue { saveState() } }
    }
    @Published var preventRemoval: Bool {
        didSet { defaults.set(preventRemoval, forKey: Keys.removal) }
    }

    private enum Keys {
        static let selection = "estricto.seleccion"
        static let state = "estricto.estado"
        static let removal = "estricto.noborrar"
        static let oldSelection = "bloqueo.seleccion"
    }

    private let defaults = UserDefaults.standard
    private var lastApplied: Bool?
    private var subscription: AnyCancellable?

    init() {
        let saved = UserDefaults.standard
        let data = saved.data(forKey: Keys.selection) ?? saved.data(forKey: Keys.oldSelection)
        selection = data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
            ?? FamilyActivitySelection()
        state = saved.data(forKey: Keys.state)
            .flatMap { try? JSONDecoder().decode(StrictState.self, from: $0) } ?? StrictState()
        preventRemoval = saved.bool(forKey: Keys.removal)

        // La version anterior usaba el almacen sin nombre.
        ManagedSettingsStore().clearAllSettings()

        subscription = AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.authorized = status != .notDetermined && status != .denied
            }
    }

    var selectedCount: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }

    #if MONITOR
    let autoRelock = true
    #else
    let autoRelock = false
    #endif

    func requestAccess() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            errorMessage = nil
            refresh()
        } catch {
            errorMessage = "No se pudo activar Screen Time. Revisa que el certificado incluya "
                + "Family Controls.\n\n" + error.localizedDescription
        }
    }

    func refresh() {
        var updated = state
        if updated.normalize(now: Date()) { state = updated }
        apply()
    }

    /// Mientras el bloqueo esta activo solo se pueden agregar apps.
    func updateSelection(_ new: FamilyActivitySelection) {
        if state.blocking {
            var merged = selection
            merged.applicationTokens.formUnion(new.applicationTokens)
            merged.categoryTokens.formUnion(new.categoryTokens)
            merged.webDomainTokens.formUnion(new.webDomainTokens)
            selection = merged
        } else {
            selection = new
        }
        if let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: Keys.selection)
        }
        apply(force: true)
    }

    func activate() {
        guard selectedCount > 0, state.turnOn(now: Date()) else { return }
        apply(force: true)
    }

    func requestBreak() {
        guard state.requestBreak(now: Date()), let ready = state.readyAt else { return }
        Notifier.schedule(id: "espera", title: "Ya puedes tomar tu descanso",
                          body: "Tienes 10 minutos para empezarlo antes de que vuelva a hacer falta esperar.",
                          at: ready)
    }

    func cancelRequest() {
        state.cancelRequest()
        Notifier.cancel("espera")
    }

    func startBreak() {
        guard state.startBreak(now: Date()), let end = state.breakEndsAt else { return }
        scheduleRelock(until: end)
        Notifier.schedule(id: "descanso", title: "Se terminó tu descanso",
                          body: autoRelock ? "Tus apps vuelven a estar bloqueadas."
                              : "Abre Enfoque para volver a bloquear tus apps.",
                          at: end)
        apply(force: true)
    }

    func endBreakNow() {
        guard state.endBreakNow(now: Date()) else { return }
        Notifier.cancel("descanso")
        #if MONITOR
        DeviceActivityCenter().stopMonitoring([.descanso])
        #endif
        apply(force: true)
    }

    func deactivate() {
        guard state.turnOff(now: Date()) else { return }
        Notifier.cancel("espera")
        apply(force: true)
    }

    private var tokens: ShieldTokens {
        ShieldTokens(apps: selection.applicationTokens, categories: selection.categoryTokens,
                     domains: selection.webDomainTokens, preventRemoval: preventRemoval)
    }

    func apply(force: Bool = false) {
        let on = state.shieldsOn(at: Date()) && selectedCount > 0
        guard force || on != lastApplied else { return }
        lastApplied = on
        if on { Shield.apply(tokens) } else { Shield.clear() }
    }

    private func saveState() {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Keys.state)
        }
    }

    private func scheduleRelock(until end: Date) {
        #if MONITOR
        let center = DeviceActivityCenter()
        center.stopMonitoring([.descanso])
        let calendar = Calendar.current
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        // iOS exige intervalos de al menos 15 minutos; se adelanta el inicio si hace falta.
        let start = min(Date(), end.addingTimeInterval(-16 * 60))
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: start),
            intervalEnd: calendar.dateComponents(parts, from: end),
            repeats: false
        )
        let event = DeviceActivityEvent(
            applications: selection.applicationTokens,
            categories: selection.categoryTokens,
            webDomains: selection.webDomainTokens,
            threshold: DateComponents(hour: 23)
        )
        do {
            try center.startMonitoring(
                .descanso, during: schedule,
                events: [preventRemoval ? .seleccionProtegida : .seleccion: event]
            )
        } catch {
            errorMessage = "No se pudo programar el bloqueo automático. Abre la app al terminar "
                + "el descanso.\n\n" + error.localizedDescription
        }
        #endif
    }
}
#endif
