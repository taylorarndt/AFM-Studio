import SwiftData
import SwiftUI

struct AFMStudioView: View {
    @Environment(\.modelContext) private var context
    @State private var tab = StudioSection.explore
    @State private var task: ExploreTask?
    @State private var query = ""
    @State private var metadataTag: String?
    @State private var pageCount = 1
    @State private var selected: ExploreEntry?
    let registry: ModelRegistry
    let downloadManager: ModelDownloadManager
    let chatStore: ChatStore

    @AppStorage("hasCompletedAFMStudioOnboarding") private var completed = false
    @State private var fromOverview = false
    @State private var overview = false

    var body: some View {
        Group {
            #if os(macOS)
            HStack(spacing: 0) {
                List(selection: Binding<StudioSection?>(get: { tab }, set: { if let section = $0 { tab = section } })) {
                    ForEach(StudioSection.allCases, id: \.self) { section in
                        Label(section.rawValue, systemImage: section.symbol).tag(section)
                    }
                }
                .listStyle(.sidebar)
                .accessibilityLabel("Sections")
                .frame(width: 172)
                Divider()
                destination(tab).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .focusedSceneValue(\.studioSection, $tab)
            #else
            TabView(selection: $tab) {
                ForEach(StudioSection.allCases, id: \.self) { section in
                    destination(section).tabItem { Label(section.rawValue, systemImage: section.symbol) }.tag(section)
                }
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

    @ViewBuilder private func destination(_ section: StudioSection) -> some View {
        switch section {
        case .explore:
            if (completed || fromOverview) && !overview {
                ExploreModelsView(fromOverview: fromOverview, downloadManager: downloadManager, openChat: openChat,
                    task: $task, query: $query, metadataTag: $metadataTag, pageCount: $pageCount, selected: $selected)
            }
        case .downloads: StudioDownloadsView(manager: downloadManager)
        case .chat: ChatWorkspaceView(registry: registry, downloadManager: downloadManager, chatStore: chatStore)
        case .compare: CompareView(registry: registry)
        case .benchmarks: BenchmarkView(registry: registry)
        #if !os(macOS)
        case .settings: StudioSettingsView(registry: registry, downloadManager: downloadManager)
        #endif
        }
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
        try context.save()
        registry.refresh(userModels: records, remoteRegistry: downloadManager.registry)
        chatStore.activeConversation = conversation
        tab = .chat
    }
}
