import SwiftUI

struct FocusView: View {
    @EnvironmentObject private var store: Store
    #if SCREENTIME
    @EnvironmentObject private var blocker: Blocker
    #endif
    @AppStorage("enfoque.minutes") private var minutes = 25
    @State private var confirmStop = false
    private let presets = [15, 25, 45, 60]

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()
                if let active = store.data.active {
                    running(active)
                } else {
                    setup
                }
                Spacer()
                todayGoal
            }
            .padding(24)
            .navigationTitle("Enfoque")
        }
    }

    private var setup: some View {
        VStack(spacing: 32) {
            VStack(spacing: 4) {
                Text("\(minutes)")
                    .font(.system(size: 88, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("minutos").foregroundStyle(.secondary)
            }
            Picker("Duración", selection: $minutes) {
                ForEach(presets, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper("Ajustar de 5 en 5", value: $minutes, in: 5...180, step: 5)
            Button {
                store.start(minutes: minutes)
            } label: {
                Text(startTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(startDisabled)
            #if SCREENTIME
            Text(blocker.selectedCount == 0
                 ? "Primero elige tus apps en la pestaña Bloqueo."
                 : "Tus apps elegidas se bloquean al instante durante este tiempo, aunque no hayas llegado a tu límite.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            #endif
        }
    }

    private func running(_ active: ActiveSession) -> some View {
        VStack(spacing: 32) {
            TimelineView(.periodic(from: active.start, by: 1)) { context in
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: 1 - active.progress(at: context.date))
                        .stroke(.indigo, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(clock(active.remaining(at: context.date)))
                        .font(.system(size: 56, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .padding(30)
                }
            }
            .frame(width: 260, height: 260)

            #if SCREENTIME
            Text("Apps bloqueadas hasta que termine la sesión.")
                .font(.callout)
                .foregroundStyle(.secondary)
            EmergencyCard()
            #else
            Button("Terminar antes", role: .destructive) { confirmStop = true }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .confirmationDialog(
                    "¿Terminar la sesión?", isPresented: $confirmStop, titleVisibility: .visible
                ) {
                    Button("Terminar", role: .destructive) { store.stop() }
                    Button("Seguir enfocado", role: .cancel) {}
                } message: {
                    Text("Se guardará el tiempo que llevas si es de al menos un minuto.")
                }
            #endif
        }
    }

    private var startDisabled: Bool {
        #if SCREENTIME
        return blocker.selectedCount == 0
        #else
        return false
        #endif
    }

    private var startTitle: String {
        #if SCREENTIME
        return "Bloquear \(minutes) min"
        #else
        return "Empezar"
        #endif
    }

    private var todayGoal: some View {
        let done = store.data.focusMinutes(on: Date(), calendar: .current)
        let goal = store.data.focusGoalMinutes
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hoy")
                Spacer()
                Text("\(done) de \(goal) min").foregroundStyle(.secondary)
            }
            ProgressView(value: Double(min(done, goal)), total: Double(goal))
        }
    }

    private func clock(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded(.up))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
