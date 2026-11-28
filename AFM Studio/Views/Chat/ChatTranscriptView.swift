import SwiftData
import SwiftUI

struct ChatTranscriptView: View {
    @Environment(\.modelContext) private var modelContext

    let conversation: ConversationRecord
    let registry: ModelRegistry
    let chatStore: ChatStore

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState private var replyFocus: UUID?
    @AppStorage("announceChatStatus") private var announceStatus = true
    @AppStorage("announceChatReplies") private var announceReplies = true
    @State private var showingModels = false
    @State private var atBottom = true
    private var draft: String {
        get { chatStore.drafts[conversation.id] ?? "" }
        nonmutating set { chatStore.drafts[conversation.id] = newValue }
    }
    private var pendingAttachments: [ChatImageAttachment] {
        get { chatStore.attachmentsByConversation[conversation.id] ?? [] }
        nonmutating set { chatStore.attachmentsByConversation[conversation.id] = newValue }
    }
    @State private var attachmentErrorMessage: String?

    private var messages: [MessageRecord] {
        conversation.messages.sorted { $0.createdAt < $1.createdAt }
    }

    private var selectedDescriptor: ModelDescriptor? {
        registry.descriptor(for: conversation.selectedModelID)
    }

    private var canSend: Bool {
        guard selectedDescriptor?.canSend == true, chatStore.isGenerating == false else {
            return false
        }
        if pendingAttachments.isEmpty == false {
            return selectedDescriptor?.capabilities.vision == true
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            modelTitle.frame(maxWidth: .infinity).padding(.vertical, 6)
            Divider()
            if let error = chatStore.errorMessage { Text(error).foregroundStyle(.red).padding(8) }
            transcript
            Divider()
            ComposerView(
                draft: Binding(get: { draft }, set: { draft = $0 }),
                attachments: pendingAttachments,
                isSending: chatStore.isGenerating,
                canSend: canSend,
                unavailableReason: unavailableReason,
                attachmentErrorMessage: attachmentErrorMessage,
                onAttachImages: attachImages,
                onRemoveAttachment: removeAttachment,
                onStop: chatStore.stop,
                supportsImages: selectedDescriptor?.capabilities.vision == true,
                onSend: send
            )
        }
        .navigationTitle(conversation.title)
    }

