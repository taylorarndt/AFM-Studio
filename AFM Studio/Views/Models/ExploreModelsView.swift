import SwiftUI

struct ExploreModelsView: View {
    let fromOverview: Bool
    let downloadManager: ModelDownloadManager
    let openChat: (MLXModelFiles) throws -> Void
    @AppStorage("exploreCompatibleOnly") private var compatibleOnly = true
    #if os(macOS)
    private let compatibleLabel = "Compatible with my Mac"
    #else
    private let compatibleLabel = "Compatible with my device"
    #endif
    @State private var taxonomy = ExploreTask.bundled
    @Binding var task: ExploreTask?
    @Binding var query: String
    @Binding var metadataTag: String?
    @State private var results: ExploreResults?
    @State private var errorMessage: String?
    @Binding var pageCount: Int
    @State private var retry = 0
    @Binding var selected: ExploreEntry?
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
                            if let resources = version.resources {
                                ModelResourceDetails(resources: resources, version: version)
                            }
                            if let limitation = version.limitation { Text(limitation) }
                            if version.limitation == nil, let files = version.mlxFiles {
                                MLXChatButton(files: files, manager: downloadManager, openChat: openChat)
                            }
                            if let date = version.model.createdAt {
                                Text("Published \(date.formatted(date: .abbreviated, time: .shortened))")
                            }
                            if let tags = version.model.tags, !tags.isEmpty {
                                DisclosureGroup("Tags for " + version.id) {
                                    ForEach(Array(Set(tags)).sorted(), id: \.self) { tag in
                                        Button(tag) { selectTag(tag) }
                                            .accessibilityHint("Show models with this Hugging Face tag")
                                    }
                                }
                            }
                            Link("View \(version.id) on Hugging Face", destination: URL(string: "https://huggingface.co")!.appending(path: version.id))
                        }
                    }
                    .padding(20).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    title("Explore Models")
                    TextField("Search models by name, capability, or Hugging Face link", text: Binding(get: { query }, set: {
                        query = $0
                        metadataTag = nil
                        task = nil
                        pageCount = 1
                    }))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search models by name, capability, or Hugging Face link")
                    Picker("Model compatibility", selection: $compatibleOnly) {
                        Text(compatibleLabel).tag(true)
                        Text("All models").tag(false)
                    }
                    if guided {
                        Text("Try a name or a task, such as image generation. Open a result to learn what the model can do.")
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
                                    rows(visible, empty: results?.hasMore == true ? "No matching models on this page. Load older results to keep looking." : compatibleOnly ? "No matching version could be verified for this device. Choose All models to browse other versions." : "No models matched.")
                                }
                            }
                            if home { browseTasks }
                            if !loading, errorMessage == nil, let results {
                                if !home && results.hasMore { Button("Load older results") { pageCount += 1 } }
                                if results.incomplete {
                                    Text("Some catalog information could not be checked.")
                                    Button("Retry catalog") { retry += 1 }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(20).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity)
            }
        }
        .accessibilityDefaultFocus($focus, fromOverview && home && selected == nil ? .newest : .title)
        .onChange(of: task) { pageCount = 1 }
        .onChange(of: selected?.id) { focus = .title }
        .task { if let live = try? await ExploreTask.catalog() { taxonomy = live } }
        .task(id: LoadKey(query: query, retry: retry, task: task, metadataTag: metadataTag, pages: pageCount)) {
            loading = true
            errorMessage = nil
            do {
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(400)) }
                let catalog = ExploreCatalog(supportsCoreAI: CoreAILanguageModelSupport.isCompiledIn)
                let response = try await catalog.load(query, task: task?.id, exactTag: metadataTag, pageCount: pageCount)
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
        if entries.isEmpty {
            Text(empty)
            if compatibleOnly && !(results?.allEntries.isEmpty ?? true) {
                Button("Show all models") { compatibleOnly = false }
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 215), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(entries) { entry in
                    let version = entry.versions[0]
                    Button { selected = entry } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(entry.title).font(.headline)
                            Text(verbatim: entry.id == version.id ? publisher(version) : version.id).font(.footnote)
                            if let resources = version.resources { Text(resources.summary).font(.footnote) }
                            if !compatibleOnly, let limitation = version.limitation {
                                Text(limitation).font(.footnote)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                        .background(LinearGradient(colors: [Color(red: 0.20, green: 0.15, blue: 0.39), Color(red: 0.03, green: 0.32, blue: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.22)))
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: entry.title))
                    .accessibilityValue(Text(verbatim: [entry.id == version.id ? nil : "Version " + version.id, version.resources?.summary, version.limitation].compactMap { $0 }.joined(separator: " ")))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHeading(.h3)
                    .accessibilityHint("Shows model details")
                }
            }.padding(.bottom, 8)
        }
    }

    private func publisher(_ version: ExploreVersion) -> String {
        version.id.components(separatedBy: "/").first ?? ""
    }

    private var browseTasks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Browse by task").font(.title2).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2)
            taskButtons(["text-generation", "coding", "decision-model"])
            taskSection("Language and tools", [
                "reasoning", "tool-use", "computer-use", "embeddings", "summarization", "translation"
            ])
            taskSection("Documents", ["ocr", "document-question-answering", "visual-document-retrieval"])
            taskSection("Data", ["table-question-answering", "time-series-forecasting"])
            taskSection("Images", ["text-to-image", "image-understanding", "edit-images"])
            taskSection("Video", ["video-understanding", "create-video"])
            taskSection("Audio", ["automatic-speech-recognition", "text-to-speech", "text-to-audio", "audio-classification"])
            DisclosureGroup("All Hugging Face tasks") {
                let groups = Dictionary(grouping: taxonomy, by: \.group)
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
    }

    private func taskSection(_ name: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.headline).accessibilityAddTraits(.isHeader).accessibilityHeading(.h3)
            taskButtons(items)
        }
    }

    private func taskButtons(_ items: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), alignment: .leading)], alignment: .leading) {
            ForEach(items, id: \.self) { id in
                let title = ExploreTask.browseNames[id] ?? id
                Button(title) { task = .init(id: id, label: title, subType: nil) }
            }
        }
    }

    private func selectTag(_ value: String) {
        query = value
        metadataTag = value
        selected = nil
        task = nil
        pageCount = 1
    }

    private struct LoadKey: Hashable {
        let query: String
        let retry: Int
        let task: ExploreTask?
        let metadataTag: String?
        let pages: Int
    }
}


