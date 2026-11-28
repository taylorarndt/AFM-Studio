import Foundation

/// One published revision and one text conversation. All byte counts use shared memory once.
nonisolated struct ModelResources: Sendable {
    let download: Int64
    let weights: Int64?
    let maximumContext: Int?
    let cache: Int64?
    var externalTokenizer = false
    var context: Int? { maximumContext.map { min($0, 4096) } }
    // Planning allowance for activations, tokenization, and runtime allocations. Not a measurement.
    var allowance: Int64? { weights.map { max(1024 * 1024 * 1024, $0 / 4) } }
    var estimatedRAM: Int64? {
        guard let weights, let cache, let allowance else { return nil }
        return weights + cache + allowance
    }

    func fits(memory: UInt64) -> Bool {
        UInt64(estimatedRAM ?? weights ?? download) <= memory / 2
    }

    static func publishedBytes(_ files: [HubModel.File]) -> Int64? {
        var total: Int64 = 0
        for file in files {
            guard let bytes = file.size, bytes >= 0 else { return nil }
            let (sum, overflow) = total.addingReportingOverflow(bytes)
            guard !overflow, sum < Int64.max / 4 else { return nil }
            total = sum
        }
        return total > 0 ? total : nil
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func approximate(_ bytes: Int64) -> String {
        let step: Double = bytes < 1_000_000_000 ? 100_000_000 : 500_000_000
        return size(Int64(ceil(Double(bytes) / step) * step))
    }

    var summary: String {
        let ram = estimatedRAM.map { "Allow about " + Self.approximate($0) + " RAM" } ?? "RAM estimate unavailable"
        return Self.size(download) + (externalTokenizer ? " bundle download. " : " download. ") + ram + "."
    }



    static var freeDisk: Int64? {
        try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    static func mlx(config: Data, download: Int64, weights: Int64) -> Self {
        struct Shape: Decodable {
            let model_type: String
            let max_position_embeddings, num_hidden_layers, num_key_value_heads, num_attention_heads, head_dim, hidden_size: Int?
            let sliding_window: Int?
            let use_sliding_window: Bool?
            let layer_types: [String]?
            let torch_dtype, dtype: String?
        }
        let shape = try? JSONDecoder().decode(Shape.self, from: config)
        let maxContext = shape?.max_position_embeddings.flatMap { $0 > 0 ? $0 : nil }
        let unknown = Self(download: download, weights: weights, maximumContext: maxContext, cache: nil)
        guard let shape, ["llama", "qwen2", "qwen3"].contains(shape.model_type),
              let maxContext, let layers = shape.num_hidden_layers, (1...1024).contains(layers),
              let heads = shape.num_attention_heads, (1...1024).contains(heads),
              let kv = shape.num_key_value_heads, (1...heads).contains(kv),
              let hidden = shape.hidden_size, (1...131072).contains(hidden),
              let dtype = shape.dtype ?? shape.torch_dtype, ["bfloat16", "float16"].contains(dtype),
              shape.layer_types?.allSatisfy({ $0 == "full_attention" }) != false,
              shape.use_sliding_window == false || (shape.sliding_window ?? Int.max) >= min(4096, maxContext),
              shape.head_dim != nil || hidden.isMultiple(of: heads) else { return unknown }
        let dimension = shape.head_dim ?? hidden / heads
        guard (1...4096).contains(dimension) else { return unknown }
        // Two tensors (K and V), two bytes per cache element, one sequence.
        let cache = Int64(4 * layers * kv * dimension * min(maxContext, 4096))
        return Self(download: download, weights: weights, maximumContext: maxContext, cache: cache)
    }
}
