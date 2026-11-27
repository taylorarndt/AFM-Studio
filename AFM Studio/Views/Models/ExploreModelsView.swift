import SwiftUI

struct ExploreModelsView: View {
    let fromOverview: Bool
    @AppStorage("exploreCompatibleOnly") private var compatibleOnly = true
    #if os(macOS)
    private let compatibleLabel = "Compatible with my Mac"
    #else
    private let compatibleLabel = "Compatible with my device"
    #endif
    @State private var taxonomy = ExploreTask.bundled
    @State private var task: ExploreTask?
    @State private var query = ""
    @State private var results: ExploreResults?
    @State private var errorMessage: String?
    @State private var pageCount = 1
    @State private var retry = 0
    @State private var selected: ExploreEntry?
    @State private var loading = true
    @AppStorage("exploreShowsGuidance") private var guided = true
    private enum Focus { case title, newest }
    @AccessibilityFocusState private var focus: Focus?
    private var home: Bool { query.isEmpty && task == nil }

    var body: some View {
        Group {
            if let selected {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        title(selected.title)
                        Text(selected.versions[0].description)
                        Button("Back to Explore Models") { self.selected = nil }
                            .keyboardShortcut(.cancelAction)
                        Text("Versions").font(.title2).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2)
                        ForEach(selected.versions) { version in
                            Text(version.id).font(.headline).accessibilityAddTraits(.isHeader).accessibilityHeading(.h3)
                            if let size = version.bytes {
                                Text("Core AI · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) in published files")
                                Text("The bundle has language model files and fits our memory estimate. Actual memory use depends on the prompt and the model.")
                            } else if let limitation = version.limitation { Text(limitation) }
                            if let date = version.model.createdAt {
                                Text("Published \(date.formatted(date: .abbreviated, time: .shortened))")
                            }
                            Link("View \(version.id) on Hugging Face", destination: URL(string: "https://huggingface.co")!.appending(path: version.id))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    title("Explore Models")
                    TextField("Search models by name or Hugging Face link", text: $query)
                        .onChange(of: query) {
                            task = nil
                            pageCount = 1
                        }
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search models by name or Hugging Face link")
                    Picker("Model compatibility", selection: $compatibleOnly) {
                        Text(compatibleLabel).tag(true)
                        Text("All models").tag(false)
                    }
                    if guided {
                        Text("Search for a model, or browse recent releases. Open a model to learn what you can do with it.")
                            .foregroundStyle(.secondary)
                    }
                    if let task {
                        if task.id == "decision-model" { Text("These models help choose between options you provide.") }
                        Button("Clear task: " + task.title) { self.task = nil }
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            let visible = compatibleOnly ? results?.entries ?? [] : results?.allEntries ?? []
                            if home {
                                Text("New in the last 24 hours").font(.title2).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2).accessibilityFocused($focus, equals: .newest)
                            } else {
                                Text(task?.title ?? "Search results").font(.title2).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2)
                            }
                            if loading {
                                ProgressView("Checking Hugging Face models")
                            } else if let errorMessage {
                                Text(errorMessage)
                                Button("Try again") { retry += 1 }
                            } else if results != nil {
                                if home {
                                    let cutoff = Date.now.addingTimeInterval(-86400)
                                    let recent = visible.filter { $0.newest >= cutoff && $0.newest <= .now }
                                    rows(recent, empty: compatibleOnly ? "No new versions matched this device in the last 24 hours." : "No new models were found in the last 24 hours.")
                                } else {
                                    rows(visible, empty: compatibleOnly ? "No matching version could be verified for this device. Choose All models to browse other versions." : "No models matched.")
                                }
                            }
                            if home { browseTasks }
                            if !loading, errorMessage == nil, let results {
                                if home {
                                    let older = visible.filter { $0.newest < Date.now.addingTimeInterval(-86400) }
                                    if !older.isEmpty {
                                        Text(compatibleOnly ? "More models for this device" : "More models").font(.title2).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2)
                                        rows(older, empty: "")
                                    }
                                }
                                if results.mlxCount > 0 {
                                    Text("The catalog also found \(results.mlxCount) MLX repositories. This build can run Core AI language models. MLX requires another runtime.")
                                }
                                if results.oversizedCount > 0 {
                                    Text("\(results.oversizedCount) versions exceeded the memory budget for this device.")
                                }
                                if results.otherCount > 0 && visible.isEmpty {
                                    Text("Other results lacked the files or metadata needed to check compatibility.")
                                }
                                if !home && results.hasMore { Button("Load older results") { pageCount += 1 } }
                                if results.incomplete {
                                    Text("Some catalog information could not be checked.")
                                    Button("Retry catalog") { retry += 1 }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding()
            }
        }
        .accessibilityDefaultFocus($focus, fromOverview && home && selected == nil ? .newest : .title)
        .onChange(of: task) { pageCount = 1 }
        .onChange(of: selected?.id) { focus = .title }
        .task { if let live = try? await ExploreTask.catalog() { taxonomy = live } }
        .task(id: LoadKey(query: query, retry: retry, task: task, pages: pageCount)) {
            loading = true
            errorMessage = nil
            do {
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(400)) }
                let catalog = ExploreCatalog(supportsCoreAI: CoreAILanguageModelSupport.isCompiledIn)
                let response = try await catalog.load(query, task: task?.id, pageCount: pageCount)
                try Task.checkCancellation()
                results = response
                loading = false
                if selected == nil {
                    AccessibilityNotification.Announcement("Models ready. \(compatibleOnly ? response.entries.count : response.allEntries.count) matching models.").post()
                }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
                loading = false
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader).accessibilityHeading(.h1)
            .accessibilityFocused($focus, equals: .title)
    }

    @ViewBuilder
    private func rows(_ entries: [ExploreEntry], empty: String) -> some View {
        if entries.isEmpty { Text(empty) }
        ForEach(entries) { entry in
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title).font(.headline).accessibilityAddTraits(.isHeader).accessibilityHeading(.h3)
                    Text(entry.id).foregroundStyle(.secondary)
                    if !compatibleOnly {
                        Text(entry.versions.contains { $0.limitation == nil } ? "A version matches this device’s memory estimate." : entry.versions[0].limitation ?? "Compatibility unknown.")
                            .font(.callout)
                    }
                }
                Spacer()
                Button("Details") { selected = entry }
                    .accessibilityLabel("Open " + entry.title)
                    .accessibilityInputLabels(["Open " + entry.title, "Details"])
            }.padding(.vertical, 5)

        }
    }

    private var browseTasks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Browse by task").font(.title2).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2)
            if let writing = taxonomy.first(where: { $0.id == "text-generation" }) {
                Button(writing.title) { task = writing }
            }
            Button("Decision models") { task = .decision }
            Button("Coding") { task = .init(id: "coding", label: "Coding", subType: nil) }
            let groups = Dictionary(grouping: taxonomy.filter { $0.id != "text-generation" }, by: \.group)
            ForEach(groups.keys.sorted(), id: \.self) { group in
                DisclosureGroup(group) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach((groups[group] ?? []).sorted { $0.title < $1.title }) { item in
                            Button(item.title) { task = item }
                        }
                    }.padding(.vertical, 6)
                }
            }
        }
    }

    private struct LoadKey: Hashable {
        let query: String
        let retry: Int
        let task: ExploreTask?
        let pages: Int
    }
}