private struct MLXChatButton: View {
    let files: MLXModelFiles
    let manager: ModelDownloadManager
    let openChat: (MLXModelFiles) throws -> Void

    var body: some View {
        let status = manager.status(for: files.installID)
        if case .downloading(let progress, _, _) = status {
            ProgressView("Downloading model", value: progress)
        } else {
            Button(files.installed ? "Open in Chat" : "Download and chat") {
                Task { await manager.installMLX(files, completion: openChat) }
            }.buttonStyle(.borderedProminent)
            if case .failed(let message) = status { Text(message) }
        }
    }
}

private struct ModelResourceDetails: View {
    let resources: ModelResources
    let version: ExploreVersion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Download and storage").font(.headline).accessibilityAddTraits(.isHeader)
            Text("\(ModelResources.size(resources.download)) (\(resources.download.formatted()) bytes) in this version’s model files.")
            if resources.externalTokenizer { Text("The runtime also needs a separate tokenizer. Its download size is unknown.") }
            if version.mlxFiles?.installed == true { Text("Already downloaded on this Mac.") }
            if let free = ModelResources.freeDisk {
                Text("\(ModelResources.size(free)) available on the download volume.")
                if version.mlxFiles?.installed != true && resources.download > free { Text("Free up space to store this version.") }
            }
            Text("Memory to run").font(.headline).accessibilityAddTraits(.isHeader)
            if let estimate = resources.estimatedRAM, let context = resources.context, let cache = resources.cache, let allowance = resources.allowance {
                Text("Allow about \(ModelResources.approximate(estimate)) RAM for one MLX text chat at \(context.formatted()) tokens, counting both prompt and reply.")
                Text("This includes the published weights, \(ModelResources.size(cache)) for the 16-bit attention cache, and a planning allowance of \(ModelResources.size(allowance)) for runtime work. Longer chats or a different engine can use more.")
            } else {
                Text("RAM estimate unavailable for this version. The compatibility filter checks its published file size against the memory budget. Runtime buffers and the conversation can require more.")
            }
            if let weights = resources.weights { Text("Model weights: \(ModelResources.size(weights)).") }
            Text("This Mac has \(ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)) of memory shared by the CPU and GPU. AFM Studio budgets half for a model.")
            if let maximum = resources.maximumContext { Text("Published context limit: \(maximum.formatted()) tokens.") }
            Text(version.mlxFiles == nil ? "Requires a compatible Core AI runtime and the publisher’s compiled graphs." : "Requires an Apple silicon Mac with Metal for local MLX chat.")
            Text("Speed and power draw depend on the workload. A reliable watts estimate requires measurement while the model runs.")
        }
    }
}
