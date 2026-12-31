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
            #if SCREENTIME
            BlockView()
                .tabItem { Label("Bloqueo", systemImage: "lock.fill") }
            FocusView()
                .tabItem { Label("Enfoque", systemImage: "timer") }
            #else
            FocusView()
                .tabItem { Label("Enfoque", systemImage: "timer") }
            UsageView()
                .tabItem { Label("Uso", systemImage: "iphone") }
            #endif
            ProgressScreen()
                .tabItem { Label("Progreso", systemImage: "chart.bar.fill") }
        }
        .tint(.indigo)
        .onAppear {
            resync()
            refresh()
        }
        .onReceive(clock) { _ in refresh() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                resync()
                refresh()
            }
        }
        #if SCREENTIME
        .onChange(of: store.data.active) { _ in refresh() }
        #endif
    }

    private func resync() {
        #if SCREENTIME
        blocker.resync()
        #endif
    }

    private func refresh() {
        store.finishIfDue()
        #if SCREENTIME
        blocker.setFocus(end: store.data.active?.end)
        blocker.refresh()
        #endif
    }
}
