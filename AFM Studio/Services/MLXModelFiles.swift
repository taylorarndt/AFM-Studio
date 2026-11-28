import Foundation
#if canImport(MLXLLM)
import MLXLLM
import MLXLMCommon
#endif

/// The exact snapshot and files checked during catalog inspection.
nonisolated struct MLXModelFiles: Sendable {
    let repository: String
    let revision: String
    let files: [HubModel.File]
    let architecture: String
    let quantization: String

    let resources: ModelResources
    var bytes: Int64 { resources.download }
    var directory: URL {
        URL.applicationSupportDirectory.appending(path: "AFM Studio/MLX")
            .appending(path: repository).appending(path: revision)
    }
    var installID: String { "mlx." + repository + "@" + revision }
    var installed: Bool { FileManager.default.fileExists(atPath: directory.appending(path: "config.json").path) }

    static func inspect(_ model: HubModel) async throws -> Self {
        #if os(macOS) && arch(arm64) && canImport(MLXLLM)
        guard let revision = model.sha, revision.range(of: #"^[0-9a-fA-F]{40}$"#, options: .regularExpression) != nil,
              model.id.range(of: #"^[\w-][\w.-]*/[\w-][\w.-]*$"#, options: .regularExpression) != nil else {
            throw unavailable("A fixed model revision could not be identified.")
        }
        let tags = Set(model.tags ?? [])
        let textTasks = ["text-generation", "conversational"]
        guard (model.pipeline_tag.map(textTasks.contains) ?? true),
              tags.isDisjoint(with: ["adapter", "lora", "embeddings", "embedding", "decision", "decision-model"]) else {
            throw unavailable("This version needs a different runtime for its published task.")
        }
        let names = Set(model.siblings?.map(\.rfilename) ?? [])
        guard names.contains("config.json"), names.contains("tokenizer.json"), names.contains("tokenizer_config.json"),
              names.contains(where: isWeight), !names.contains("adapter_config.json") else {
            throw unavailable("A complete text model and tokenizer were not found.")
        }
        let root = URL(string: "https://huggingface.co")!
        let snapshot = root.appending(path: model.id).appending(path: "resolve").appending(path: revision)
        let config = try await metadata(snapshot.appending(path: "config.json"))
        struct Config: Decodable {
            struct Quant: Decodable { let bits: Int?; let group_size: Int?; let mode: String? }
            let model_type: String
            let dtype: String?
            let torch_dtype: String?
            let architectures: [String]?
            let quantization: Quant?
            let vision_config: Ignored?
            let audio_config: Ignored?
            struct Ignored: Decodable {}
        }
        guard let spec = try? JSONDecoder().decode(Config.self, from: config),
              spec.vision_config == nil, spec.audio_config == nil,
              spec.architectures?.contains(where: { $0.hasSuffix("ForCausalLM") }) == true,
              await LLMTypeRegistry.shared.contains(spec.model_type, configuration: config) else {
            throw unavailable("This architecture is outside the installed MLX text runtime.")
        }
        var format = (spec.dtype ?? spec.torch_dtype) == "bfloat16" ? "bf16" : "unqualified"
        if let q = spec.quantization {
            guard let bits = q.bits, [2, 3, 4, 5, 6, 8].contains(bits), let group = q.group_size,
                  [32, 64, 128].contains(group), q.mode == nil || q.mode == "affine" else {
                throw unavailable("This MLX quantization has not been qualified for text chat.")
            }
            format = "mlx-q\(bits)g\(group)"
        }
        let shards = names.filter { isWeight($0) && $0 != "model.safetensors" }
        if !shards.isEmpty {
            let parts = shards.map { $0.dropLast(".safetensors".count).split(separator: "-") }
            guard !names.contains("model.safetensors"), names.contains("model.safetensors.index.json"),
                  parts.allSatisfy({ $0.count == 4 && Int($0[3]) == shards.count }),
                  Set(parts.compactMap { Int($0[1]) }) == Set(1...shards.count) else {
                throw unavailable("The published model has an incomplete set of weight files.")
            }
        }
        if !names.contains("chat_template.jinja") {
            struct TokenizerConfig: Decodable { let chat_template: String? }
            let tokenizer = try await metadata(snapshot.appending(path: "tokenizer_config.json"))
            guard let template = try? JSONDecoder().decode(TokenizerConfig.self, from: tokenizer).chat_template,
                  !template.isEmpty else { throw unavailable("The publisher did not supply a supported chat template.") }
        }
        let info = root.appending(path: "api/models").appending(path: model.id).appending(path: "revision").appending(path: revision)
            .appending(queryItems: [.init(name: "blobs", value: "true")])
        struct Listing: Decodable { let siblings: [HubModel.File] }
        let files = try JSONDecoder().decode(Listing.self, from: await metadata(info)).siblings.filter { file in
            isWeight(file.rfilename) || ["config.json", "generation_config.json", "model.safetensors.index.json",
                "tokenizer.json", "tokenizer_config.json", "special_tokens_map.json", "chat_template.jinja",
                "added_tokens.json", "merges.txt", "vocab.json", "tokenizer.model"].contains(file.rfilename)
        }
        guard files.allSatisfy({ ($0.size ?? -1) > 0 }), files.contains(where: { isWeight($0.rfilename) }) else {
            throw unavailable("Published weight sizes are missing.")
        }
        guard let download = ModelResources.publishedBytes(files),
              let weights = ModelResources.publishedBytes(files.filter { isWeight($0.rfilename) }) else {
            throw unavailable("Published file sizes could not be verified.")
        }
        let resources = ModelResources.mlx(config: config, download: download, weights: weights)
        return Self(repository: model.id, revision: revision, files: files, architecture: spec.model_type, quantization: format, resources: resources)
        #else
        throw unavailable("On-device MLX chat requires an Apple silicon Mac with the MLX runtime.")
        #endif
    }

    static func isWeight(_ name: String) -> Bool {
        name == "model.safetensors" || name.range(of: #"^model-[0-9]+-of-[0-9]+\.safetensors$"#, options: .regularExpression) != nil
    }

    static func metadata(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw unavailable("Hugging Face could not supply the model metadata.") }
        return data
    }

    static func unavailable(_ text: String) -> NSError {
        NSError(domain: "AFMStudio.MLX", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }

    func download(progress: @Sendable (Int64, Int64) async -> Void) async throws -> URL {
        if installed { return directory }
        if let available = ModelResources.freeDisk, bytes > available {
            throw Self.unavailable("Free up disk space before downloading this version.")
        }
        let manager = FileManager.default
        let parent = directory.deletingLastPathComponent()
        let staging = parent.appending(path: UUID().uuidString)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }
        let snapshot = URL(string: "https://huggingface.co")!.appending(path: repository).appending(path: "resolve").appending(path: revision)
        var completed: Int64 = 0
        for file in files {
            try Task.checkCancellation()
            let (temporary, response) = try await URLSession.shared.download(from: snapshot.appending(path: file.rfilename))
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  Int64(size) == file.size else { throw Self.unavailable("The download of \(file.rfilename) was incomplete. Please retry.") }
            try manager.moveItem(at: temporary, to: staging.appending(path: file.rfilename))
            completed += Int64(size)
            await progress(completed, bytes)
        }
        try Task.checkCancellation()
        do { try manager.moveItem(at: staging, to: directory) }
        catch { if !installed { throw error } }
        return directory
    }
}
