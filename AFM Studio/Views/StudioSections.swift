import SwiftData
import SwiftUI

enum StudioSection: String, CaseIterable {
    case explore = "Explore", downloads = "Downloads", chat = "Chat", compare = "Compare", benchmarks = "Benchmarks"
    #if !os(macOS)
    case settings = "Settings"
    #endif

    var symbol: String {
        switch self {
        case .explore: "magnifyingglass"
        case .downloads: "arrow.down.circle"
        case .chat: "bubble.left.and.text.bubble.right"
        case .compare: "rectangle.2.swap"
        case .benchmarks: "speedometer"
        #if !os(macOS)
        case .settings: "gearshape"
        #endif
        }
    }
}

#if os(macOS)
extension FocusedValues {
    @Entry var studioSection: Binding<StudioSection>?
}

struct StudioNavigationCommands: Commands {
    @FocusedValue(\.studioSection) private var selection
    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            ForEach(Array(StudioSection.allCases.enumerated()), id: \.element) { index, section in
                Button(section.rawValue) { selection?.wrappedValue = section }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                    .disabled(selection == nil)
            }
        }
    }
}
#endif

struct StudioDownloadsView: View {
    let manager: ModelDownloadManager
    @Query(sort: \UserModelRecord.displayName) private var records: [UserModelRecord]

    var body: some View {
        List {
            Text("Downloads").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Section("Transfers") {
                let transfers = manager.downloadStatuses.filter { _, value in value != .idle && value != .installed }
                if transfers.isEmpty { Text("No active downloads.") }
                ForEach(transfers.keys.sorted(), id: \.self) { id in
                    let name = manager.registry?.model(id: id)?.name ?? String(id.dropFirst(id.hasPrefix("mlx.") ? 4 : 0).prefix { $0 != "@" })
                    switch transfers[id] {
                    case .downloading(let fraction, _, _): ProgressView(name, value: fraction)
                    case .installing: Text("Installing " + name)
                    case .failed(let message): Text(name + ". " + message)
                    default: EmptyView()
                    }
                }
            }
            Section("Downloaded models") {
                let local = records.filter { record in
                    record.resourcePath.map { FileManager.default.fileExists(atPath: $0) } == true
                }
                let remote = (manager.registry?.models ?? []).filter(manager.isDownloaded)
                if local.isEmpty && remote.isEmpty { Text("No downloaded models yet.") }
                ForEach(local) { Text($0.displayName) }
                ForEach(remote) { Text($0.name) }
            }
        }
    }
}
