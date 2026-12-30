import Combine
import SwiftUI

@MainActor
final class InkordRouter: ObservableObject {
    @Published var targetURL: URL
    @Published var navigationNonce: UUID = UUID()
    @Published var syncNonce: UUID = UUID()

    init(initialPath: String = "/menu") {
        self.targetURL = URL(string: initialPath, relativeTo: InkordConfig.baseURL)?.absoluteURL
            ?? InkordConfig.baseURL.appendingPathComponent("menu")
    }

    func open(deepLink: URL) {
        guard let resolved = InkordRoute.resolveDeepLink(deepLink) else { return }
        targetURL = resolved
        navigationNonce = UUID()
    }

    func reloadCurrent() {
        navigationNonce = UUID()
    }

    func triggerWidgetSync() {
        syncNonce = UUID()
    }
}

@main
struct InkordApp: App {
    @StateObject private var engine = InkordEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            InkordMainView(engine: engine)
                .onOpenURL { url in
                    engine.handleDeepLink(url)
                }
                .task {
                    engine.refreshLocalWidgetSummary()
                    if engine.hub.isLoggedIn {
                        await engine.hub.refreshMe()
                        if engine.hub.activeFamily != nil {
                            await engine.hub.syncAllSharedBooks(engine: engine, silent: true)
                            if engine.hub.familyKitchenSyncEnabled {
                                await engine.hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true)
                            }
                            engine.hub.startFamilyRealtime(engine: engine)
                        }
                        if engine.hub.autoCloudSyncEnabled {
                            engine.hub.startAutoSyncScheduler(engine: engine)
                        }
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                engine.loadFromLocalVault()
                engine.wikiStore.reload()
                engine.refreshLocalWidgetSummary()
                if engine.hub.isLoggedIn {
                    Task {
                        await engine.hub.refreshMe()
                        if engine.hub.activeFamily != nil {
                            await engine.hub.syncAllSharedBooks(engine: engine, silent: true)
                            if engine.hub.familyKitchenSyncEnabled {
                                await engine.hub.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true)
                            }
                            engine.hub.startFamilyRealtime(engine: engine)
                        }
                        if engine.hub.autoCloudSyncEnabled {
                            engine.hub.startAutoSyncScheduler(engine: engine)
                            await engine.hub.checkAndRunScheduledBackup(engine: engine)
                        }
                    }
                }
            } else if phase == .background {
                engine.hub.stopFamilyRealtime()
                engine.hub.stopAutoSyncScheduler()
            }
        }
    }
}
