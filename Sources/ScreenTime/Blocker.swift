#if SCREENTIME
import Combine
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import UserNotifications

@MainActor
final class Blocker: ObservableObject {
    @Published private(set) var authorized = false
    @Published var errorMessage: String?
    @Published var diagnosticMessage: String?
    @Published private(set) var selection: FamilyActivitySelection
    @Published var state: StrictState {
        didSet { if state != oldValue { saveState() } }
    }
    @Published var preventRemoval: Bool {
        didSet { defaults.set(preventRemoval, forKey: Keys.removal) }
    }
    /// Solo se puede cambiar con el bloqueo desactivado.
    @Published var window: FreeWindow {
        didSet {
            if window != oldValue, let data = try? JSONEncoder().encode(window) {
                defaults.set(data, forKey: Keys.window)
            }
        }
    }

    private enum Keys {
        static let selection = "estricto.seleccion"
        static let state = "estricto.estado"
        static let removal = "estricto.noborrar"
        static let window = "estricto.horario"
        static let lockWindow = "estricto.obligado"
        static let oldSelection = "bloqueo.seleccion"
    }

    /// Horario en que las apps se bloquean si o si. Solo se cambia con el bloqueo desactivado.
    @Published var lockWindow: FreeWindow {
        didSet {
            if lockWindow != oldValue, let data = try? JSONEncoder().encode(lockWindow) {
                defaults.set(data, forKey: Keys.lockWindow)
            }
        }
    }

    /// Fin de la sesion de la pestana Enfoque, que bloquea al instante.
    @Published private(set) var focusEnd: Date?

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
        window = saved.data(forKey: Keys.window)
            .flatMap { try? JSONDecoder().decode(FreeWindow.self, from: $0) } ?? FreeWindow()
        lockWindow = saved.data(forKey: Keys.lockWindow)
            .flatMap { try? JSONDecoder().decode(FreeWindow.self, from: $0) } ?? .lockDefault

        // La primera version usaba el almacen sin nombre.
        ManagedSettingsStore().clearAllSettings()

