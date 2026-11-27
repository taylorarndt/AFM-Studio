import Foundation

nonisolated struct ExploreTask: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let subType: String?

    static let browseNames = [
        "text-generation": "Write and chat", "coding": "Write code", "decision-model": "Choose between options",
        "reasoning": "Solve a problem", "tool-use": "Use tools", "computer-use": "Use a computer",
        "embeddings": "Find similar items", "summarization": "Summarize text", "translation": "Translate text",
        "ocr": "Read scanned text", "document-question-answering": "Ask about a document",
        "visual-document-retrieval": "Find documents", "table-question-answering": "Ask about a table",
        "time-series-forecasting": "Forecast trends", "image-understanding": "Describe an image",
        "text-to-image": "Create an image", "edit-images": "Edit an image",
        "video-understanding": "Describe a video", "create-video": "Create a video",
        "automatic-speech-recognition": "Transcribe speech", "text-to-speech": "Read aloud",
        "text-to-audio": "Create audio", "audio-classification": "Identify sounds"
    ]

    var title: String { Self.browseNames[id] ?? Self.bundled.first { $0.id == id }?.label ?? label }
    var group: String {
        switch subType {
        case "nlp": "Words and language"
        case "multimodal": "Multiple kinds of input"
        case "audio": "Audio and speech"
        case "cv": "Images and video"
        case "tabular": "Tables and forecasts"
        case "rl": "Learning through actions"
        default: "Other tasks"
        }
    }

    static let capabilityTags: [String: [String]] = [
        "ocr": ["ocr", "optical-character-recognition", "text-recognition"],
        "create-video": ["text-to-video", "image-to-video", "image-text-to-video"],
        "edit-images": ["image-to-image", "image-text-to-image"],
        "embeddings": ["embedding", "embeddings", "sentence-similarity"],
        "computer-use": ["computer-use"],
        "image-understanding": ["image-text-to-text", "visual-question-answering", "image-to-text"],
        "video-understanding": ["video-text-to-text", "video-understanding", "video-question-answering"],
        "reasoning": ["reasoning", "thinking"],
        "tool-use": ["tool-use", "tool-calling", "function-calling"]
    ]

    static func capability(for input: String) -> String? {
        var words = input.lowercased().replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for prefix in ["models for ", "models that "] where words.hasPrefix(prefix) {
            words.removeFirst(prefix.count)
        }
        if words.hasSuffix(" models") { words.removeLast(" models".count) }
        if let named = browseNames.first(where: { $0.value.lowercased() == words }) { return named.key }
        switch words {
        case "writing", "chat", "writing and chat": return "text-generation"
        case "coding", "code generation": return "coding"
        case "decision", "decision making": return "decision-model"
        case "reasoning", "tool use", "computer use", "image understanding", "video understanding":
            return words.replacingOccurrences(of: " ", with: "-")
        case "embedding", "embeddings", "semantic search", "embeddings and semantic search": return "embeddings"
        case "image generation", "generate images", "create images": return "text-to-image"
        case "ocr", "scan", "scan text", "scanned text", "optical character recognition",
             "extract text from images", "read text from images", "read text from images (ocr)": return "ocr"
        case "answer questions about a document", "document questions": return "document-question-answering"
        case "retrieve documents", "document retrieval", "find documents": return "visual-document-retrieval"
        case "create audio", "generate audio", "audio generation": return "text-to-audio"
        case "identify sounds", "sound recognition": return "audio-classification"
        case "answer questions about a table", "table questions": return "table-question-answering"
        case "forecast trends", "forecasting": return "time-series-forecasting"
        case "edit images", "image editing", "edit pictures": return "edit-images"
        case "create videos", "generate video", "generate videos", "video generation": return "create-video"
        case "transcribe audio", "transcription", "speech to text": return "automatic-speech-recognition"
        case "text to speech", "read aloud": return "text-to-speech"
        case "summarize", "summarize text", "summarization": return "summarization"
        case "translate", "translate text", "translation": return "translation"
        default:
            return bundled.first { $0.label.lowercased() == words || $0.id.replacingOccurrences(of: "-", with: " ") == words }?.id
        }
    }

    static let decision = Self(id: "decision-model", label: "Decision models", subType: nil)
    static let bundled: [Self] = [
        .init(id: "text-classification", label: "Sort text into categories", subType: "nlp"),
        .init(id: "token-classification", label: "Label individual words", subType: "nlp"),
        .init(id: "table-question-answering", label: "Ask about a table", subType: "nlp"),
        .init(id: "question-answering", label: "Answer questions about a passage", subType: "nlp"),
        .init(id: "zero-shot-classification", label: "Sort text using your own labels", subType: "nlp"),
        .init(id: "translation", label: "Translate text", subType: "nlp"),
        .init(id: "summarization", label: "Summarize a passage", subType: "nlp"),
        .init(id: "feature-extraction", label: "Find patterns in text", subType: "nlp"),
        .init(id: "text-generation", label: "Writing and chat", subType: "nlp"),
        .init(id: "fill-mask", label: "Fill in missing words", subType: "nlp"),
        .init(id: "sentence-similarity", label: "Compare sentence meanings", subType: "nlp"),
        .init(id: "text-to-speech", label: "Read text aloud", subType: "audio"),
        .init(id: "text-to-audio", label: "Create audio from text", subType: "audio"),
        .init(id: "automatic-speech-recognition", label: "Transcribe speech", subType: "audio"),
        .init(id: "audio-to-audio", label: "Transform audio", subType: "audio"),
        .init(id: "audio-classification", label: "Recognize sounds", subType: "audio"),
        .init(id: "audio-text-to-text", label: "Ask about a recording", subType: "multimodal"),
        .init(id: "voice-activity-detection", label: "Detect speech", subType: "audio"),
        .init(id: "depth-estimation", label: "Estimate distance in images", subType: "cv"),
        .init(id: "image-classification", label: "Identify what a picture shows", subType: "cv"),
        .init(id: "object-detection", label: "Find objects in pictures", subType: "cv"),
        .init(id: "image-segmentation", label: "Separate parts of a picture", subType: "cv"),
        .init(id: "text-to-image", label: "Create images from text", subType: "cv"),
        .init(id: "image-to-text", label: "Describe pictures", subType: "cv"),
        .init(id: "image-to-image", label: "Edit images", subType: "cv"),
        .init(id: "image-to-video", label: "Animate a picture", subType: "cv"),
        .init(id: "unconditional-image-generation", label: "Generate an image without a prompt", subType: "cv"),
        .init(id: "video-classification", label: "Identify actions in videos", subType: "cv"),
        .init(id: "reinforcement-learning", label: "Learn actions from rewards", subType: "rl"),
        .init(id: "robotics", label: "Guide a robot", subType: "rl"),
        .init(id: "tabular-classification", label: "Sort rows of data", subType: "tabular"),
        .init(id: "tabular-regression", label: "Estimate a number from data", subType: "tabular"),
        .init(id: "text-ranking", label: "Rank passages by relevance", subType: "nlp"),
        .init(id: "time-series-forecasting", label: "Forecast trends over time", subType: "tabular"),
        .init(id: "text-to-video", label: "Create video from text", subType: "cv"),
        .init(id: "image-text-to-text", label: "Ask about a picture", subType: "multimodal"),
        .init(id: "image-text-to-image", label: "Edit images with instructions", subType: "multimodal"),
        .init(id: "image-text-to-video", label: "Animate images with instructions", subType: "multimodal"),
        .init(id: "visual-question-answering", label: "Answer questions about images", subType: "multimodal"),
        .init(id: "document-question-answering", label: "Ask about a document", subType: "multimodal"),
        .init(id: "zero-shot-image-classification", label: "Sort pictures using your own labels", subType: "cv"),
        .init(id: "graph-ml", label: "Find patterns in connected data", subType: "other"),
        .init(id: "mask-generation", label: "Outline regions of a picture", subType: "cv"),
        .init(id: "zero-shot-object-detection", label: "Find objects using your own labels", subType: "cv"),
        .init(id: "text-to-3d", label: "Create 3D objects from text", subType: "cv"),
        .init(id: "image-to-3d", label: "Create 3D objects from pictures", subType: "cv"),
        .init(id: "image-feature-extraction", label: "Find patterns in images", subType: "cv"),
        .init(id: "video-text-to-text", label: "Ask about a video", subType: "multimodal"),
        .init(id: "keypoint-detection", label: "Locate landmarks in pictures", subType: "cv"),
        .init(id: "visual-document-retrieval", label: "Find documents by appearance", subType: "multimodal"),
        .init(id: "any-to-any", label: "Work across text, images and sound", subType: "multimodal"),
        .init(id: "video-to-video", label: "Transform video", subType: "cv"),
    ]

    static func catalog() async throws -> [Self] {
        struct Taxonomy: Decodable { let pipeline_tag: [ExploreTask] }
        let url = URL(string: "https://huggingface.co/api/models-tags-by-type")!
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let live = try JSONDecoder().decode(Taxonomy.self, from: data).pipeline_tag
        return live.isEmpty ? bundled : live
    }
}
