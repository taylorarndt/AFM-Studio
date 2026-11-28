import Foundation

/// Public Hub metadata only. Explore never fetches model weights.
nonisolated struct HubModel: Decodable, Sendable {
    struct File: Decodable, Sendable {
        let rfilename: String
        let size: Int64?
    }
    struct Base: Decodable, Sendable {
        struct Model: Decodable, Sendable { let id: String }
        let relation: String?
        let models: [Model]?
    }
    let id: String
    let createdAt: Date?
    let pipeline_tag: String?
    let siblings: [File]?
    let tags: [String]?
    let baseModels: Base?
    let sha: String?

    var familyID: String {
        if let baseModels, ["quantized", "conversion"].contains(baseModels.relation),
           let bases = baseModels.models, bases.count == 1 { return bases[0].id }
        return id
    }

    var coreBundleManifest: String? {
        let files = siblings ?? []
        // Each compiled graph also has its own metadata.json. Use the enclosing bundle.
        return files.map(\.rfilename).filter { name in
            name.split(separator: "/").last == "metadata.json" && !name.contains(".aimodel/")
        }.sorted { $0.count < $1.count }.first { path in
            let prefix = String(path.dropLast("metadata.json".count))
            return files.contains { $0.rfilename.hasPrefix(prefix) && $0.rfilename.hasSuffix(".aimodel/main.mlirb") }
        }
    }
}

nonisolated struct ExploreVersion: Identifiable, Sendable {
    let model: HubModel
    let sourceID: String?
    let resources: ModelResources?
    let limitation: String?
    let task: String
    var mlxFiles: MLXModelFiles? = nil
    var id: String { model.id }
    var description: String {
        let tags = Set(model.tags ?? [])
        if !tags.isDisjoint(with: ExploreTask.capabilityTags["ocr"] ?? []) {
            return "This model can recognize written text in an image, such as a scanned page."
        }
        if tags.contains("computer-use") {
            return "The publisher describes this model as understanding computer interfaces or suggesting actions on a screen."
        }
        if !tags.isDisjoint(with: ["embedding", "embeddings", "sentence-similarity"]) {
            return "This model turns inputs into numbers you can compare to find similar items."
        }
        return switch task {
        case "image-text-to-text": "You can ask questions about an image or give this model text to respond to."
        case "decision-model": "You can supply a set of options and ask the model to choose among them."
        case "coding": "You can give this model a programming prompt to generate or complete code."
        case "summarization": "You can give this model a passage and ask for a shorter version."
        case "translation": "You can give this model text to translate between its supported languages."
        case "text-generation": "You can give this model a prompt and it can generate text, such as a draft or a continuation."
        default: ExploreTask.bundled.first { $0.id == task }.map { "The publisher lists this model for this task: " + $0.title + "." } ?? "The publisher has not specified a task for this model."
        }
    }
}

nonisolated struct ExploreEntry: Identifiable, Sendable {
    var id: String { versions[0].sourceID ?? versions[0].model.familyID }
    var title: String { String(id.split(separator: "/").last ?? Substring(id)) }
    let versions: [ExploreVersion]
    var newest: Date { versions[0].model.createdAt ?? .distantPast }
}

nonisolated struct ExploreResults: Sendable {
    var entries: [ExploreEntry] = []
    var allEntries: [ExploreEntry] = []
    var otherCount = 0
    var oversizedCount = 0
    var incomplete = false
    var hasMore = false
}

