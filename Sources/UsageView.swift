import SwiftUI

struct UsageView: View {
    @EnvironmentObject private var store: Store
    @State private var adding = false

    private var today: [UsageEntry] {
        store.data.usage
            .filter { Calendar.current.isDateInToday($0.date) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        let total = store.data.usageMinutes(on: Date(), calendar: .current)
        let limit = store.data.usageLimitMinutes
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(total) de \(limit) min").font(.title2.bold())
                        ProgressView(value: Double(min(total, limit)), total: Double(limit))
                            .tint(total > limit ? .red : .indigo)
                        if total > limit {
                            Text("Te pasaste \(total - limit) min de tu límite.")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 4)
                } footer: {
                    Text("Anota aquí los datos de Ajustes > Tiempo en pantalla.")
                }

                Section("Hoy") {
                    if today.isEmpty {
                        Text("Aún no has anotado nada.").foregroundStyle(.secondary)
                    }
                    ForEach(today) { entry in
                        HStack {
                            Text(entry.name)
                            Spacer()
                            Text("\(entry.minutes) min").foregroundStyle(.secondary)
                        }
                    }
                    .onDelete(perform: delete)
                }
            }
            .navigationTitle("Uso")
            .toolbar {
                Button { adding = true } label: { Label("Anotar uso", systemImage: "plus") }
            }
            .sheet(isPresented: $adding) { AddUsageView() }
        }
    }

    private func delete(at offsets: IndexSet) {
        let visible = today
        let ids = Set(offsets.map { visible[$0].id })
        store.data.usage.removeAll { ids.contains($0.id) }
    }
}

private struct AddUsageView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var minutes = 15

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("App o actividad", text: $name)
                Stepper("\(minutes) min", value: $minutes, in: 5...720, step: 5)
            }
            .navigationTitle("Anotar uso")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        store.data.usage.append(
                            UsageEntry(date: Date(), name: cleanName, minutes: minutes)
                        )
                        dismiss()
                    }
                    .disabled(cleanName.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
