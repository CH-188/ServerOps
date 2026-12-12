import SwiftUI

@main
struct ServerOpsApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        BackgroundRefresher.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.bootstrap() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                BackgroundRefresher.schedule()
            case .active:
                Task { await model.refreshAll() }
            default:
                break
            }
        }
    }
}