nonisolated struct ExploreCatalog: Sendable {
    private let host = URL(string: "https://huggingface.co")!
    var memory = ProcessInfo.processInfo.physicalMemory
    var supportsCoreAI: Bool

    private struct Manifest: Decodable {

        struct Language: Decodable {
            let tokenizer: String?
            let max_context_length: Int?
            let embedded_tokenizer: Bool?
        }
        struct Source: Decodable { let hf_model_id: String? }
        let source: Source?
        let kind: String?
        let language: Language?
        let assets: [String: String]?
        let auxiliary_assets: [String: String]?
    }

    enum CatalogError: LocalizedError {
        case link, request(Int)
        var errorDescription: String? {
            switch self {
            case .link: "Enter a model name or a Hugging Face model link."
            case .request(429): "Hugging Face is receiving too many requests. Try again in a moment."
            case .request: "The catalog could not load from Hugging Face. Try again."
            }
        }
    }

    static func searchTerm(_ input: String) throws -> (name: String, repository: String?) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("://") || text.hasPrefix("huggingface.co/") else { return (text, nil) }
        let address = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: address), url.scheme == "https", url.host == "huggingface.co" else { throw CatalogError.link }
        let parts = url.path.split(separator: "/")
        guard parts.count >= 2, !["spaces", "datasets", "collections", "api", "models"].contains(parts[0]),
              parts.prefix(2).allSatisfy({ $0.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil }) else { throw CatalogError.link }
        return (String(parts[1]), parts.prefix(2).joined(separator: "/"))
    }

    func load(_ input: String, task selectedTask: String? = nil, exactTag: String? = nil, pageCount: Int = 1, now: Date = .now) async throws -> ExploreResults {
        let searched = try Self.searchTerm(exactTag == nil ? input : "")
        let task = selectedTask ?? (searched.repository == nil ? ExploreTask.capability(for: searched.name) : nil)
        let term = task == nil ? searched : (name: "", repository: nil as String?)
        let cutoff = now.addingTimeInterval(-86400)
        var models = [String: HubModel]()
        var result = ExploreResults()
        var queries = ["mlx", "coreai", "core-ai"].map { [URLQueryItem(name: "filter", value: $0)] }
        if let repo = term.repository {
            queries.append([URLQueryItem(name: "filter", value: "base_model:" + repo)])
        }
        if !term.name.isEmpty {
            for i in 0..<3 { queries[i].append(URLQueryItem(name: "search", value: term.name)) }
        }
        // Some publishers name the format in the repository but omit its tag.
        queries.append([URLQueryItem(name: "search", value: term.name.isEmpty ? "CoreAI" : term.name)])
        let tagFilters: [String]
        if let exactTag { tagFilters = [exactTag] }
        else if let task { tagFilters = ExploreTask.capabilityTags[task] ?? [] }
        else { tagFilters = [] }

        if !tagFilters.isEmpty {
            queries = tagFilters.flatMap { tag in
                let filter = URLQueryItem(name: "filter", value: tag)
                // The unscoped page also finds compiled bundles without a format tag.
                return [[filter]] + ["mlx", "coreai", "core-ai"].map { [filter, .init(name: "filter", value: $0)] }
            }
        } else if let task {
            if task == "decision-model" {
                queries = ["decision-model", "decision", "base_model:LiquidAI/d1-2B", "base_model:LiquidAI/d1-Omni-2B"].map { [.init(name: "filter", value: $0)] }
                queries.append([.init(name: "author", value: "LiquidAI"), .init(name: "search", value: "d1")])
            } else if task == "coding" {
                queries = ["code-generation", "coding", "code", "programming"].flatMap { tag in
                    ["mlx", "coreai", "core-ai"].map { format in
                        [URLQueryItem(name: "filter", value: tag), .init(name: "filter", value: format)]
                    }
                }
                queries += ["coreai", "mlx"].map { [.init(name: "filter", value: $0), .init(name: "search", value: "coder")] }
            }
            else { for i in queries.indices { queries[i].append(.init(name: "pipeline_tag", value: task)) } }
        }
        if exactTag == nil && task == nil && term.repository == nil && !term.name.isEmpty {
            // One search field accepts both repository names and arbitrary publisher tags.
            let exact = URLQueryItem(name: "filter", value: term.name)
            queries.append([exact])
            queries += ["mlx", "coreai", "core-ai"].map { [exact, .init(name: "filter", value: $0)] }
        }
        if let repo = term.repository {
            queries = [[.init(name: "filter", value: "base_model:" + repo)]]
        }
        var successful = 0
        var lastError: Error = CatalogError.request(503)
        await withTaskGroup(of: Result<Page, Error>.self) { group in
            for query in queries {
                group.addTask {
                    do { return .success(try await pages(query, cutoff: term.name.isEmpty && task == nil && exactTag == nil ? cutoff : nil, limit: pageCount)) }
                    catch { return .failure(error) }
                }
            }
            for await response in group {
                switch response {
                case .success(let rows):
                    successful += 1
                    result.hasMore = result.hasMore || rows.hasMore
                    for row in rows.models { models[row.id] = row }
                case .failure(let error):
                    result.incomplete = true
                    lastError = error
                }
            }
        }
        try Task.checkCancellation()
        guard successful > 0 || term.repository != nil else { throw lastError }
        var candidates = [HubModel]()
        if let repo = term.repository {
            let url = host.appending(path: "api/models").appending(path: repo)
            do {
                let (data, _) = try await fetch(url)
                let exact = try Self.decode(HubModel.self, data)
                if models[exact.id] == nil { models[exact.id] = exact }
            } catch CatalogError.request(404) {} catch { result.incomplete = true }
        }
        let decisionSources = Set(models.values.filter { $0.tags?.contains("decision-model") == true }.map { $0.id.lowercased() })
        var discovery = [ExploreVersion]()
        for model in models.values {
            let tags = Set(model.tags ?? [])
            let decision = tags.contains("decision-model") || tags.contains("decision")
                || decisionSources.contains(model.familyID.lowercased())
            let coding = model.id.lowercased().contains("coder") || !tags.isDisjoint(with: ["coding", "code-generation", "code", "programming"])
                || model.familyID.lowercased().contains("coder")
            if !tagFilters.isEmpty {
                guard tagFilters.contains(where: { wanted in
                    tags.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
                }) else { continue }
            } else if let task {
                switch task {
                case "decision-model": if !decision { continue }
                case "coding": if !coding { continue }
                default: if model.pipeline_tag != task { continue }
                }
            }
            if let repo = term.repository, model.familyID.lowercased() != repo.lowercased(),
               model.id.lowercased() != repo.lowercased() { continue }
            let files = model.siblings ?? []
            let mlx = tags.contains("mlx") && files.contains { $0.rfilename.hasSuffix(".safetensors") }
            let coreAI = files.contains { $0.rfilename.hasSuffix(".aimodel/main.mlirb") }
                || !tags.isDisjoint(with: ["coreai", "core-ai"])
            guard mlx || coreAI || tags.contains("mlx") else { result.otherCount += 1; continue }
            #if os(macOS)
            let platformMismatch = model.id.lowercased().hasSuffix("-ios") && !tags.contains("macos")
            #else
            let platformMismatch = model.id.lowercased().hasSuffix("-macos") && !tags.contains("ios")
            #endif
            if !decision && !platformMismatch && ((supportsCoreAI && model.coreBundleManifest != nil) || mlx) {
                candidates.append(model)
            } else {
                let reason: String
                if decision {
                    reason = "AFM Studio has no verified runtime for this decision model."
                } else if platformMismatch {
                    reason = "The published version targets another platform."
                } else {
                    reason = "The repository lists a catalog format, but its files do not confirm a supported language model bundle for this device."
                }
                let role = decision ? "decision-model" : (coding ? "coding" : model.pipeline_tag ?? "unknown")
                discovery.append(.init(model: model, sourceID: nil, resources: nil, limitation: reason, task: role))
            }
        }
        var versions = [ExploreVersion]()
        // Keep metadata requests bounded even for popular search terms.
        for start in stride(from: 0, to: candidates.count, by: 8) {
            try Task.checkCancellation()
            let batch = candidates[start..<min(start + 8, candidates.count)]
            await withTaskGroup(of: (HubModel, Inspection).self) { group in
                for model in batch { group.addTask { (model, await inspect(model)) } }
                for await (model, item) in group {
                    let reason: String
                    switch item {
                    case .version(let version):
                        if version.limitation == nil { versions.append(version) }
                        else { result.oversizedCount += 1; discovery.append(version) }
                        continue
                    case .limited(let message):
                        reason = message
                    case .unknown:
                        result.otherCount += 1
                        reason = "The published bundle does not confirm compatibility with this runtime."
                    case .failed:
                        result.incomplete = true
                        reason = "The version’s compatibility information could not be loaded."
                    }
                    discovery.append(.init(model: model, sourceID: nil, resources: nil, limitation: reason, task: model.pipeline_tag ?? "unknown"))
                }
            }
        }
        result.entries = Self.group(versions)
        result.allEntries = Self.group(versions + discovery)
        return result
    }

    private static func group(_ versions: [ExploreVersion]) -> [ExploreEntry] {
        Dictionary(grouping: versions) { ($0.sourceID ?? $0.model.familyID).lowercased() }.values.map {
            ExploreEntry(versions: $0.sorted {
                if $0.model.createdAt == $1.model.createdAt { return $0.id < $1.id }
                return ($0.model.createdAt ?? .distantPast) > ($1.model.createdAt ?? .distantPast)
            })
        }.sorted { $0.newest == $1.newest ? $0.id < $1.id : $0.newest > $1.newest }
    }

    private enum Inspection { case version(ExploreVersion), limited(String), unknown, failed }

    private func inspect(_ model: HubModel) async -> Inspection {
        if model.coreBundleManifest == nil && model.tags?.contains("mlx") == true {
            do {
                let plan = try await MLXModelFiles.inspect(model)
                return .version(.init(model: model, sourceID: nil, resources: plan.resources, limitation: plan.resources.fits(memory: memory) ? nil : "This version exceeds this Mac’s memory budget.", task: "text-generation", mlxFiles: plan))
            } catch { return .limited(error.localizedDescription) }
        }
        guard let path = model.coreBundleManifest, let revision = model.sha else { return .unknown }
        do {
            let url = host.appending(path: model.id).appending(path: "resolve").appending(path: revision).appending(path: path)
            let (data, _) = try await fetch(url)
            guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
                  ["llm", "vlm"].contains(manifest.kind), manifest.language?.tokenizer != nil,
                  let main = manifest.assets?["main"] else { return .unknown }
            let prefix = String(path.dropLast("metadata.json".count))
            let graph = prefix + main + "/main.mlirb"
            guard model.siblings?.contains(where: { $0.rfilename == graph }) == true else { return .unknown }
            let urlInfo = host.appending(path: "api/models").appending(path: model.id).appending(path: "revision").appending(path: revision)
                .appending(queryItems: [.init(name: "blobs", value: "true")])
            let (info, _) = try await fetch(urlInfo)
            let assets = Array((manifest.assets ?? [:]).values) + Array((manifest.auxiliary_assets ?? [:]).values) + ["tokenizer"]
            let files = try Self.decode(HubModel.self, info).siblings?.filter { file in
                file.rfilename == path || assets.contains { asset in
                    file.rfilename == prefix + asset || file.rfilename.hasPrefix(prefix + asset + "/")
                }
            } ?? []
            guard let bytes = ModelResources.publishedBytes(files) else { return .unknown }
            let resources = ModelResources(download: bytes, weights: nil, maximumContext: manifest.language?.max_context_length,
                cache: nil, externalTokenizer: manifest.language?.embedded_tokenizer == false)
            let source = manifest.source?.hf_model_id.flatMap { id in
                id.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*$"#, options: .regularExpression) == nil ? nil : id
            }
            let family = model.baseModels?.relation == "finetune" || model.baseModels?.relation == "adapter" ? nil : source
            return .version(ExploreVersion(model: model, sourceID: family, resources: resources, limitation: resources.fits(memory: memory) ? nil : "The compiled files exceed this Mac’s memory budget.", task: model.pipeline_tag ?? (manifest.kind == "vlm" ? "image-text-to-text" : "text-generation")))
        } catch CatalogError.request(404) { return .unknown } catch { return .failed }
    }

    private struct Page {
        let models: [HubModel]
        let hasMore: Bool
    }

    private func pages(_ query: [URLQueryItem], cutoff: Date?, limit: Int) async throws -> Page {
        let fields = ["createdAt", "baseModels", "pipeline_tag", "siblings", "tags", "sha"]
        let items = query + [URLQueryItem(name: "sort", value: "createdAt"), .init(name: "direction", value: "-1"), .init(name: "limit", value: cutoff == nil ? "16" : "60")]
            + fields.map { URLQueryItem(name: "expand", value: $0) }
        var next: URL? = host.appending(path: "api/models").appending(queryItems: items)
        var rows = [HubModel]()
        var count = 0
        while let url = next {
            try Task.checkCancellation()
            let (data, response) = try await fetch(url)
            let page = try Self.decode([HubModel].self, data)
            if let cutoff { rows += page.filter { ($0.createdAt ?? .distantPast) >= cutoff } }
            else { rows += page }
            count += 1
            guard let link = response.value(forHTTPHeaderField: "Link"),
                  let match = link.firstMatch(of: /<([^>]+)>; rel="next"/),
                  let target = URL(string: String(match.1)), target.host == host.host, target.scheme == "https" else { break }
            if let cutoff, (page.last?.createdAt ?? .distantPast) < cutoff { break }
            if cutoff == nil && count >= limit { return Page(models: rows, hasMore: true) }
            next = target
        }
        return Page(models: rows, hasMore: false)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { value in
            let raw = try value.singleValueContainer().decode(String.self)
            if let date = try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            return try Date(raw, strategy: .iso8601)
        }
        return try decoder.decode(type, from: data)
    }

    private func fetch(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw CatalogError.request((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return (data, http)
    }
}
