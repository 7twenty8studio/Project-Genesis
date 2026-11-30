import SwiftUI

/// One feedback ticket: what the person sent, the conversation with the
/// Versely team, a box to answer, and Mark Resolved / Reopen / Delete.
struct FeedbackTicketView: View {
    let ticketID: UUID
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        Group {
            if let ticket = feedbackReplies.ticket(ticketID) {
                FeedbackConversation(ticket: ticket, problem: $problem)
                    .toolbar { toolbar(ticket) }
                    .onAppear { feedbackReplies.markSeen(ticket) }
                    .onChange(of: ticket.messages.count) { feedbackReplies.markSeen(ticket) }
            } else {
                QuietEmptyState(
                    systemImage: "tray",
                    title: String(localized: "This feedback is gone"),
                    message: String(localized: "It was deleted, here or on another device.")
                )
            }
        }
        .themedScreen()
        .navigationTitle("Your Feedback")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete this feedback?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text("Your message and every reply in it are deleted for good, for you and the Versely team.")
        }
        .alert("Something went wrong", isPresented: problemBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ ticket: FeedbackTicket) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                resolveButton(ticket)
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .disabled(working)
            .accessibilityIdentifier("feedbackTicket.menu")
        }
    }

    @ViewBuilder
    private func resolveButton(_ ticket: FeedbackTicket) -> some View {
        if ticket.status.isResolved {
            Button("Reopen", systemImage: "arrow.uturn.backward") {
                run { try await feedbackReplies.setResolved(ticket, false) }
            }
        } else {
            Button("Mark Resolved", systemImage: "checkmark.circle") {
                run { try await feedbackReplies.setResolved(ticket, true) }
            }
        }
    }

    private func delete() {
        guard let ticket = feedbackReplies.ticket(ticketID) else { return }
        run {
            try await feedbackReplies.delete(ticket)
            dismiss()
        }
    }

    private func run(_ change: @escaping @MainActor () async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do {
                try await change()
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private var problemBinding: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    }
}

/// The messages, oldest first, and the answer box (or a note once resolved).
private struct FeedbackConversation: View {
    let ticket: FeedbackTicket
    @Binding var problem: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FeedbackTicketHeader(ticket: ticket)
                    FeedbackBubble(text: ticket.message, date: ticket.sentAt, fromSender: true)
                    ForEach(ticket.messages) { message in
                        FeedbackBubble(text: message.text, date: message.at, fromSender: message.fromSender)
                            .id(message.id)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { scrollToEnd(proxy) }
            .onChange(of: ticket.messages.count) { scrollToEnd(proxy) }
        }
        .safeAreaInset(edge: .bottom) {
            FeedbackAnswerBar(ticket: ticket, problem: $problem)
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard let last = ticket.messages.last else { return }
        proxy.scrollTo(last.id, anchor: .bottom)
    }
}

/// What it's about and where it stands; a question from the team says so.
private struct FeedbackTicketHeader: View {
    let ticket: FeedbackTicket
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(ticket.kind.title, systemImage: ticket.kind.systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer(minLength: 0)
                FeedbackStatusChip(status: ticket.status)
            }
            if ticket.status == .waiting {
                Text("The Versely team asked you something. Your answer helps them finish.")
                    .font(.footnote)
                    .foregroundStyle(palette.text)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

/// One message: the person's on the right, the team's on the left.
private struct FeedbackBubble: View {
    let text: String
    let date: Date
    let fromSender: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            if fromSender { Spacer(minLength: 40) }
            VStack(alignment: fromSender ? .trailing : .leading, spacing: 4) {
                Text(fromSender ? String(localized: "You") : String(localized: "Versely team"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(fromSender ? palette.secondaryText : palette.accent)
                Text(text)
                    .font(.body)
                    .foregroundStyle(palette.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .background(bubble, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
            }
            if !fromSender { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(fromSender ? "feedbackTicket.mine" : "feedbackTicket.team")
    }

    private var bubble: Color {
        fromSender ? palette.accent.opacity(0.14) : palette.surface
    }
}

/// The answer box. Resolved tickets show a note instead (Reopen is in the menu).
private struct FeedbackAnswerBar: View {
    let ticket: FeedbackTicket
    @Binding var problem: String?
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(\.palette) private var palette
    @State private var draft = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if ticket.status.isResolved {
                Text("This is resolved. Reopen it from the menu to write again.")
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(12)
            } else {
                composer
            }
        }
        .background(palette.background)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Answer the Versely team", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityIdentifier("feedbackTicket.answer")
            Button {
                send()
            } label: {
                Image(systemName: sending ? "ellipsis.circle" : "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(canSend ? palette.accent : palette.secondaryText)
            }
            .disabled(!canSend)
            .accessibilityLabel(Text("Send"))
            .accessibilityIdentifier("feedbackTicket.send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var canSend: Bool {
        !sending && FeedbackReplyRules.replyText(draft) != nil
    }

    private func send() {
        guard canSend else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await feedbackReplies.reply(to: ticket, text: draft)
                draft = ""
                focused = false
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
