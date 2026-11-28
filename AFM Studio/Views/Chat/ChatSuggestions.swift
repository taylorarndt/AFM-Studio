import SwiftUI

struct ChatSuggestion: Identifiable {
    let title: String
    let subtitle: String
    let prompt: String
    let styleIndex: Int
    var id: String { title }

    private init(_ title: String, _ subtitle: String, _ prompt: String, _ styleIndex: Int) {
        self.title = title
        self.subtitle = subtitle
        self.prompt = prompt
        self.styleIndex = styleIndex
    }

    private static let groups: [[Self]] = [
        [
            .init("Write a thank-you", "Start with a warm opening.", "Help me write a short thank-you note. Ask me who it’s for and what they did.", 4),
            .init("Invite a friend", "Draft a casual invitation.", "Draft a friendly invitation to a game night, with space for the date and time.", 1),
            .init("Polish a paragraph", "Make a draft easier to read.", "Help me make a paragraph clearer while keeping my voice. Ask me to paste it.", 8)
        ], [
            .init("Plan a dinner", "Build a meal around what you have.", "Help me plan a simple dinner. Start by asking what ingredients I have.", 3),
            .init("Make a packing list", "Prepare for a weekend away.", "Help me pack for a weekend away. Ask me where I’m going before making the list.", 2),
            .init("Break down a project", "Find a manageable first step.", "Help me turn a project into three manageable steps. Ask me what I want to accomplish.", 6)
        ], [
            .init("Explain a concept", "Learn with an everyday example.", "Explain how a computer remembers information using an everyday example.", 5),
            .init("Compare two choices", "Think through the tradeoffs.", "Help me compare two options. Ask me what they are and what matters most to me.", 7),
            .init("Practice a language", "Try a short conversation.", "Practice a beginner conversation with me. Ask which language I want to use.", 9)
        ], [
            .init("Start a story", "Imagine an unexpected discovery.", "Write the opening of a mystery about a letter delivered fifty years late.", 0),
            .init("Invent a game", "Try something with paper and a pen.", "Invent a quick two-player word game using only paper and a pen. Explain one sample turn.", 10),
            .init("Brainstorm names", "Explore different styles of names.", "Help me brainstorm names for a project. Ask what it does and how I want the name to feel.", 11)
        ]
    ]

    static func cards(for conversation: UUID) -> [Self] {
        // A draft's UUID supplies both its choices and their order, including after navigation.
        let bytes = withUnsafeBytes(of: conversation.uuid) { Array($0) }
        return groups.indices.sorted { (bytes[8 + $0], $0) < (bytes[8 + $1], $1) }.map { index in
            let group = groups[index]
            return group[Int(bytes[index]) % group.count]
        }
    }
}

struct ChatSuggestionPanel: View {
    let conversationID: UUID
    let select: (String) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Suggested prompts").font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                ForEach(ChatSuggestion.cards(for: conversationID)) { card in
                    let style = promptCardStyles[card.styleIndex]
                    Button { select(card.prompt) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(card.title, systemImage: style.icon).font(.headline)
                            Text(card.subtitle).font(.footnote).opacity(0.93)
                        }
                        .foregroundStyle(.white)
                        .padding(12).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                        .background {
                            LinearGradient(colors: style.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                                .overlay(.black.opacity(contrast == .increased ? 0.55 : 0.44))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(scheme == .dark ? 0.12 : 0.25)))
                        .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.18), radius: 10, y: 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(card.title)
                    .accessibilityValue(card.subtitle)
                    .accessibilityHint("Places this suggestion in your message for editing")
                }
            }
        }
        .padding(16)
        .background(Color.platformTextBackground.opacity(scheme == .dark ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.platformSeparator.opacity(0.3)))
        .accessibilityElement(children: .contain)
    }
}

private struct PromptCardStyle {
    let icon: String
    let gradient: [Color]
}

private let promptCardStyles: [PromptCardStyle] = [
    PromptCardStyle(icon: "sparkles", gradient: [Color(red: 0.62, green: 0.32, blue: 0.95), Color(red: 0.36, green: 0.56, blue: 1.00)]),
    PromptCardStyle(icon: "bolt.fill", gradient: [Color(red: 1.00, green: 0.71, blue: 0.18), Color(red: 1.00, green: 0.39, blue: 0.23)]),
    PromptCardStyle(icon: "globe", gradient: [Color(red: 0.22, green: 0.74, blue: 0.87), Color(red: 0.11, green: 0.46, blue: 0.98)]),
    PromptCardStyle(icon: "calendar.badge.clock", gradient: [Color(red: 0.02, green: 0.74, blue: 0.47), Color(red: 0.00, green: 0.53, blue: 0.36)]),
    PromptCardStyle(icon: "wand.and.stars", gradient: [Color(red: 0.99, green: 0.29, blue: 0.65), Color(red: 0.63, green: 0.36, blue: 0.95)]),
    PromptCardStyle(icon: "brain.head.profile", gradient: [Color(red: 0.99, green: 0.56, blue: 0.20), Color(red: 0.86, green: 0.22, blue: 0.48)]),
    PromptCardStyle(icon: "list.bullet.rectangle", gradient: [Color(red: 0.47, green: 0.34, blue: 0.94), Color(red: 0.24, green: 0.73, blue: 0.96)]),
    PromptCardStyle(icon: "chart.bar.fill", gradient: [Color(red: 0.16, green: 0.69, blue: 0.38), Color(red: 0.00, green: 0.45, blue: 0.25)]),
    PromptCardStyle(icon: "book.closed", gradient: [Color(red: 0.18, green: 0.56, blue: 0.99), Color(red: 0.10, green: 0.21, blue: 0.92)]),
    PromptCardStyle(icon: "mic.fill", gradient: [Color(red: 0.99, green: 0.42, blue: 0.33), Color(red: 0.99, green: 0.22, blue: 0.47)]),
    PromptCardStyle(icon: "leaf.fill", gradient: [Color(red: 0.11, green: 0.80, blue: 0.60), Color(red: 0.01, green: 0.62, blue: 0.37)]),
    PromptCardStyle(icon: "camera.viewfinder", gradient: [Color(red: 0.17, green: 0.44, blue: 0.96), Color(red: 0.52, green: 0.27, blue: 0.94)])
]