    private var modelTitle: some View {
        Button { showingModels = true } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text(conversation.title).font(.body.weight(.semibold)).truncationMode(.middle).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2)
                }
                Text(selectedDescriptor?.displayName ?? "Choose model").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .help("Choose model")
        .accessibilityLabel("Choose model, " + conversation.title)
        .accessibilityValue(selectedDescriptor?.displayName ?? "No model selected")
        .popover(isPresented: $showingModels) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Choose Model").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(ModelSelectionPolicy.groupedSelectableDescriptors(from: registry.descriptors), id: \.lane) { group in
                            Text(group.lane.title).font(.headline).accessibilityAddTraits(.isHeader)
                            ForEach(group.descriptors) { model in
                                Button {
                                    conversation.selectedModelID = model.id
                                    conversation.updatedAt = .now
                                    showingModels = false
                                } label: {
                                    HStack {
                                        Text(model.displayName)
                                        if model.id == conversation.selectedModelID { Image(systemName: "checkmark") }
                                    }
                                }
                                .accessibilityAddTraits(model.id == conversation.selectedModelID ? .isSelected : [])
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(16).frame(idealWidth: 440, idealHeight: 420)
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if messages.isEmpty {
                        emptyTranscript
                    } else {
                        ForEach(messages) { message in
                            ChatMessageBubble(message: message, registry: registry, streaming: chatStore.isGenerating && message.id == messages.last?.id, replyFocus: $replyFocus)
                                .id(message.id)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 160
            } action: { _, near in atBottom = near }
            .background(Color.platformBackground)
            .onChange(of: messages.count) { _, _ in
                scrollToBottom(with: proxy)
            }
            .onChange(of: messages.last?.content) { _, _ in scrollToBottom(with: proxy) }
            .onChange(of: chatStore.isGenerating) { _, generating in
                guard voiceOver else { return }
                if generating && announceStatus {
                    AccessibilityNotification.Announcement("AFM Studio is typing").post()
                } else if !generating, let last = messages.last, last.role == .assistant {
                    replyFocus = last.id
                    if announceReplies { AccessibilityNotification.Announcement(ChatMarkdownUtilities.plainText(from: last.content)).post() }
                }
            }
        }
    }

    private var emptyTranscript: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Suggested prompts").font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                ForEach(["Suggest a dinner idea", "Help me write a thank-you note"], id: \.self) { prompt in
                    Button { draft = prompt } label: {
                        Label(prompt, systemImage: "sparkles").font(.headline).foregroundStyle(.white)
                            .padding(12).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                            .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain).accessibilityHint("Places the prompt in your message")
                }
            }
        }.padding(16)
    }

    private var unavailableReason: String? {
        guard let selectedDescriptor else {
            return "No model is selected."
        }
        guard selectedDescriptor.canSend else {
            return selectedDescriptor.statusLine
        }
        if pendingAttachments.isEmpty == false, selectedDescriptor.capabilities.vision == false {
            return "The selected model does not support image attachments."
        }
        return nil
    }

    private func send() {
        let payload = ChatPromptPayload(text: draft, attachments: pendingAttachments)
        guard payload.canSubmit else {
            return
        }
        let prompt = draft
        let attachments = pendingAttachments
        draft = ""
        pendingAttachments = []
        attachmentErrorMessage = nil
        chatStore.start(prompt, attachments: attachments, in: modelContext)
    }

    private func attachImages(_ urls: [URL]) {
        guard urls.isEmpty == false else {
            return
        }

        Task {
            do {
                let attachments = try ChatAttachmentStore.makeAttachments(from: urls)
                await MainActor.run {
                    pendingAttachments.append(contentsOf: attachments)
                    attachmentErrorMessage = nil
                }
            } catch {
                await MainActor.run {
                    attachmentErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func removeAttachment(_ attachment: ChatImageAttachment) {
        pendingAttachments.removeAll { $0.id == attachment.id }
    }

    private func scrollToBottom(with proxy: ScrollViewProxy) {
        guard !voiceOver, atBottom, let lastMessage = messages.last else {
            return
        }
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(lastMessage.id, anchor: .bottom)
        }
    }
}

private struct ChatMessageBubble: View {
    let message: MessageRecord
    let registry: ModelRegistry

    private var isUser: Bool {
        message.role == .user
    }

    private var run: RunRecord? {
        message.runs.sorted { $0.startedAt < $1.startedAt }.last
    }

    private var displayContent: String {
        let trimmed = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty && message.role == .assistant {
            return "Thinking..."
        }
        return trimmed
    }

    private var thinkingContent: String? {
        guard isUser == false else {
            return nil
        }
        let trimmed = message.thinkingContent?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private var attachments: [ChatImageAttachment] {
        message.attachments
            .sorted { $0.createdAt < $1.createdAt }
            .map(\.chatImageAttachment)
    }

    let streaming: Bool
    var replyFocus: AccessibilityFocusState<UUID?>.Binding
    @Environment(\.colorSchemeContrast) private var contrast

    private var attribution: String {
        run.map { "Answered by " + modelName(for: $0.modelID) } ?? "Assistant"
    }
    private var plain: String { ChatMarkdownUtilities.plainText(from: displayContent) }
    private var time: String { message.createdAt.formatted(date: .omitted, time: .shortened) }
    private var colors: [Color] {
        switch run.flatMap({ registry.descriptor(for: $0.modelID)?.lane }) {
        case .mlx: [.indigo, .teal]
        case .coreAI: [.purple, .blue]
        default: [.blue, .indigo]
        }
    }
    var body: some View {
        if isUser {
            HStack(alignment: .bottom, spacing: 8) {
                Spacer(minLength: 50)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(displayContent).textSelection(.enabled).foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(LinearGradient(colors: [Color(red: 0, green: 0.42, blue: 0.88), Color(red: 0, green: 0.34, blue: 0.76)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedBubbleShape(isFromUser: true))
                    if !attachments.isEmpty { ChatImageAttachmentStrip(attachments: attachments) }
                    Text(time).font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: 520, alignment: .trailing)
                avatar("person.circle", colors: [.green, .blue])
            }.padding(.horizontal, 8).padding(.vertical, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("You, " + time + ". " + plain + (attachments.isEmpty ? "" : ". Image attached."))
            .accessibilityAddTraits(.isHeader)
        } else {
            HStack(alignment: .top, spacing: 8) {
                avatar("cpu", colors: colors)
                VStack(alignment: .leading, spacing: 4) {
                    Color.clear.frame(width: 0, height: 0).accessibilityElement(children: .ignore)
                        .accessibilityLabel("Assistant response, " + time + ". " + attribution)
                        .accessibilityValue(streaming ? "Responding" : plain)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused(replyFocus, equals: message.id)
                    VStack(alignment: .leading, spacing: 8) {
                        if let thinkingContent { DisclosureGroup("Thinking") { Text(thinkingContent).textSelection(.enabled) } }
                        if streaming && message.content.isEmpty {
                            ProgressView("AFM Studio is typing…").controlSize(.small)
                        } else {
                            StructuredMarkdownView(content: displayContent, textColor: .white, isFromUser: false)
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 12)
                    .foregroundStyle(.white).tint(.white).environment(\.colorScheme, .dark)
                    .background {
                        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(.black.opacity(contrast == .increased ? 0.55 : 0.44))
                            .clipShape(RoundedBubbleShape(isFromUser: false))
                    }
                    .overlay(RoundedBubbleShape(isFromUser: false).stroke(.white.opacity(contrast == .increased ? 0.65 : 0.15), lineWidth: contrast == .increased ? 2 : 1))
                    Text(time + " · " + attribution).font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
                    if let duration = run?.duration { Text("Generation time: \(duration, specifier: "%.2f") seconds").font(.caption2).foregroundStyle(.secondary) }
                }.frame(maxWidth: 680, alignment: .leading)
                Spacer(minLength: 24)
            }.padding(.horizontal, 8).padding(.vertical, 4)
        }
    }

    private func avatar(_ symbol: String, colors: [Color]) -> some View {
        Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
            .accessibilityHidden(true)
    }

    private func modelName(for modelID: String) -> String {
        registry.descriptor(for: modelID)?.displayName ?? modelID
    }
}
