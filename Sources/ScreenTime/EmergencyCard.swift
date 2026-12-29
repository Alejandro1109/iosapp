#if SCREENTIME
import SwiftUI

/// Desbloqueo sin espera, una vez por dia.
struct EmergencyCard: View {
    @EnvironmentObject private var blocker: Blocker
    @State private var confirm = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 12) {
                Label("Desbloqueo de emergencia", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                if let end = blocker.state.emergencyEndsAt, blocker.state.emergencyActive(at: now) {
                    Text("Apps desbloqueadas por \(clock(end.timeIntervalSince(now))).")
                        .monospacedDigit()
                } else if blocker.state.emergencyAvailable(at: now) {
                    Stepper(value: $blocker.state.emergencyMinutes, in: StrictState.emergencyRange) {
                        Text("Duración: **\(blocker.state.clampedEmergencyMinutes) min**")
                    }
                    Button {
                        confirm = true
                    } label: {
                        Text("Usar emergencia").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .controlSize(.large)
                    Text("Sin espera, pero solo una vez al día.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Ya usaste tu desbloqueo de emergencia hoy. Vuelve a estar disponible mañana.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.orange.opacity(0.12)))
        }
        .confirmationDialog("¿Usar el desbloqueo de emergencia?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Desbloquear \(blocker.state.clampedEmergencyMinutes) min") { blocker.startEmergency() }
            Button("Mejor no", role: .cancel) {}
        } message: {
            Text("Solo puedes usarlo una vez al día. Al terminar, tus apps se vuelven a bloquear.")
        }
    }

    private func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
#endif
