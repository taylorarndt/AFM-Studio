import SwiftUI

struct StudioOverview: View {
    let finish: () -> Void
    @State private var experience = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("exploreShowsGuidance") private var guided = true
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if experience { Button("Back") { move(false) } }
                else { Color.clear.frame(width: 44, height: 44).accessibilityHidden(true) }
                Spacer()
                Text(experience ? "Your experience" : "Welcome to AFM Studio")
                    .font(.headline).accessibilityAddTraits(.isHeader).accessibilityHeading(.h1).accessibilityFocused($titleFocused)
                Spacer()
                Button("Skip", action: finish).buttonStyle(.plain)
            }.padding()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image(systemName: experience ? "slider.horizontal.3" : "sparkles")
                        .font(.system(size: 56, weight: .medium)).symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor).frame(maxWidth: .infinity).accessibilityHidden(true)
                    Text(experience ? "How familiar are you with AI models?" : "Find a model and learn what it can do.")
                        .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader).accessibilityHeading(.h2)
                    if experience {
                        Text("Choose how much guidance you see in Explore Models. You can change this in General settings.").foregroundStyle(.secondary)
                        option(true, "I’m new to models", "Show guidance while I explore.")
                        option(false, "I’ve used models before", "Keep the catalog compact.")
                    } else {
                        Text("A model is the part of an AI app that does a task. Some models write text. Others can answer questions about pictures.").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 16) {
                            feature("magnifyingglass", "Explore models", "Find recent releases on Hugging Face or search by name.")
                            feature("doc.text", "Get to know a model", "Open a model to hear what it can do and which versions may fit your device.")
                            feature("bubble.left.and.text.bubble.right", "Try Chat", "Use the Chat tab to send a prompt to an available model.")
                        }
                        Text("AI responses can contain mistakes. Double-check anything important.")
                            .font(.callout).padding().background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                    }
                    Button {
                        if experience { finish() } else { move(true) }
                    } label: {
                        Text(experience ? "Start exploring" : "Continue").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                }.padding().frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
        }
        .accessibilityDefaultFocus($titleFocused, true)
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 580, minHeight: 440, idealHeight: 550)
        #endif
    }

    private func move(_ forward: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut) { experience = forward }
        titleFocused = true
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor)
                .frame(width: 32, height: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }

    private func option(_ value: Bool, _ title: String, _ detail: String) -> some View {
        Button { guided = value } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: guided == value ? "checkmark.circle.fill" : "circle")
            }.padding().background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(guided == value ? Color.accentColor : .clear, lineWidth: 2) }
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(guided == value ? "Selected" : "Not selected")
        .accessibilityHint(detail)
    }
}
