#if SCREENTIME
import Combine
import FamilyControls
import Foundation
import ManagedSettings

@MainActor
final class Blocker: ObservableObject {
    @Published private(set) var authorized = false
    @Published var errorMessage: String?
    @Published var selection: FamilyActivitySelection {
        didSet { saveSelection(); apply() }
    }
    @Published var manualBlock: Bool {
        didSet { defaults.set(manualBlock, forKey: "bloqueo.manual"); apply() }
    }
    @Published var blockDuringFocus: Bool {
        didSet { defaults.set(blockDuringFocus, forKey: "bloqueo.enfoque"); apply() }
    }
    /// Empieza en nil para no quitar un bloqueo vigente antes de leer la sesion guardada.
    @Published var focusActive: Bool? {
        didSet {
            if focusActive != oldValue { apply() }
        }
    }

    private let defaults = UserDefaults.standard
    private let settings = ManagedSettingsStore()
    private var subscription: AnyCancellable?

    init() {
        let saved = UserDefaults.standard
        if let data = saved.data(forKey: "bloqueo.seleccion"),
           let decoded = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            selection = decoded
        } else {
            selection = FamilyActivitySelection()
        }
        manualBlock = saved.bool(forKey: "bloqueo.manual")
        blockDuringFocus = saved.object(forKey: "bloqueo.enfoque") as? Bool ?? true

        subscription = AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.authorized = status != .notDetermined && status != .denied
            }
    }

    var selectedCount: Int {
        selection.applicationTokens.count
            + selection.categoryTokens.count
            + selection.webDomainTokens.count
    }

    var isBlocking: Bool {
        selectedCount > 0 && (manualBlock || (blockDuringFocus && focusActive == true))
    }

    func requestAccess() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            errorMessage = nil
            apply()
        } catch {
            errorMessage = "No se pudo activar Screen Time. Si acabas de instalar la app, es "
                + "probable que el certificado no incluya el permiso Family Controls.\n\n"
                + error.localizedDescription
        }
    }

    private func saveSelection() {
        if let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: "bloqueo.seleccion")
        }
    }

    private func apply() {
        guard focusActive != nil else { return }
        guard isBlocking else {
            settings.clearAllSettings()
            return
        }
        settings.shield.applications = selection.applicationTokens
        settings.shield.applicationCategories = .specific(selection.categoryTokens)
        settings.shield.webDomains = selection.webDomainTokens
        settings.shield.webDomainCategories = .specific(selection.categoryTokens)
    }
}
#endif
