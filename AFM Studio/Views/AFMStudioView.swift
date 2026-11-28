import SwiftData
import SwiftUI

struct AFMStudioView: View {
    @Environment(\.modelContext) private var context
    @State private var tab = StudioSection.explore
    let registry: ModelRegistry
    let downloadManager: ModelDownloadManager
    let chatStore: ChatStore

    @AppStorage("hasCompletedAFMStudioOnboarding") private var completed = false
    @State private var fromOverview = false
    @State private var overview = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Explore", systemImage: "magnifyingglass", value: StudioSection.explore) {
                if (completed || fromOverview) && !overview {
                    ExploreModelsView(fromOverview: fromOverview, downloadManager: downloadManager, openChat: openChat)
                }
            }
            Tab("Downloads", systemImage: "arrow.down.circle", value: StudioSection.downloads) {
                StudioDownloadsView(manager: downloadManager)
            }
            Tab("Chat", systemImage: "bubble.left.and.text.bubble.right", value: StudioSection.chat) {
                ChatWorkspaceView(registry: registry, downloadManager: downloadManager, chatStore: chatStore)
            }
            TabSection("Tools") {
                Tab("Compare", systemImage: "rectangle.2.swap", value: StudioSection.compare) { CompareView(registry: registry) }
                Tab("Benchmarks", systemImage: "speedometer", value: StudioSection.benchmarks) { BenchmarkView(registry: registry) }
            }
            #if !os(macOS)
            Tab("Settings", systemImage: "gearshape", value: StudioSection.settings) {
                StudioSettingsView(registry: registry, downloadManager: downloadManager)
            }
            #endif
        }
        #if os(macOS)
        .tabViewStyle(.sidebarAdaptable)
        .focusedSceneValue(\.studioSection, $tab)
        #endif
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

    private func openChat(_ files: MLXModelFiles) throws {
        let id = files.installID
        var records = try context.fetch(FetchDescriptor<UserModelRecord>())
        if !records.contains(where: { $0.descriptorID == id }) {
            let record = UserModelRecord(descriptorID: id, displayName: files.repository, laneRawValue: ModelLane.mlx.rawValue,
                modelID: files.repository, resourcePath: files.directory.path, variant: files.architecture + "|" + files.quantization)
            context.insert(record)
            records.append(record)
        }
        let conversation = ConversationRecord(selectedModelID: id)
        context.insert(conversation)
        try context.save()
        registry.refresh(userModels: records, remoteRegistry: downloadManager.registry)
        chatStore.activeConversation = conversation
        tab = .chat
    }
}