        subscription = AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.authorized = status != .notDetermined && status != .denied
            }

        #if !MONITOR
        if !state.blocking { state.limitMode = false }
        #endif
        if state.blocking { scheduleAll(onlyIfMissing: true) }
    }

    var selectedCount: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }

    #if MONITOR
    let autoRelock = true
    #else
    let autoRelock = false
    #endif

    func inFreeWindow(at date: Date) -> Bool {
        state.blocking && window.contains(date, calendar: .current)
    }

    func inLockWindow(at date: Date) -> Bool {
        state.blocking && lockWindow.contains(date, calendar: .current)
    }

    func focusActive(at date: Date) -> Bool {
        (focusEnd ?? .distantPast) > date
    }

    /// Si en este momento las apps estan (o deberian estar) bloqueadas.
    func isShielding(at now: Date) -> Bool {
        guard selectedCount > 0, !state.emergencyActive(at: now) else { return false }
        if focusActive(at: now) || inLockWindow(at: now) { return true }
        return state.shieldsOn(at: now) && !window.contains(now, calendar: .current)
    }

    private var status: BlockStatus {
        BlockStatus(
            mode: state.blocking ? (state.limitMode ? state.limitMinutes : 0) : -1,
            focusEnd: focusEnd,
            emergencyEnd: state.emergencyEndsAt
        )
    }

    /// La llama la app cuando empieza o termina una sesion de Enfoque.
    func setFocus(end: Date?) {
        guard end != focusEnd else { return }
        focusEnd = end
        if let end, end > Date() { scheduleOneShot(.enfoque, until: end) }
        apply(force: true)
    }

    /// Programa una actividad de prueba: la extension manda una notificacion al empezar
    /// y otra cuando iOS le avisa de 1 minuto de uso hoy.
    func runDiagnostic() async {
        #if MONITOR
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else {
            diagnosticMessage = "Activa las notificaciones de Enfoque en Ajustes para poder hacer la prueba."
            return
        }
        let activity = DeviceActivityCenter()
        activity.stopMonitoring([.prueba])
        let calendar = Calendar.current
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let now = Date()
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: now.addingTimeInterval(-14 * 60)),
            intervalEnd: calendar.dateComponents(parts, from: now.addingTimeInterval(3 * 60)),
            repeats: false
        )
        do {
            try activity.startMonitoring(
                .prueba, during: schedule,
                events: Shield.testEvents(tokens, window: window, lockWindow: lockWindow, status: status)
            )
            diagnosticMessage = "Prueba iniciada. En un minuto deberían llegarte 2 notificaciones. "
                + "Si no llega ninguna, la extensión de bloqueo no se está ejecutando."
        } catch {
            diagnosticMessage = "iOS rechazó la prueba: " + error.localizedDescription
        }
        #endif
    }

    func startEmergency() {
        guard isShielding(at: Date()), state.startEmergency(now: Date()),
              let end = state.emergencyEndsAt else { return }
        scheduleOneShot(.emergencia, until: end)
        Notifier.schedule(id: "emergencia", title: "Terminó el desbloqueo de emergencia",
                          body: autoRelock ? "Tus apps vuelven a estar bloqueadas."
                              : "Abre Enfoque para volver a bloquear tus apps.",
                          at: end)
        apply(force: true)
    }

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

    /// Al abrir la app se vuelve a programar el limite. Como iOS cuenta tambien el uso
    /// anterior, si ya se paso del limite la extension bloquea al momento.
    func resync() {
        #if MONITOR
        guard state.blocking, state.limitMode else { return }
        if #available(iOS 17.4, *) {
            scheduleLimit()
        } else {
            scheduleAll(onlyIfMissing: true)
        }
        #endif
    }

    func refresh() {
        let now = Date()
        var updated = state
        updated.normalize(now: now)
        // La extension bloquea al llegar al limite; la app se entera viendo el bloqueo puesto.
        if updated.limitMode, updated.blocking, updated.phase(at: now) == .counting,
           !window.contains(now, calendar: .current), !focusActive(at: now), !inLockWindow(at: now),
           !updated.emergencyActive(at: now), Shield.isApplied {
            updated.markLimitHit(now: now)
        }
        if updated != state { state = updated }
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
        if state.blocking { scheduleAll() }
        apply(force: true)
    }

    func activate() {
        if !autoRelock { state.limitMode = false }
        guard selectedCount > 0, state.turnOn(now: Date()) else { return }
        scheduleAll()
        apply(force: true)
    }

    func requestBreak() {
        guard state.requestBreak(now: Date()), let ready = state.readyAt else { return }
        Notifier.schedule(id: "espera", title: "Terminó la espera de 67 minutos",
                          body: "Tienes 10 minutos para usarla antes de que vuelva a hacer falta esperar.",
                          at: ready)
    }

    func cancelRequest() {
        state.cancelRequest()
        Notifier.cancel("espera")
    }

    func startBreak() {
        guard state.startBreak(now: Date()), let end = state.breakEndsAt else { return }
        scheduleOneShot(.descanso, until: end)
        Notifier.schedule(id: "descanso", title: "Se terminó el desbloqueo",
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
        #if MONITOR
        DeviceActivityCenter().stopMonitoring(
            DeviceActivityName.allLibre + DeviceActivityName.allLimite
                + DeviceActivityName.allObligado + [.descanso]
        )
        #endif
        apply(force: true)
    }

    private var tokens: ShieldTokens {
        ShieldTokens(apps: selection.applicationTokens, categories: selection.categoryTokens,
                     domains: selection.webDomainTokens, preventRemoval: preventRemoval)
    }

    func apply(force: Bool = false) {
        let on = isShielding(at: Date())
        guard force || on != lastApplied else { return }
        lastApplied = on
        if on { Shield.apply(tokens) } else { Shield.clear() }
    }

    private func saveState() {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Keys.state)
        }
    }

    /// Programa lo que la extension hace sola. Reprogramar reinicia la cuenta de uso de iOS,
    /// por eso al abrir la app solo se hace si falta.
    private func scheduleAll(onlyIfMissing: Bool = false) {
        #if MONITOR
        let center = DeviceActivityCenter()
        let active = center.activities
        let lockMissing = lockWindow.isUsable && !active.contains { $0.isObligado }
        if onlyIfMissing {
            let modeMissing = state.limitMode
                ? !active.contains { $0.isLimite }
                : window.isUsable && !active.contains { $0.isLibre }
            if lockMissing { scheduleLock() }
            if !modeMissing { return }
        } else {
            scheduleLock()
        }
        if state.limitMode {
            center.stopMonitoring(DeviceActivityName.allLibre)
            scheduleLimit()
        } else {
            center.stopMonitoring(DeviceActivityName.allLimite)
            scheduleWindow()
        }
        #endif
    }

    #if MONITOR
    private func parts(_ minute: Int, weekday: Int) -> DateComponents {
        let day = weekday == 0 ? nil : weekday
        if minute >= 1440 { return DateComponents(hour: 23, minute: 59, second: 59, weekday: day) }
        return DateComponents(hour: minute / 60, minute: minute % 60, weekday: day)
    }

    /// Un horario semanal; si aplica todos los dias usa una sola actividad diaria.
    private func scheduleWeekly(_ value: FreeWindow, name: (Int) -> DeviceActivityName) throws {
        let center = DeviceActivityCenter()
        let events = Shield.events(tokens, window: window, lockWindow: lockWindow, status: status)
        let days = value.days.count == 7 ? [0] : value.days.sorted()
        for day in days {
            let endDay = day == 0 ? 0 : (value.wraps ? day % 7 + 1 : day)
            let schedule = DeviceActivitySchedule(
                intervalStart: parts(value.start, weekday: day),
                intervalEnd: parts(value.end, weekday: endDay),
                repeats: true
            )
            try center.startMonitoring(name(day), during: schedule, events: events)
        }
    }
    #endif

    /// Cuenta el uso sumado de las apps elegidas en los tramos fuera del horario libre.
    private func scheduleLimit() {
        #if MONITOR
        let center = DeviceActivityCenter()
        center.stopMonitoring(DeviceActivityName.allLimite)
        guard state.blocking, state.limitMode else { return }
        let events = Shield.limitEvents(tokens, window: window, lockWindow: lockWindow, status: status)
        let perDay = (1...7).map { window.countingSegments(weekday: $0) }
        let sameEveryDay = Set(perDay.map { $0.map { "\($0.lowerBound)-\($0.upperBound)" } }).count == 1
        let days: [(Int, [ClosedRange<Int>])] = sameEveryDay ? [(0, perDay[0])] : (1...7).map { ($0, perDay[$0 - 1]) }
        do {
            for (day, segments) in days {
                for (index, segment) in segments.prefix(2).enumerated() {
                    let schedule = DeviceActivitySchedule(
                        intervalStart: parts(segment.lowerBound, weekday: day),
                        intervalEnd: parts(segment.upperBound, weekday: day),
                        repeats: true
                    )
                    try center.startMonitoring(.limite(day, index), during: schedule, events: events)
                }
            }
        } catch {
            errorMessage = "No se pudo programar el límite diario.\n\n" + error.localizedDescription
        }
        #endif
    }

    /// Programa el horario libre para que el bloqueo se quite y vuelva solo.
    private func scheduleWindow() {
        #if MONITOR
        DeviceActivityCenter().stopMonitoring(DeviceActivityName.allLibre)
        guard state.blocking, window.isUsable else { return }
        do {
            try scheduleWeekly(window, name: DeviceActivityName.libre)
        } catch {
            errorMessage = "No se pudo programar el horario libre. Se aplicará cuando abras la app.\n\n"
                + error.localizedDescription
        }
        #endif
    }

    /// Programa el horario bloqueado para que el bloqueo empiece y termine solo.
    private func scheduleLock() {
        #if MONITOR
        DeviceActivityCenter().stopMonitoring(DeviceActivityName.allObligado)
        guard state.blocking, lockWindow.isUsable else { return }
        do {
            try scheduleWeekly(lockWindow, name: DeviceActivityName.obligado)
        } catch {
            errorMessage = "No se pudo programar el horario bloqueado. Se aplicará cuando abras la app.\n\n"
                + error.localizedDescription
        }
        #endif
    }

    /// Avisa a la extension cuando termina algo puntual para que decida si bloquear.
    private func scheduleOneShot(_ name: DeviceActivityName, until end: Date) {
        #if MONITOR
        let center = DeviceActivityCenter()
        center.stopMonitoring([name])
        let calendar = Calendar.current
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        // iOS exige intervalos de al menos 15 minutos; se adelanta el inicio si hace falta.
        let start = min(Date(), end.addingTimeInterval(-16 * 60))
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: start),
            intervalEnd: calendar.dateComponents(parts, from: end),
            repeats: false
        )
        do {
            try center.startMonitoring(name, during: schedule, events: Shield.events(tokens, window: window, lockWindow: lockWindow, status: status))
        } catch {
            errorMessage = "No se pudo programar el cambio automático del bloqueo. Abre la app "
                + "cuando termine.\n\n" + error.localizedDescription
        }
        #endif
    }
}
#endif
