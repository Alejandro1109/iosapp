import Charts
import SwiftUI

struct ProgressScreen: View {
    @EnvironmentObject private var store: Store
    #if SCREENTIME
    @EnvironmentObject private var blocker: Blocker
    #endif

    var body: some View {
        let days = store.data.lastDays(7, today: Date(), calendar: .current)
        let streak = store.data.streak(today: Date(), calendar: .current)
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label("Racha", systemImage: "flame.fill")
                        Spacer()
                        Text(streak == 1 ? "1 día" : "\(streak) días").bold()
                    }
                } footer: {
                    Text("Días seguidos cumpliendo tu meta de enfoque.")
                }

                #if SCREENTIME
                Section("Bloqueo hoy") {
                    let blocked = Int(blocker.state.blockedSeconds(on: Date(), now: Date(), calendar: .current) / 60)
                    HStack {
                        Label("Tiempo bloqueado", systemImage: "lock.fill")
                        Spacer()
                        Text(blocked >= 60 ? "\(blocked / 60) h \(blocked % 60) min" : "\(blocked) min").bold()
                    }
                    HStack {
                        Label("Desbloqueos", systemImage: "lock.open.fill")
                        Spacer()
                        Text("\(blocker.state.breakCount(on: Date(), calendar: .current))").bold()
                    }
                }
                #endif

                Section("Enfoque, últimos 7 días (min)") {
                    chart(days, value: \.focusMinutes, goal: store.data.focusGoalMinutes, color: .indigo)
                }
                #if !SCREENTIME
                Section("Uso anotado, últimos 7 días (min)") {
                    chart(days, value: \.usageMinutes, goal: store.data.usageLimitMinutes, color: .orange)
                }
                #endif

                Section {
                    Stepper(
                        "Meta de enfoque: \(store.data.focusGoalMinutes) min al día",
                        value: $store.data.focusGoalMinutes, in: 10...480, step: 10
                    )
                    #if !SCREENTIME
                    Stepper(
                        "Límite de uso: \(store.data.usageLimitMinutes) min al día",
                        value: $store.data.usageLimitMinutes, in: 15...720, step: 15
                    )
                    #endif
                } header: {
                    Text("Metas")
                } footer: {
                    #if SCREENTIME
                    Text("El límite diario de tus apps se configura en la pestaña Bloqueo.")
                    #endif
                }
            }
            .navigationTitle("Progreso")
        }
    }

    private func chart(
        _ days: [DayTotal], value: KeyPath<DayTotal, Int>, goal: Int, color: Color
    ) -> some View {
        Chart {
            ForEach(days) { item in
                BarMark(
                    x: .value("Día", item.day, unit: .day),
                    y: .value("Minutos", item[keyPath: value])
                )
                .foregroundStyle(color)
            }
            RuleMark(y: .value("Meta", goal))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                .foregroundStyle(.secondary)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
            }
        }
        .frame(height: 170)
        .padding(.vertical, 8)
    }
}
