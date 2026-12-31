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
            let now = context.date
            ScrollView {
                VStack(spacing: 24) {
                    if let end = blocker.state.emergencyEndsAt, blocker.state.emergencyActive(at: now) {
                        banner(icon: "exclamationmark.triangle.fill", color: .orange, title: "Emergencia",
                               text: "Apps desbloqueadas por \(clock(end.timeIntervalSince(now))).")
                    } else if let end = blocker.focusEnd, blocker.focusActive(at: now) {
                        banner(icon: "timer", color: .indigo, title: clock(end.timeIntervalSince(now)),
                               text: "Bloqueo inmediato de la pestaña Enfoque.")
                    } else if blocker.inLockWindow(at: now) {
                        banner(icon: "sunrise.fill", color: .purple, title: "Horario bloqueado",
                               text: lockText(now: now))
                    } else if blocker.inFreeWindow(at: now) {
                        freeDial(now: now)
                    } else {
                        dial(phase, now: now)
                        actions(phase)
                    }
                    #if MONITOR
                    if blocker.state.blocking, blocker.state.limitMode, blocker.selectedCount > 0 {
                        UsageMeter()
                    }
                    #endif
                    if blocker.isShielding(at: now) || blocker.state.emergencyActive(at: now) {
                        EmergencyCard()
                    }
                    if let message = blocker.errorMessage {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                    settings(phase)
                    windowCard(\.lockWindow, title: "Horario bloqueado", icon: "sunrise",
                               text: "En este horario tus apps se bloquean sí o sí. Solo funciona la emergencia.")
                    #if MONITOR
                    diagnostic
                    #endif
                    windowCard(\.window, title: "Horario libre", icon: "briefcase",
                               text: blocker.autoRelock
                                   ? "En este horario tus apps están libres y el tiempo que las uses no se suma al límite."
                                   : "En este horario tus apps se desbloquean al abrir la app.")
                }
                .padding(20)
            }
        }
        .confirmationDialog(requestTitle, isPresented: $confirmRequest, titleVisibility: .visible) {
            Button("Empezar la espera de 67 min") { blocker.requestBreak() }
            Button("Mejor no", role: .cancel) {}
        } message: {
            Text(requestMessage)
        }
        .confirmationDialog("¿Desactivar el bloqueo?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Desactivar", role: .destructive) { blocker.deactivate() }
            Button("Mantenerlo", role: .cancel) {}
        } message: {
            Text("Para volver a activarlo no hay espera, pero para apagarlo otra vez sí.")
        }
    }

    private var unlockable: Bool { blocker.state.canUnlock(at: Date()) }

    private var requestTitle: String {
        unlockable ? "¿Desbloquear tus apps?" : "¿Desactivar el bloqueo?"
    }

    private var requestMessage: String {
        unlockable
            ? "Primero tienes que esperar 67 minutos, con todo bloqueado. Después tendrás 10 minutos para desbloquear tus apps de 1 a 15 minutos."
            : "Primero tienes que esperar 67 minutos. Después tendrás 10 minutos para desactivarlo."
    }

    private func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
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

    private func banner(icon: String, color: Color, title: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28).fill(color.opacity(0.14)))
    }

    private var diagnostic: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Task { await blocker.runDiagnostic() }
            } label: {
                Label("Probar bloqueo automático", systemImage: "stethoscope")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Text(blocker.diagnosticMessage
                 ?? "Comprueba si la extensión que bloquea en segundo plano funciona. No bloquea nada.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    private func lockText(now: Date) -> String {
        guard let end = blocker.lockWindow.endDate(after: now, calendar: .current) else {
            return "Tus apps están bloqueadas."
        }
        return "Tus apps están bloqueadas hasta las \(end.formatted(date: .omitted, time: .shortened))."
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
        case .counting: return "hourglass.bottomhalf.filled"
        case .blocked: return "lock.fill"
        case .waiting: return "hourglass"
        case .ready: return "checkmark.circle.fill"
        case .onBreak: return "cup.and.saucer.fill"
        }
    }

    private func color(_ phase: StrictPhase) -> Color {
        switch phase {
        case .free: return .gray
        case .counting: return .indigo
        case .blocked: return .indigo
        case .waiting: return .orange
        case .ready: return .green
        case .onBreak: return .teal
        }
    }

    private func title(_ phase: StrictPhase, now: Date) -> String {
        switch phase {
        case .free: return "Libre"
        case .counting: return duration(blocker.state.limitMinutes)
        case .blocked: return "Bloqueado"
        case .waiting(let until), .onBreak(let until): return clock(until.timeIntervalSince(now))
        case .ready: return "Listo"
        }
    }

    private func subtitle(_ phase: StrictPhase, now: Date) -> String {
        switch phase {
        case .free:
            return "Elige tus apps y activa el bloqueo."
        case .counting:
            return "Es tu límite diario, sumando todas tus apps. Al llegar, se bloquean hasta mañana."
        case .blocked:
            return blocker.state.limitMode
                ? "Llegaste a tu límite de hoy. Para desbloquear tus apps tienes que esperar 67 minutos."
                : "Para desbloquear tus apps tienes que esperar 67 minutos."
        case .waiting:
            return unlockable
                ? "Esperando para desbloquear. Tus apps siguen bloqueadas."
                : "Esperando para poder desactivar el bloqueo."
        case .ready(let until):
            let minutes = Int((until.timeIntervalSince(now) / 60).rounded(.up))
            return unlockable
                ? "Tienes \(minutes) min para desbloquear tus apps o desactivar el bloqueo."
                : "Tienes \(minutes) min para desactivar el bloqueo."
        case .onBreak:
            return blocker.autoRelock
                ? "Apps desbloqueadas. Se vuelven a bloquear solas al terminar."
                : "Apps desbloqueadas. Al terminar, abre Enfoque para volver a bloquear."
        }
    }

    // MARK: - Acciones

    @ViewBuilder
    private func actions(_ phase: StrictPhase) -> some View {
        switch phase {
        case .free:
            primary("Activar bloqueo") { blocker.activate() }
                .disabled(blocker.selectedCount == 0)
        case .counting:
            secondary("Desactivar bloqueo") { confirmRequest = true }
        case .blocked:
            secondary("Desbloquear apps") { confirmRequest = true }
        case .waiting:
            secondary("Cancelar espera") { blocker.cancelRequest() }
        case .ready:
            VStack(spacing: 12) {
                if unlockable {
                    Stepper(value: $blocker.state.breakMinutes, in: StrictState.breakRange) {
                        Text("Desbloqueo: **\(blocker.state.clampedBreakMinutes) min**")
                    }
                    primary("Desbloquear \(blocker.state.clampedBreakMinutes) min") { blocker.startBreak() }
                }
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
            if blocker.autoRelock {
                Picker("Modo", selection: $blocker.state.limitMode) {
                    Text("Límite diario").tag(true)
                    Text("Bloquear siempre").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(blocker.state.blocking)
                if blocker.state.limitMode {
                    Stepper(value: $blocker.state.limitMinutes, in: 5...600, step: 5) {
                        Text("Límite: **\(duration(blocker.state.limitMinutes))** al día")
                    }
                    .disabled(blocker.state.blocking)
                    Text("Se suma el tiempo de todas las apps elegidas. Te avisamos cuando queden 15 min.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Divider()
            }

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
                 ? "Con el bloqueo activo solo puedes agregar apps, no quitarlas, ni cambiar el modo o el límite."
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

    private func windowCard(
        _ path: ReferenceWritableKeyPath<Blocker, FreeWindow>, title: String, icon: String, text: String
    ) -> some View {
        let locked = blocker.state.blocking
        let value = blocker[keyPath: path]
        return VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: Binding(get: { value.enabled },
                                 set: { on in update(path) { $0.enabled = on } })) {
                Label(title, systemImage: icon)
            }
            if value.enabled {
                DatePicker("Desde", selection: timeBinding(path, \.start), displayedComponents: .hourAndMinute)
                DatePicker("Hasta", selection: timeBinding(path, \.end), displayedComponents: .hourAndMinute)
                HStack(spacing: 6) {
                    ForEach(Self.dayOrder, id: \.self) { day in
                        let on = value.days.contains(day)
                        Button {
                            update(path) { window in
                                if on { window.days.remove(day) } else { window.days.insert(day) }
                            }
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
            Text(locked ? "Para cambiar este horario primero tienes que desactivar el bloqueo." : text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .disabled(locked)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    private func update(_ path: ReferenceWritableKeyPath<Blocker, FreeWindow>, _ change: (inout FreeWindow) -> Void) {
        let target: Blocker = blocker
        var window = target[keyPath: path]
        change(&window)
        target[keyPath: path] = window
    }

    private func timeBinding(
        _ path: ReferenceWritableKeyPath<Blocker, FreeWindow>, _ field: WritableKeyPath<FreeWindow, Int>
    ) -> Binding<Date> {
        Binding(
            get: {
                let window: FreeWindow = blocker[keyPath: path]
                return Calendar.current.startOfDay(for: Date())
                    .addingTimeInterval(Double(window[keyPath: field]) * 60)
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                update(path) { $0[keyPath: field] = minutes }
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
