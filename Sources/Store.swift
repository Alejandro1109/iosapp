import Foundation
import UserNotifications

@MainActor
final class Store: ObservableObject {
    @Published var data: AppData {
        didSet {
            if data != oldValue { save() }
        }
    }

    private static let key = "enfoque.data"
    private static let notificationID = "enfoque.fin"

    init() {
        if let saved = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(AppData.self, from: saved) {
            data = decoded
        } else {
            data = AppData()
        }
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: Self.key)
        }
    }

    func start(minutes: Int) {
        data.start(minutes: minutes, now: Date())
        Task { await scheduleNotification() }
    }

    func stop() {
        data.stop(now: Date())
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }

    func finishIfDue() {
        guard let active = data.active, Date() >= active.end else { return }
        _ = data.finishIfDue(now: Date())
    }

    private func scheduleNotification() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        // La sesion pudo terminar mientras se mostraba el permiso.
        guard granted, let active = data.active else { return }
        let remaining = active.remaining(at: Date())
        guard remaining > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = "Sesión terminada"
        #if SCREENTIME
        content.body = "Abre Enfoque para quitar el bloqueo de la sesión."
        #else
        content.body = "Buen trabajo. Tu tiempo ya quedó registrado."
        #endif
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: remaining, repeats: false)
        let request = UNNotificationRequest(
            identifier: Self.notificationID, content: content, trigger: trigger
        )
        try? await center.add(request)
    }
}
