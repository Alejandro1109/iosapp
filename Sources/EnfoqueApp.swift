import SwiftUI

@main
struct EnfoqueApp: App {
    @StateObject private var store = Store()
    #if SCREENTIME
    @StateObject private var blocker = Blocker()
    #endif

    var body: some Scene {
        WindowGroup {
            #if SCREENTIME
            RootView()
                .environmentObject(store)
                .environmentObject(blocker)
            #else
            RootView()
                .environmentObject(store)
            #endif
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    #if SCREENTIME
    @EnvironmentObject private var blocker: Blocker
    #endif
    @Environment(\.scenePhase) private var scenePhase
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView {
            FocusView()
                .tabItem { Label("Enfoque", systemImage: "timer") }
            #if SCREENTIME
            BlockView()
                .tabItem { Label("Bloqueo", systemImage: "lock.fill") }
            #endif
            UsageView()
                .tabItem { Label("Uso", systemImage: "iphone") }
            ProgressScreen()
                .tabItem { Label("Progreso", systemImage: "chart.bar.fill") }
        }
        .tint(.indigo)
        .onAppear(perform: refresh)
        .onReceive(clock) { _ in store.finishIfDue() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { refresh() }
        }
        #if SCREENTIME
        .onChange(of: store.data.active) { active in
            blocker.focusActive = active != nil
        }
        #endif
    }

    private func refresh() {
        store.finishIfDue()
        #if SCREENTIME
        blocker.focusActive = store.data.active != nil
        #endif
    }
}
