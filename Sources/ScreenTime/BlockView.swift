#if SCREENTIME
import FamilyControls
import SwiftUI

struct BlockView: View {
    @EnvironmentObject private var blocker: Blocker
    @State private var picking = false

    var body: some View {
        NavigationStack {
            List {
                if blocker.authorized {
                    controls
                } else {
                    access
                }
            }
            .navigationTitle("Bloqueo")
            .familyActivityPicker(isPresented: $picking, selection: $blocker.selection)
        }
    }

    private var access: some View {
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

    @ViewBuilder
    private var controls: some View {
        Section {
            Label(
                blocker.isBlocking ? "Bloqueo activo" : "Sin bloqueo",
                systemImage: blocker.isBlocking ? "lock.fill" : "lock.open"
            )
            .font(.headline)
            Button { picking = true } label: {
                HStack {
                    Text("Elegir apps y webs")
                    Spacer()
                    Text("\(blocker.selectedCount)").foregroundStyle(.secondary)
                }
            }
        }
        Section {
            Toggle("Bloquear ahora", isOn: $blocker.manualBlock)
                .disabled(blocker.selectedCount == 0)
            Toggle("Bloquear durante el enfoque", isOn: $blocker.blockDuringFocus)
        } footer: {
            Text("Al terminar una sesión, abre Enfoque para que se quite el bloqueo.")
        }
    }
}
#endif
