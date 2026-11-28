import Foundation

@main
struct ModelResourceTests {
    static func main() throws {
        let shape: [String: Any] = [
            "model_type": "qwen2", "dtype": "bfloat16", "max_position_embeddings": 32768,
            "hidden_size": 896, "num_hidden_layers": 24, "num_attention_heads": 14, "num_key_value_heads": 2
        ]
        func estimate(_ changes: [String: Any] = [:]) throws -> ModelResources {
            let config = try JSONSerialization.data(withJSONObject: shape.merging(changes) { _, new in new })
            return .mlx(config: config, download: 289_598_797, weights: 285_000_000)
        }

        let base = try estimate()
        precondition(base.cache == 50_331_648 && base.context == 4096)
        guard let ram = base.estimatedRAM else { throw CocoaError(.coderValueNotFound) }
        precondition(base.fits(memory: UInt64(ram * 2)))
        precondition(!base.fits(memory: UInt64(ram * 2 - 1)))
        let short = try estimate(["max_position_embeddings": 1024])
        precondition(short.cache == 12_582_912)
        for changes: [String: Any] in [
            ["model_type": "lfm2"], ["dtype": "float32"], ["num_key_value_heads": 0],
            ["num_hidden_layers": -1], ["hidden_size": 897], ["layer_types": ["linear_attention"]],
            ["sliding_window": 512, "use_sliding_window": true]
        ] {
            let other = try estimate(changes)
            precondition(other.estimatedRAM == nil)
        }
        precondition(ModelResources.publishedBytes([.init(rfilename: "model", size: nil)]) == nil)
        precondition(ModelResources.publishedBytes([.init(rfilename: "model", size: Int64.max)]) == nil)
        print("ModelResourceTests passed")
    }

}
