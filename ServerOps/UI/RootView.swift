import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            NavigationStack { OverviewView() }
                .tabItem { Label("概览", systemImage: "speedometer") }

            NavigationStack { ServicesView() }
                .tabItem { Label("应用", systemImage: "square.stack.3d.up") }

            NavigationStack { OpsView() }
                .tabItem { Label("运维", systemImage: "terminal") }

            NavigationStack { SettingsView() }
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(.blue)
    }
}

#Preview {
    RootView().environment(AppModel())
}
