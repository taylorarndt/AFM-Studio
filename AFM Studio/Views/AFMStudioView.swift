import SwiftUI

struct AFMStudioView: View {
    let registry: ModelRegistry
    let downloadManager: ModelDownloadManager
    let chatStore: ChatStore

    @AppStorage("hasCompletedAFMStudioOnboarding") private var completed = false
    @State private var fromOverview = false
    @State private var overview = false

    var body: some View {
        TabView {
            Group {
                if (completed || fromOverview) && !overview { ExploreModelsView(fromOverview: fromOverview) }
                else { Color.clear }
            }
            .tabItem { Label("Explore Models", systemImage: "magnifyingglass") }

            ChatWorkspaceView(registry: registry, downloadManager: downloadManager, chatStore: chatStore)
                .tabItem {
                    Label("Chat", systemImage: "bubble.left.and.text.bubble.right")
                }

            CompareView(registry: registry)
                .tabItem {
                    Label("Compare", systemImage: "rectangle.2.swap")
                }

            BenchmarkView(registry: registry)
                .tabItem {
                    Label("Benchmarks", systemImage: "speedometer")
                }

            #if !os(macOS)
            StudioSettingsView(registry: registry, downloadManager: downloadManager)
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
            #endif
        }
        .onAppear { overview = !completed }
        .sheet(isPresented: $overview) {
            StudioOverview {
                fromOverview = true
                completed = true
                overview = false
            }
            .interactiveDismissDisabled()
        }
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 520)
        #endif
        #if os(macOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Open Settings")
                .accessibilityLabel("Settings")
                .accessibilityHint("Opens AFM Studio settings")
            }
        }
        #endif
    }
}
