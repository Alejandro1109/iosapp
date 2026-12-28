#if SCREENTIME
import FamilyControls
import SwiftUI

struct BlockView: View {
    @EnvironmentObject private var blocker: Blocker
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var confirmRequest = false
    @State private var confirmOff = false

    var body: some View {
        NavigationStack {
            Group {
                if blocker.authorized {
                    main
                } else {
                    access
                }
            }
            .navigationTitle("Bloqueo")
            .familyActivityPicker(isPresented: $picking, selection: $draft)
            .onChange(of: picking) { open in
                if !open { blocker.updateSelection(draft) }
            }
        }
    }

    private var access: some View {
        List {
            Section {
                Button("Permitir acceso a Screen Time") {
                    Task { await blocker.requestAccess() }
                }
                if let message = blocker.errorMessage {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            } footer: {
                Text("iOS te pedirá confirmación. Enfoque no puede ver qué apps eliges.")
            }
        }
    }

    private var main: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let phase = blocker.state.phase(at: context.date)
            let free = blocker.inFreeWindow(at: context.date)
            ScrollView {
                VStack(spacing: 24) {
                    if free {
                        freeDial(now: context.date)
                    } else {
                        dial(phase, now: context.date)
                        actions(phase)
                    }
                    if let message = blocker.errorMessage {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                    settings(phase)
                    windowSettings
                }
                .padding(20)
            }
        }
        .confirmationDialog("¿Pedir un descanso?", isPresented: $confirmRequest, titleVisibility: .visible) {
            Button("Empezar la espera de 67 min") { blocker.requestBreak() }
            Button("Seguir bloqueado", role: .cancel) {}
        } message: {
            Text("Durante la espera todo sigue bloqueado. Después tendrás 10 minutos para empezar el descanso.")
        }
        .confirmationDialog("¿Desactivar el bloqueo?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Desactivar", role: .destructive) { blocker.deactivate() }
            Button("Mantenerlo", role: .cancel) {}
        } message: {
            Text("Para volver a activarlo no hay espera, pero para apagarlo otra vez sí.")
        }
    }

    // MARK: - Estado

    private func dial(_ phase: StrictPhase, now: Date) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon(phase))
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(color(phase))
            Text(title(phase, now: now))
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(subtitle(phase, now: now))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28).fill(color(phase).opacity(0.14)))
    }

    private func freeDial(now: Date) -> some View {
        let end = blocker.window.endDate(after: now, calendar: .current)
        return VStack(spacing: 10) {
            Image(systemName: "briefcase.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.blue)
            Text("Horario libre")
                .font(.system(size: 48, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(end.map { "Tus apps están libres hasta las \($0.formatted(date: .omitted, time: .shortened))." }
                 ?? "Tus apps están libres.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28).fill(Color.blue.opacity(0.14)))
    }

    private func icon(_ phase: StrictPhase) -> String {
        switch phase {
        case .free: return "lock.open.fill"
        case .blocked: return "lock.fill"
        case .waiting: return "hourglass"
        case .ready: return "checkmark.circle.fill"
        case .onBreak: return "cup.and.saucer.fill"
        }
    }

    private func color(_ phase: StrictPhase) -> Color {
        switch phase {
        case .free: return .gray
        case .blocked: return .indigo
        case .waiting: return .orange
        case .ready: return .green
        case .onBreak: return .teal
        }
    }

    private func title(_ phase: StrictPhase, now: Date) -> String {
        switch phase {
        case .free: return "Libre"
        case .blocked: return "Bloqueado"
        case .waiting(let until), .onBreak(let until): return clock(until.timeIntervalSince(now))
        case .ready: return "Listo"
        }
    }

    private func subtitle(_ phase: StrictPhase, now: Date) -> String {
        switch phase {
        case .free:
            return "Elige tus apps y activa el bloqueo."
        case .blocked:
            return "Para tomar un descanso tendrás que esperar 67 minutos."
        case .waiting:
            return "Esperando tu descanso. Tus apps siguen bloqueadas."
        case .ready(let until):
            let minutes = Int((until.timeIntervalSince(now) / 60).rounded(.up))
            return "Tienes \(minutes) min para empezar el descanso o desactivar el bloqueo."
        case .onBreak:
            return blocker.autoRelock
                ? "Descanso. El bloqueo vuelve solo al terminar."
                : "Descanso. Al terminar, abre Enfoque para volver a bloquear."
        }
    }

    // MARK: - Acciones

    @ViewBuilder
    private func actions(_ phase: StrictPhase) -> some View {
        switch phase {
        case .free:
            primary("Activar bloqueo") { blocker.activate() }
                .disabled(blocker.selectedCount == 0)
        case .blocked:
            secondary("Pedir descanso") { confirmRequest = true }
        case .waiting:
            secondary("Cancelar espera") { blocker.cancelRequest() }
        case .ready:
            VStack(spacing: 12) {
                Picker("Duración del descanso", selection: $blocker.state.breakMinutes) {
                    ForEach(StrictState.breakOptions, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
                primary("Empezar descanso de \(blocker.state.breakMinutes) min") { blocker.startBreak() }
                Button("Desactivar bloqueo", role: .destructive) { confirmOff = true }
                    .padding(.top, 4)
            }
        case .onBreak:
            secondary("Volver a bloquear ahora") { blocker.endBreakNow() }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    // MARK: - Ajustes

    private func settings(_ phase: StrictPhase) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                draft = blocker.selection
                picking = true
            } label: {
                HStack {
                    Label(blocker.state.blocking ? "Agregar apps y webs" : "Elegir apps y webs",
                          systemImage: "square.grid.2x2")
                    Spacer()
                    Text("\(blocker.selectedCount)").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.primary)

            Divider()

            Toggle("Impedir borrar apps", isOn: $blocker.preventRemoval)
                .disabled(blocker.state.blocking)

            Text(blocker.state.blocking
                 ? "Con el bloqueo activo solo puedes agregar apps, no quitarlas."
                 : "Si lo activas, no podrás borrar apps (ni esta) mientras dure el bloqueo.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    // MARK: - Horario libre

    private static let dayOrder = [2, 3, 4, 5, 6, 7, 1]
    private static let dayLetters = [1: "D", 2: "L", 3: "M", 4: "X", 5: "J", 6: "V", 7: "S"]

    private var windowSettings: some View {
        let locked = blocker.state.blocking
        return VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $blocker.window.enabled) {
                Label("Horario libre", systemImage: "briefcase")
            }
            if blocker.window.enabled {
                DatePicker("Desde", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
                DatePicker("Hasta", selection: timeBinding(\.end), displayedComponents: .hourAndMinute)
                HStack(spacing: 6) {
                    ForEach(Self.dayOrder, id: \.self) { day in
                        let on = blocker.window.days.contains(day)
                        Button {
                            if on { blocker.window.days.remove(day) } else { blocker.window.days.insert(day) }
                        } label: {
                            Text(Self.dayLetters[day] ?? "")
                                .font(.subheadline.bold())
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(on ? Color.indigo : Color(.tertiarySystemFill)))
                                .foregroundStyle(on ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Text(locked
                 ? "Para cambiar el horario primero tienes que desactivar el bloqueo."
                 : (blocker.autoRelock
                    ? "En este horario tus apps se desbloquean solas y al terminar vuelven a bloquearse."
                    : "En este horario tus apps se desbloquean al abrir la app, y se vuelven a bloquear la siguiente vez que la abras."))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .disabled(locked)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    private func timeBinding(_ keyPath: WritableKeyPath<FreeWindow, Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.startOfDay(for: Date())
                    .addingTimeInterval(Double(blocker.window[keyPath: keyPath]) * 60)
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                blocker.window[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
#endif
